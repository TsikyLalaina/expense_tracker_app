import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/expense.dart';
import '../db/hive_helper.dart';

// State Management: Provider
class ExpenseProvider extends ChangeNotifier {
  final List<Expense> _expenses = <Expense>[];
  bool _isLoading = false;
  String? _error;
  final Completer<void> _initCompleter = Completer<void>();

  List<Expense> get expenses => List.unmodifiable(_expenses);
  bool get isLoading => _isLoading;
  String? get error => _error;
  Future<void> get initFuture => _initCompleter.future;

  Future<void> initialize() async {
    _setLoading(true);
    _setError(null);
    try {
      final box = HiveHelper.expenseBox();
      _expenses
        ..clear()
        ..addAll(box.values);
    } catch (e) {
      _setError('Failed to load expenses');
    } finally {
      _setLoading(false);
      if (!_initCompleter.isCompleted) {
        _initCompleter.complete();
      }
    }
  }

  Future<void> addExpense(Expense expense) async {
    try {
      final box = HiveHelper.expenseBox();
      await box.put(expense.id, expense);
      _expenses.add(expense);
      notifyListeners();
    } catch (e) {
      _setError('Failed to save expense');
    }
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void _setError(String? value) {
    _error = value;
    notifyListeners();
  }
}
