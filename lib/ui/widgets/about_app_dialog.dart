import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_version.dart';

const String _developerEmail = 'szhebet@gmail.com';

/// Диалог «О программе»: версия сборки, контакт разработчика, копирование
/// версии в буфер обмена и закрытие по кнопке «Ок».
Future<void> showAboutAppDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _AboutAppDialog(),
  );
}

class _AboutAppDialog extends StatefulWidget {
  const _AboutAppDialog();

  @override
  State<_AboutAppDialog> createState() => _AboutAppDialogState();
}

class _AboutAppDialogState extends State<_AboutAppDialog> {
  bool _versionCopied = false;
  bool _emailCopied = false;

  Future<void> _copyVersion() async {
    await Clipboard.setData(const ClipboardData(text: appVersion));
    if (!mounted) return;
    setState(() => _versionCopied = true);
  }

  Future<void> _contactDeveloper() async {
    final uri = Uri(
      scheme: 'mailto',
      path: _developerEmail,
      queryParameters: const {'subject': 'VCContacts'},
    );
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw StateError('mail client is not available');
      }
    } on Object {
      // Если почтового клиента нет — хотя бы копируем адрес.
      await Clipboard.setData(const ClipboardData(text: _developerEmail));
      if (!mounted) return;
      setState(() => _emailCopied = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('О программе'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'VCContacts',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: SelectableText(
                  'Версия: $appVersion',
                  style: TextStyle(fontSize: 15),
                ),
              ),
              IconButton(
                tooltip: _versionCopied
                    ? 'Версия скопирована'
                    : 'Скопировать версию',
                onPressed: _copyVersion,
                icon: Icon(
                  _versionCopied ? Icons.check : Icons.copy_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _contactDeveloper,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Связаться с разработчиком: $_developerEmail'
                '${_emailCopied ? ' (адрес скопирован)' : ''}',
                style: TextStyle(
                  fontSize: 15,
                  color: theme.colorScheme.primary,
                  decoration: TextDecoration.underline,
                  decorationColor: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Ок'),
        ),
      ],
      actionsAlignment: MainAxisAlignment.end,
    );
  }
}
