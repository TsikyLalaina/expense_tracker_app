import 'package:flutter/foundation.dart';

// State Management: Model
@immutable
class Expense {
  final String id;
  final double amount;
  final String category;
  final DateTime date;
  final String? notes;

  const Expense({
    required this.id,
    required this.amount,
    required this.category,
    required this.date,
    this.notes,
  });
}
