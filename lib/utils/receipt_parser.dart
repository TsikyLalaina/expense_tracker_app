import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class ReceiptParseResult {
  final double? amount;
  final DateTime? date;
  final List<String> items;
  final String? category;

  const ReceiptParseResult({this.amount, this.date, this.items = const [], this.category});
}

class ReceiptParser {
  static ReceiptParseResult parse(String text) {
    final lines = text.split(RegExp(r"\r?\n")).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final amount = _parseAmount(text, linesMeta: null);
    final date = _parseDate(text);
    final items = _parseItems(lines);
    final category = _inferCategory(lines, items);
    return ReceiptParseResult(amount: amount, date: date, items: items, category: category);
  }

  static ReceiptParseResult parseFromMl(RecognizedText recognized) {
    final List<_LineMeta> metas = <_LineMeta>[];
    final buffer = StringBuffer();
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        final text = line.text.trim();
        if (text.isEmpty) continue;
        buffer.writeln(text);
        final rect = line.boundingBox;
        metas.add(_LineMeta(text: text, left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom));
            }
    }

    final rawText = buffer.toString();
    final amount = _parseAmount(rawText, linesMeta: metas);
    final date = _parseDate(rawText, metas: metas);
    final items = _parseItems(metas.map((e) => e.text).toList(), linesMeta: metas);
    final category = _inferCategory(metas.map((e) => e.text).toList(), items);
    return ReceiptParseResult(amount: amount, date: date, items: items, category: category);
  }

  static double? _parseAmount(String text, {List<_LineMeta>? linesMeta}) {
    final totalHints = RegExp(r"\b(total|amount due|grand total|montant ttc|balance due|合計)\b", caseSensitive: false);
    final excludeHints = RegExp(r"\b(subtotal|tax|tip|cashback|discount|change)\b", caseSensitive: false);
    final priceRe = RegExp(r"(?:(?:USD|EUR|MGA|Ar|CHF|£|€|\$)\s*)?([0-9]{1,3}(?:[.,][0-9]{3})*(?:[.,][0-9]{2})|[0-9]+(?:[.,][0-9]{2}))\b");

    if (linesMeta == null || linesMeta.isEmpty) {
      // fallback to text-only heuristic
      final matches = priceRe.allMatches(text);
      if (matches.isEmpty) return null;
      double? best;
      for (final m in matches) {
        final v = _normalizeNumber(m.group(1)!);
        if (v != null && (best == null || v > best)) best = v;
      }
      return best;
    }

    // Score candidate lines
    final double maxBottom = linesMeta.map((e) => e.bottom).fold<double>(0, (a, b) => a > b ? a : b);
    final candidates = <_ScoredLine>[];
    for (final lm in linesMeta) {
      if (excludeHints.hasMatch(lm.text)) continue;
      final match = priceRe.firstMatch(lm.text);
      if (match == null) continue;
      final val = _normalizeNumber(match.group(1)!);
      if (val == null) continue;
      double score = 0;
      if (totalHints.hasMatch(lm.text)) score += 3;
      // Proximity to bottom
      final dy = (lm.bottom / (maxBottom == 0 ? 1 : maxBottom));
      if (dy > 0.6) score += 2; // lower section of receipt
      // Right alignment heuristic
      score += (lm.right) / (1 + lm.right.abs()) * 0.5;
      candidates.add(_ScoredLine(line: lm, value: val, score: score));
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final s = b.score.compareTo(a.score);
      if (s != 0) return s;
      // tie-breaker: larger value
      return b.value.compareTo(a.value);
    });
    return candidates.first.value;
  }

  static DateTime? _parseDate(String text, {List<_LineMeta>? metas}) {
    // Common formats: yyyy-mm-dd, dd/mm/yyyy, mm/dd/yyyy
    final monthNames = RegExp(r"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec|janvier|févr|mars|avr|mai|juin|juil|août|sept|oct|nov|déc)\b", caseSensitive: false);
    final patterns = <RegExp>[
      RegExp(r"(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})"), // yyyy-mm-dd
      RegExp(r"(\d{1,2})[-/.](\d{1,2})[-/.](20\d{2})"), // dd-mm-yyyy or mm-dd-yyyy
      RegExp(r"(\d{1,2})\s+${monthNames.pattern}\s+(20\d{2})", caseSensitive: false), // 31 Oct 2025
      RegExp(r"${monthNames.pattern}\s+(\d{1,2}),?\s+(20\d{2})", caseSensitive: false), // Oct 31, 2025
    ];

    DateTime? best;
    for (final p in patterns) {
      final m = p.firstMatch(text);
      if (m != null) {
        try {
          if (p.pattern.contains('20')) {
            // numeric formats
            if (m.groupCount >= 3) {
              final a = int.parse(m.group(1)!);
              final b = int.parse(m.group(2)!);
              final c = int.parse(m.group(3)!);
              final dt = (a > 1900) ? DateTime(a, b, c) : DateTime(c, b, a);
              if (_isReasonableDate(dt)) best ??= dt;
            }
          }
        } catch (_) {}
      }
    }
    // month-name parsing rough fallback
    if (best == null) {
      final m = monthNames.firstMatch(text);
      if (m != null) {
        // leave null if not confidently parsed
      }
    }
    return best;
  }

  static List<String> _parseItems(List<String> lines, {List<_LineMeta>? linesMeta}) {
    // Naive approach: pick lines that look like items (wordy and with optional price)
    final itemRegex = RegExp(r"^[A-Za-z].{2,}");
    final results = <String>[];
    for (final l in lines) {
      if (l.length >= 3 && itemRegex.hasMatch(l) && !l.toLowerCase().contains('total')) {
        results.add(l);
        if (results.length >= 10) break;
      }
    }
    return results;
  }

  static String? _inferCategory(List<String> lines, List<String> items) {
    final header = lines.take(6).join(' \n ').toLowerCase();
    final catMap = <String, List<String>>{
      'Food': ['supermarket', 'grocery', 'hyper', 'carrefour', 'aldi', 'lidl', 'restaurant', 'pizza', 'sushi', 'kfc', 'mcdonald', 'market'],
      'Coffee': ['coffee', 'cafe', 'starbucks', 'costa', 'espresso', 'latte'],
      'Transport': ['uber', 'bolt', 'taxi', 'metro', 'bus', 'ticket', 'fuel', 'gas', 'petrol', 'station', 'shell', 'total'],
      'Health': ['pharmacy', 'drugstore', 'pharma', 'rx'],
      'Shopping': ['electronics', 'tech', 'fashion', 'shirt', 'shoes', 'boutique'],
      'Bills': ['electricity', 'water', 'internet', 'telecom'],
    };

    String? byMerchant;
    for (final entry in catMap.entries) {
      for (final kw in entry.value) {
        if (header.contains(kw)) {
          byMerchant = entry.key;
          break;
        }
      }
      if (byMerchant != null) break;
    }
    if (byMerchant != null) return byMerchant;

    final itemsJoined = items.join(' \n ').toLowerCase();
    final scores = <String, int>{};
    for (final entry in catMap.entries) {
      int score = 0;
      for (final kw in entry.value) {
        if (itemsJoined.contains(kw)) score += 1;
      }
      scores[entry.key] = score;
    }
    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (sorted.isNotEmpty && sorted.first.value > 0) {
      return sorted.first.key;
    }
    return null;
  }

  static double? _normalizeNumber(String raw) {
    var s = raw.trim();
    // Infer decimal separator: if both present, assume last one is decimal
    if (s.contains('.') && s.contains(',')) {
      final lastDot = s.lastIndexOf('.');
      final lastComma = s.lastIndexOf(',');
      if (lastComma > lastDot) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else {
      // If only comma present, treat as decimal
      if (!s.contains('.') && s.contains(',')) {
        s = s.replaceAll(',', '.');
      } else {
        // Only dots: remove thousand separators heuristically
        final parts = s.split('.');
        if (parts.length > 2) {
          final last = parts.removeLast();
          s = '${parts.join('')}.$last';
        }
      }
    }
    return double.tryParse(s);
  }

  static bool _isReasonableDate(DateTime d) {
    final now = DateTime.now();
    final lower = DateTime(now.year - 2, now.month, now.day);
    final upper = DateTime(now.year + 1, now.month, now.day);
    return d.isAfter(lower) && d.isBefore(upper);
  }
}

class _LineMeta {
  final String text;
  final double left;
  final double right;
  final double top;
  final double bottom;
  _LineMeta({required this.text, required this.left, required this.right, required this.top, required this.bottom});
}

class _ScoredLine {
  final _LineMeta line;
  final double value;
  final double score;
  _ScoredLine({required this.line, required this.value, required this.score});
}
