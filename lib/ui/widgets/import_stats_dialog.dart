import 'package:flutter/material.dart';

import '../../data/models/import_stats.dart';

/// Окно статистики после импорта ZIP или vCard.
Future<void> showImportStatsDialog(
  BuildContext context,
  ImportStats stats,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Импорт завершён'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatLine(label: 'Контактов в файле', value: stats.total),
          _StatLine(
            label: 'Пропущено дублей',
            value: stats.duplicatesSkipped,
          ),
          _StatLine(label: 'Загружено', value: stats.imported),
          _StatLine(
            label: 'Из них потенциальные дубли',
            value: stats.potentialDuplicates,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Ок'),
        ),
      ],
    ),
  );
}

class _StatLine extends StatelessWidget {
  const _StatLine({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text('$label:')),
          const SizedBox(width: 12),
          Text(
            '$value',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
