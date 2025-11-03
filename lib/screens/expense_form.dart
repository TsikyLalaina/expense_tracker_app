import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/expense.dart';
import '../providers/expense_provider.dart';
import '../utils/receipt_parser.dart';
import '../ml/ml_helper.dart';

class ExpenseForm extends StatefulWidget {
  const ExpenseForm({super.key});

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  String _category = 'Food';
  DateTime? _date;
  bool _submitting = false;
  bool _scanning = false;

  static const List<String> _categories = <String>[
    'Food',
    'Transport',
    'Coffee',
    'Shopping',
    'Bills',
    'Health',
    'Entertainment',
    'Misc',
  ];

  @override
  void dispose() {
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<bool> _ensurePermissions() async {
    final camera = await Permission.camera.request();
    // For Android 13+, READ_MEDIA_IMAGES; earlier, READ_EXTERNAL_STORAGE
    final photos = await Permission.photos.request().onError(
      (_, __) async => Permission.storage.request(),
    );
    return camera.isGranted &&
        (photos.isGranted || await Permission.storage.isGranted);
  }

  Future<void> _scanReceipt() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final ok = await _ensurePermissions();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Camera or photo permission denied')),
          );
        }
        return;
      }
      final picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (image == null) return; // user cancelled

      final recognizer = TextRecognizer();
      try {
        final inputImage = InputImage.fromFilePath(image.path);
        final recognizedText = await recognizer.processImage(inputImage);
        final rawText = recognizedText.text;
        if (rawText.trim().isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('No text detected in image')),
            );
          }
          return;
        }
        final result = ReceiptParser.parseFromMl(recognizedText);
        if (result.amount != null) {
          _amountCtrl.text = result.amount!.toStringAsFixed(2);
        }
        if (result.date != null) {
          _date = result.date;
        }
        // Store all extracted text into notes for full reference
        _notesCtrl.text = rawText.trim();
        // ML extraction (amount/date/category) with internal parser fallback
        final mlRes = await MlHelper.instance.extractFields(_notesCtrl.text);
        if (mlRes.amount != null) {
          _amountCtrl.text = mlRes.amount!.toStringAsFixed(2);
        }
        if (mlRes.date != null) {
          _date = mlRes.date;
        }
        if (mlRes.category != null && _categories.contains(mlRes.category)) {
          _category = mlRes.category!;
        }
        if (mounted) setState(() {});
      } finally {
        await recognizer.close();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Failed to scan receipt')));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _pickDate() async {
    final DateTime now = DateTime.now();
    final DateTime first = DateTime(now.year - 5);
    final DateTime last = DateTime(now.year + 5);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) {
      setState(() => _date = picked);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_date == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please select a date')));
      return;
    }
    setState(() => _submitting = true);
    try {
      final double amount = double.parse(_amountCtrl.text.trim());
      final Expense expense = Expense(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        amount: amount,
        category: _category,
        date: _date!,
        notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      );
      await context.read<ExpenseProvider>().addExpense(expense);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Failed to add expense')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxWidth = constraints.maxWidth;
        final double contentWidth = maxWidth > 700 ? 600 : maxWidth;
        return Scaffold(
          appBar: AppBar(title: const Text('Add Expense')),
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: contentWidth),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _scanning ? null : _scanReceipt,
                              icon: _scanning
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.document_scanner_outlined),
                              label: const Text('Scan Receipt'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Amount',
                          prefixText: r'$ ',
                        ),
                        validator: (String? v) {
                          if (v == null || v.trim().isEmpty)
                            return 'Enter amount';
                          final double? parsed = double.tryParse(v.trim());
                          if (parsed == null) return 'Enter a valid number';
                          if (parsed <= 0) return 'Amount must be > 0';
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _category,
                        items: _categories
                            .map(
                              (String c) => DropdownMenuItem<String>(
                                value: c,
                                child: Text(c),
                              ),
                            )
                            .toList(),
                        onChanged: (String? v) =>
                            setState(() => _category = v ?? _category),
                        decoration: const InputDecoration(
                          labelText: 'Category',
                        ),
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: _pickDate,
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Date'),
                          child: Text(
                            _date == null
                                ? 'Tap to pick a date'
                                : '${_date!.year}-${_date!.month.toString().padLeft(2, '0')}-${_date!.day.toString().padLeft(2, '0')}',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _notesCtrl,
                        decoration: const InputDecoration(labelText: 'Notes'),
                        maxLines: 3,
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _submitting ? null : _submit,
                          icon: _submitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check),
                          label: const Text('Save Expense'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
