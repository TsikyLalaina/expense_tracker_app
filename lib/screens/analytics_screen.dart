import 'dart:io';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/expense.dart';
import '../providers/expense_provider.dart';

class AnalyticsScreen extends StatelessWidget {
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ExpenseProvider>();
    return FutureBuilder<void>(
      future: provider.initFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done || provider.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        final expenses = provider.expenses;
        if (expenses.isEmpty) return const Center(child: Text('No data yet'));

        final categoryTotals = _aggregateByCategory(expenses);
        final monthSeries = _aggregateByMonth(expenses);
        final prediction = _predictNextMonth(monthSeries);

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final contentW = maxW > 900 ? 900.0 : maxW;
            return Align(
              alignment: Alignment.topCenter,
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: contentW),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Spend by Category', style: TextStyle(fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 12),
                                      AspectRatio(
                                        aspectRatio: 1.2,
                                        child: PieChart(
                                          PieChartData(
                                            sectionsSpace: 2,
                                            centerSpaceRadius: 0,
                                            sections: _buildPieSections(categoryTotals),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      _buildPieLegend(categoryTotals),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Monthly Spend', style: TextStyle(fontWeight: FontWeight.w600)),
                                const SizedBox(height: 8),
                                if (prediction != null)
                                  Text('Next month prediction: ${prediction.toStringAsFixed(2)}', style: const TextStyle(color: Colors.blueGrey)),
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 260,
                                  child: LineChart(
                                    _buildLineChartData(monthSeries),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Align(
                          alignment: Alignment.centerRight,
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              final path = await _exportCsv(expenses);
                              await Share.shareXFiles([XFile(path)], text: 'Expense export');
                            },
                            icon: const Icon(Icons.ios_share),
                            label: const Text('Export CSV'),
                          ),
                        )
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Map<String, double> _aggregateByCategory(List<Expense> expenses) {
    final map = <String, double>{};
    for (final e in expenses) {
      map.update(e.category, (v) => v + e.amount, ifAbsent: () => e.amount);
    }
    return map;
  }

  // Returns ordered map of yyyy-MM -> total
  Map<String, double> _aggregateByMonth(List<Expense> expenses) {
    final map = <String, double>{};
    for (final e in expenses) {
      final key = '${e.date.year.toString().padLeft(4, '0')}-${e.date.month.toString().padLeft(2, '0')}';
      map.update(key, (v) => v + e.amount, ifAbsent: () => e.amount);
    }
    final keys = map.keys.toList()..sort();
    return {for (final k in keys) k: map[k]!};
  }

  double? _predictNextMonth(Map<String, double> monthSeries) {
    if (monthSeries.length < 2) return null;
    final values = monthSeries.values.toList();
    final n = values.length;
    final xs = List<double>.generate(n, (i) => i.toDouble());
    final sumX = xs.reduce((a, b) => a + b);
    final sumY = values.reduce((a, b) => a + b);
    double sumXY = 0, sumXX = 0;
    for (int i = 0; i < n; i++) {
      sumXY += xs[i] * values[i];
      sumXX += xs[i] * xs[i];
    }
    final denom = (n * sumXX - sumX * sumX);
    if (denom == 0) return null;
    final slope = (n * sumXY - sumX * sumY) / denom;
    final intercept = (sumY - slope * sumX) / n;
    final nextX = n.toDouble();
    final pred = intercept + slope * nextX;
    if (pred.isNaN || pred.isInfinite) return null;
    return math.max(0, pred);
  }

  List<PieChartSectionData> _buildPieSections(Map<String, double> data) {
    final total = data.values.fold<double>(0, (a, b) => a + b);
    final colors = _palette();
    int i = 0;
    return data.entries.map((e) {
      final color = colors[i++ % colors.length];
      final percent = total > 0 ? (e.value / total * 100) : 0;
      return PieChartSectionData(
        color: color,
        value: e.value,
        title: '${percent.toStringAsFixed(0)}%',
        titleStyle: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
      );
    }).toList();
  }

  Widget _buildPieLegend(Map<String, double> data) {
    final colors = _palette();
    final total = data.values.fold<double>(0, (a, b) => a + b);
    int i = 0;
    final items = data.entries.map((e) {
      final color = colors[i++ % colors.length];
      final percent = total > 0 ? (e.value / total * 100) : 0;
      return Padding(
        padding: const EdgeInsets.only(right: 12, bottom: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text('${e.key} • ${percent.toStringAsFixed(0)}%'),
          ],
        ),
      );
    }).toList();
    return Wrap(children: items);
  }

  List<Color> _palette() => const [
        Colors.blue,
        Colors.green,
        Colors.orange,
        Colors.purple,
        Colors.red,
        Colors.teal,
        Colors.indigo,
        Colors.brown,
      ];

  LineChartData _buildLineChartData(Map<String, double> monthSeries) {
    final spots = <FlSpot>[];
    final labels = monthSeries.keys.toList();
    for (int i = 0; i < labels.length; i++) {
      spots.add(FlSpot(i.toDouble(), monthSeries.values.elementAt(i)));
    }
    return LineChartData(
      minX: 0,
      maxX: spots.isEmpty ? 0 : spots.last.x,
      lineTouchData: const LineTouchData(enabled: true),
      gridData: const FlGridData(show: true),
      titlesData: FlTitlesData(
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 40)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 1,
            getTitlesWidget: (value, meta) {
              final idx = value.toInt();
              if (idx < 0 || idx >= labels.length) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(labels[idx].substring(5), style: const TextStyle(fontSize: 10)),
              );
            },
          ),
        ),
      ),
      borderData: FlBorderData(show: true),
      lineBarsData: [
        LineChartBarData(
          isCurved: true,
          color: Colors.blue,
          barWidth: 3,
          dotData: const FlDotData(show: false),
          spots: spots,
        ),
      ],
    );
  }

  Future<String> _exportCsv(List<Expense> expenses) async {
    final sb = StringBuffer('id,amount,category,date,notes\n');
    for (final e in expenses) {
      final notesEscaped = (e.notes ?? '').replaceAll('"', '""');
      sb.writeln('${e.id},${e.amount.toStringAsFixed(2)},${e.category},${_fmtDate(e.date)},"$notesEscaped"');
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/expenses.csv');
    await file.writeAsString(sb.toString());
    return file.path;
  }

  String _fmtDate(DateTime d) {
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }
}
