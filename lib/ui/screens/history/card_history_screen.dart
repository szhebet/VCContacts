import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/di/injector.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/business_card.dart';
import '../../../data/repositories/card_repository.dart';

/// История версий одной карточки.
///
/// В отличие от основного списка здесь показываются и закрытые версии,
/// и удалённая последняя версия.
class CardHistoryScreen extends StatefulWidget {
  const CardHistoryScreen({
    super.key,
    required this.rootId,
    required this.title,
  });

  final String rootId;
  final String title;

  @override
  State<CardHistoryScreen> createState() => _CardHistoryScreenState();
}

class _CardHistoryScreenState extends State<CardHistoryScreen> {
  List<BusinessCard> _versions = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final versions = await sl<CardRepository>().getHistory(widget.rootId);
      if (!mounted) return;
      versions.sort((a, b) => b.versionNumber.compareTo(a.versionNumber));
      setState(() {
        _versions = versions;
        _loading = false;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.userMessage ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось загрузить историю: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'История: ${widget.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _load,
                          child: const Text('Повторить'),
                        ),
                      ],
                    ),
                  ),
                )
              : _versions.isEmpty
                  ? const Center(child: Text('История пуста'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount: _versions.length,
                      itemBuilder: (_, index) {
                        final version = _versions[index];
                        final isCurrent =
                            version.validTo == null && !version.isDeleted;
                        return _VersionCard(
                          version: version,
                          isCurrent: isCurrent,
                          isDeleted: version.isDeleted,
                          initiallyExpanded: index == 0,
                        );
                      },
                    ),
    );
  }
}

class _VersionCard extends StatelessWidget {
  const _VersionCard({
    required this.version,
    required this.isCurrent,
    required this.isDeleted,
    required this.initiallyExpanded,
  });

  final BusinessCard version;
  final bool isCurrent;
  final bool isDeleted;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final from = DateFormat('dd.MM.yyyy HH:mm').format(version.versionStart);
    final to = version.validTo == null
        ? null
        : DateFormat('dd.MM.yyyy HH:mm').format(version.validTo!);
    final status = isDeleted
        ? 'Удалена'
        : isCurrent
            ? 'Текущая'
            : 'Заменена';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        title: Text(
          'Версия ${version.versionNumber}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          to == null ? '$from · $status' : '$from — $to · $status',
          style: TextStyle(
            color: isDeleted
                ? theme.colorScheme.error
                : isCurrent
                    ? theme.colorScheme.primary
                    : Colors.black54,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          _HistoryRow(label: 'Имя', value: version.fullName),
          _HistoryRow(label: 'Должность', value: version.position),
          _HistoryRow(label: 'Компания', value: version.company),
          for (final company in version.extraCompanies)
            _HistoryRow(label: 'Компания', value: company),
          _HistoryRow(
            label: 'Телефон',
            value: version.phoneRaw.isNotEmpty
                ? version.phoneRaw
                : version.phone,
          ),
          for (final phone in version.extraPhones)
            _HistoryRow(label: 'Телефон', value: phone),
          _HistoryRow(label: 'Email', value: version.email),
          for (final email in version.extraEmails)
            _HistoryRow(label: 'Email', value: email),
          _HistoryRow(label: 'Telegram', value: version.telegram),
          _HistoryRow(label: 'Сайт', value: version.website),
          _HistoryRow(label: 'Адрес', value: version.address),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              '$label:',
              style: const TextStyle(fontSize: 12, color: Colors.black45),
            ),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 14)),
          ),
        ],
      ),
    );
  }
}
