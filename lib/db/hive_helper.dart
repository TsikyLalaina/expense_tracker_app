import 'package:hive_flutter/hive_flutter.dart';

import '../models/expense.dart';

class HiveHelper {
  static const String expensesBox = 'expensesBox';

  static Future<void> init() async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(ExpenseAdapter().typeId)) {
      Hive.registerAdapter(ExpenseAdapter());
    }
    await Hive.openBox<Expense>(expensesBox);
  }

  static Box<Expense> expenseBox() => Hive.box<Expense>(expensesBox);
}

class ExpenseAdapter extends TypeAdapter<Expense> {
  @override
  final int typeId = 1;

  @override
  Expense read(BinaryReader reader) {
    final String id = reader.readString();
    final double amount = reader.readDouble();
    final String category = reader.readString();
    final int millis = reader.readInt();
    final String notes = reader.readString();
    return Expense(
      id: id,
      amount: amount,
      category: category,
      date: DateTime.fromMillisecondsSinceEpoch(millis),
      notes: notes?.isEmpty == true ? null : notes,
    );
  }

  @override
  void write(BinaryWriter writer, Expense obj) {
    writer
      ..writeString(obj.id)
      ..writeDouble(obj.amount)
      ..writeString(obj.category)
      ..writeInt(obj.date.millisecondsSinceEpoch)
      ..writeString(obj.notes ?? '');
  }
}
