import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import '../utils/receipt_parser.dart';
import 'dart:math' as math;

class MlHelper {
  MlHelper._();
  static final MlHelper instance = MlHelper._();

  Interpreter? _interpreter;
  List<String> _labels = <String>[];
  bool useGemini = false; // premium toggle (off by default)
  Map<String, int>? _vocab; // token -> id
  final int _maxSeqLen = 128;
  int _padId = 0;
  int _unkId = 100; // will override from vocab if present
  int _clsId = 101; // [CLS]
  int _sepId = 102; // [SEP]

  Future<void> init() async {
    try {
      final options = InterpreterOptions()..threads = 2;
      _interpreter = await Interpreter.fromAsset('assets/ml/mobilebert.tflite', options: options);
      // Optional: load labels if provided
      try {
        final labelsAsset = await rootBundle.loadString('assets/ml/labels.txt');
        _labels = labelsAsset.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      } catch (_) {}
      try {
        final vocabTxt = await rootBundle.loadString('assets/ml/vocab.txt');
        _vocab = _buildVocab(vocabTxt);
        _padId = _vocab!['[PAD]'] ?? 0;
        _unkId = _vocab!['[UNK]'] ?? _unkId;
        _clsId = _vocab!['[CLS]'] ?? _clsId;
        _sepId = _vocab!['[SEP]'] ?? _sepId;
      } catch (_) {
        _vocab = null;
      }
    } catch (_) {
      // If model asset is missing or fails to load, fallback will be used.
      _interpreter = null;
    }
  }

  Future<String?> classifyCategory(String text) async {
    // Chain: preprocess -> model -> postprocess; fall back to rule-based
    if (useGemini) {
      final g = await _classifyWithGemini(text);
      if (g != null) return g;
    }
    final m = await _classifyWithTFLite(text);
    if (m != null) return m;
    return _ruleBased(text);
  }

  Future<MlExtractResult> extractFields(String text) async {
    // CoT: preprocess -> (model tries) -> fallback parse -> assign
    String? category;
    double? amount;
    DateTime? date;
    double? confidence;

    // Category via ML (with fallbacks inside)
    final cat = await _classifyWithTFLite(text);
    if (cat != null) {
      category = cat;
      confidence = _lastConfidence;
    } else {
      category = _ruleBased(text);
    }

    // Amount/Date via model heads (not implemented) else fallback to parser
    final modelAmt = await _predictAmount(text);
    final modelDate = await _predictDate(text);
    amount = modelAmt;
    date = modelDate;

    if (amount == null || date == null) {
      final p = ReceiptParser.parse(text);
      amount ??= p.amount;
      date ??= p.date;
      // If ML category failed, use parser-inferred category
      category ??= p.category;
    }

    // Regex NER fallback directly on text for robustness
    amount ??= _regexAmount(text);
    date ??= _regexDate(text);

    return MlExtractResult(amount: amount, date: date, category: category, confidence: confidence);
  }

  Future<String?> _classifyWithTFLite(String text) async {
    final interpreter = _interpreter;
    if (interpreter == null) return null;
    try {
      final tokens = _tokenize(text.toLowerCase());
      final inputIds = List<int>.filled(_maxSeqLen, _padId);
      final inputMask = List<int>.filled(_maxSeqLen, 0);
      final segmentIds = List<int>.filled(_maxSeqLen, 0);
      final seq = <int>[_clsId, ...tokens, _sepId];
      final len = seq.length > _maxSeqLen ? _maxSeqLen : seq.length;
      for (int i = 0; i < len; i++) {
        inputIds[i] = seq[i];
        inputMask[i] = 1;
        segmentIds[i] = 0;
      }
      final inputs = <Object>[
        [inputIds],
        [inputMask],
        [segmentIds],
      ];

      List<List<double>> logits;
      final outDims = interpreter.getOutputTensor(0).shape;
      if (outDims.length == 2 && outDims[0] == 1 && (_labels.isNotEmpty ? outDims[1] == _labels.length : true)) {
        logits = [List<double>.filled(outDims[1], 0)];
        final outputs = <int, Object>{0: logits};
        interpreter.runForMultipleInputs(inputs, outputs);
      } else {
        // Try pooled_output [1,768] then project to labels with a naive mean pooling (will be low confidence)
        final pooled = [List<double>.filled(outDims[1], 0)];
        final outputs = <int, Object>{0: pooled};
        interpreter.runForMultipleInputs(inputs, outputs);
        final numLabels = _labels.isNotEmpty ? _labels.length : 8;
        final reduced = List<double>.filled(numLabels, 0);
        final chunk = (pooled[0].length / numLabels).floor().clamp(1, pooled[0].length);
        for (int i = 0; i < numLabels; i++) {
          final start = i * chunk;
          final end = (i == numLabels - 1) ? pooled[0].length : (i + 1) * chunk;
          double sum = 0;
          for (int j = start; j < end; j++) {
            sum += pooled[0][j];
          }
          reduced[i] = sum / (end - start);
        }
        logits = [reduced];
      }

      final probs = _softmax(logits[0]);
      int bestIdx = 0;
      double bestVal = probs[0];
      for (int i = 1; i < probs.length; i++) {
        if (probs[i] > bestVal) {
          bestVal = probs[i];
          bestIdx = i;
        }
      }
      _lastConfidence = bestVal;
      final labels = _labels.isNotEmpty
          ? _labels
          : const <String>['Food', 'Coffee', 'Transport', 'Shopping', 'Bills', 'Health', 'Entertainment', 'Misc'];
      if (bestVal < 0.6) return null;
      return labels[bestIdx % labels.length];
    } catch (_) {
      return null;
    }
  }

  Future<String?> _classifyWithGemini(String text) async {
    // Premium/cloud toggle; disabled unless user opts in and provides API key.
    // Return null to fall back to on-device or rule-based.
    return null;
  }

  String? _ruleBased(String text) {
    final t = text.toLowerCase();
    final rules = <String, List<String>>{
      'Food': ['supermarket', 'grocery', 'market', 'restaurant', 'pizza', 'sushi', 'burger', 'kfc', 'mcdonald', 'bk'],
      'Coffee': ['coffee', 'cafe', 'starbucks', 'costa', 'espresso', 'latte', 'mocha'],
      'Transport': ['uber', 'bolt', 'taxi', 'metro', 'bus', 'ticket', 'fuel', 'gas', 'petrol', 'station', 'shell', 'total'],
      'Health': ['pharmacy', 'drugstore', 'pharma', 'rx'],
      'Shopping': ['electronics', 'tech', 'fashion', 'shirt', 'shoes', 'boutique', 'store'],
      'Bills': ['electricity', 'water', 'internet', 'telecom', 'utility'],
      'Entertainment': ['cinema', 'movie', 'theater', 'concert'],
      'Misc': ['misc', 'other'],
    };
    String? best;
    int bestScore = 0;
    rules.forEach((cat, kws) {
      int score = 0;
      for (final k in kws) {
        if (t.contains(k)) score++;
      }
      if (score > bestScore) {
        bestScore = score;
        best = cat;
      }
    });
    return best;
  }

  Future<double?> _predictAmount(String text) async {
    // Placeholder for a regression/classification head predicting total amount.
    // Return null to fallback to rule-based parser.
    return null;
  }

  Future<DateTime?> _predictDate(String text) async {
    // Placeholder for a sequence tagging / classification head predicting date.
    // Return null to fallback to rule-based parser.
    return null;
  }

  Map<String, int> _buildVocab(String vocabTxt) {
    final map = <String, int>{};
    final lines = vocabTxt.split('\n');
    for (int i = 0; i < lines.length; i++) {
      final tok = lines[i].trim();
      if (tok.isEmpty) continue;
      map[tok] = i;
    }
    return map;
  }

  List<int> _tokenize(String text) {
    final v = _vocab;
    if (v == null) return <int>[];
    final tokens = <int>[];
    final words = text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
    for (final w in words) {
      if (v.containsKey(w)) {
        tokens.add(v[w]!);
      } else {
        tokens.add(_unkId);
      }
      if (tokens.length >= _maxSeqLen - 2) break;
    }
    return tokens;
  }

  List<double> _softmax(List<double> x) {
    final m = x.reduce((a, b) => a > b ? a : b);
    final exps = x.map((e) => math.exp(e - m)).toList();
    final sum = exps.fold<double>(0, (a, b) => a + b);
    if (sum == 0) return List<double>.filled(x.length, 0);
    return exps.map((e) => e / sum).toList();
  }

  double? _regexAmount(String text) {
    final re = RegExp(r'(?:USD|EUR|£|€|\$|Ar|MGA)?\s*([0-9]{1,3}(?:[.,][0-9]{3})*(?:[.,][0-9]{2})|[0-9]+(?:[.,][0-9]{2}))');
    final m = re.allMatches(text);
    double? best;
    for (final mm in m) {
      final v = _normalizeNumber(mm.group(1)!);
      if (v != null && (best == null || v > best)) best = v;
    }
    return best;
  }

  DateTime? _regexDate(String text) {
    final p = RegExp(r'(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})');
    final m = p.firstMatch(text);
    if (m == null) return null;
    try {
      final a = int.parse(m.group(1)!);
      final b = int.parse(m.group(2)!);
      final c = int.parse(m.group(3)!);
      final year = c < 100 ? 2000 + c : c;
      // infer format by bounds
      if (a > 12 && b <= 12) {
        return DateTime(year, b, a);
      }
      return DateTime(year, a, b);
    } catch (_) {
      return null;
    }
  }

  double? _lastConfidence;

  double? _normalizeNumber(String raw) {
    var s = raw.trim();
    if (s.contains('.') && s.contains(',')) {
      final lastDot = s.lastIndexOf('.');
      final lastComma = s.lastIndexOf(',');
      if (lastComma > lastDot) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else {
      if (!s.contains('.') && s.contains(',')) {
        s = s.replaceAll(',', '.');
      } else {
        final parts = s.split('.');
        if (parts.length > 2) {
          final last = parts.removeLast();
          s = '${parts.join('')}.$last';
        }
      }
    }
    return double.tryParse(s);
  }
}

class MlExtractResult {
  final double? amount;
  final DateTime? date;
  final String? category;
  final double? confidence;

  MlExtractResult({this.amount, this.date, this.category, this.confidence});
}
