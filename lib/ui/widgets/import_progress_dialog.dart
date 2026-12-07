import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/models/import_progress.dart';

/// Модальное окно с прогрессом импорта. Закрывается только программно.
class ImportProgressDialog extends StatelessWidget {
  const ImportProgressDialog({super.key, required this.progress});

  final ValueListenable<ImportProgress> progress;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Загрузка контактов'),
        content: ValueListenableBuilder<ImportProgress>(
          valueListenable: progress,
          builder: (_, value, __) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(value: value.value),
              const SizedBox(height: 12),
              Text(value.phase),
              if (value.total > 0) ...[
                const SizedBox(height: 4),
                Text('${value.processed} из ${value.total}'),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
