import 'package:flutter/material.dart';

import '../models/expense.dart';

class ExpenseDetailsScreen extends StatelessWidget {
  const ExpenseDetailsScreen({super.key, required this.expense});

  final Expense expense;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Expense Details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _tile('Category', expense.category, leading: const Icon(Icons.category)),
          const Divider(height: 1),
          _tile('Amount', expense.amount.toStringAsFixed(2), leading: const Icon(Icons.attach_money)),
          const Divider(height: 1),
          _tile('Date', _formatDate(expense.date), leading: const Icon(Icons.event)),
          const Divider(height: 1),
          _tile('Notes', expense.notes ?? '-', leading: const Icon(Icons.notes)),
        ],
      ),
    );
  }

  Widget _tile(String title, String value, {Widget? leading}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: leading,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(value),
      ),
    );
  }

  String _formatDate(DateTime d) {
    final String mm = d.month.toString().padLeft(2, '0');
    final String dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }
}
