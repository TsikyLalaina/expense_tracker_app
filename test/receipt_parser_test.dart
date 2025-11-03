import 'package:flutter_test/flutter_test.dart';
import 'package:expense_tracker_app/utils/receipt_parser.dart';

void main() {
  group('ReceiptParser', () {
    test('parses amount and date from text', () {
      const sample = r'''
        Supermarket XYZ
        2025-10-31
        Milk 2.50
        Bread 1.20
        TOTAL $3.70
      ''';
      final result = ReceiptParser.parse(sample);
      expect(result.amount, closeTo(3.70, 0.001));
      expect(result.date, DateTime(2025, 10, 31));
      expect(result.items.isNotEmpty, true);
    });

    test('handles empty text gracefully', () {
      final result = ReceiptParser.parse('');
      expect(result.amount, isNull);
      expect(result.date, isNull);
      expect(result.items, isEmpty);
    });
  });
}
