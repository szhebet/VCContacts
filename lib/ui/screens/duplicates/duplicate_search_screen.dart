import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/business_card.dart';
import '../../../data/services/duplicate_rules.dart';
import '../../../data/services/duplicate_service.dart';
import 'duplicate_merge_screen.dart';

/// Последовательный разбор потенциальных дублей.
class DuplicateSearchScreen extends StatefulWidget {
  const DuplicateSearchScreen({super.key});

  @override
  State<DuplicateSearchScreen> createState() => _DuplicateSearchScreenState();
}

class _DuplicateSearchScreenState extends State<DuplicateSearchScreen> {
  List<DuplicateCandidate> _pairs = const [];
  bool _loading = true;
  bool _busy = false;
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
      final pairs = await sl<DuplicateService>().findCandidates();
      if (!mounted) return;
      setState(() {
        _pairs = pairs;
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
        _error = 'Не удалось найти дубли: $e';
      });
    }
  }

  Future<void> _markNotDuplicate(DuplicateCandidate candidate) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await sl<DuplicateService>().markNotDuplicate(candidate);
      if (!mounted) return;
      _show('Отмечено: это не дубли');
      await _load();
    } on AppException catch (e) {
      _show(e.userMessage ?? e.message);
    } on Object catch (e) {
      _show('Не удалось сохранить решение: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openMerge(DuplicateCandidate candidate) async {
    if (_busy) return;
    final merged = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DuplicateMergeScreen(
          keep: candidate.keep,
          remove: candidate.remove,
        ),
      ),
    );
    if (merged == true) {
      if (!mounted) return;
      _show('Дубли объединены');
      await _load();
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final candidate = _pairs.isEmpty ? null : _pairs.first;
    final keepId = candidate?.keep.id;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Поиск дублей'),
        actions: [
          IconButton(
            tooltip: 'Искать заново',
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _MessageView(
                  icon: Icons.error_outline,
                  title: 'Не удалось проверить дубли',
                  message: _error!,
                  actionLabel: 'Повторить',
                  onAction: _load,
                )
              : candidate == null
                  ? _MessageView(
                      icon: Icons.check_circle_outline,
                      title: 'Потенциальных дублей нет',
                      message: 'Все найденные пары уже разобраны или '
                          'помечены как «не дубли».',
                      actionLabel: 'Проверить снова',
                      onAction: _load,
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Проверить: ${_pairs.length}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (candidate.reasons.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    for (final reason in candidate.reasons)
                                      Chip(
                                        label: Text(
                                          reason,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 5,
                          child: _DuplicateCardPane(
                            card: candidate.first,
                            isKeep: candidate.first.id == keepId,
                          ),
                        ),
                        Divider(height: 1, color: theme.dividerColor),
                        Expanded(
                          flex: 5,
                          child: _DuplicateCardPane(
                            card: candidate.second,
                            isKeep: candidate.second.id == keepId,
                          ),
                        ),
                      ],
                    ),
      bottomNavigationBar: candidate == null || _loading || _error != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _markNotDuplicate(candidate),
                        child: const Text('Не дубль'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : () => _openMerge(candidate),
                        child: const Text('Дубль'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _DuplicateCardPane extends StatelessWidget {
  const _DuplicateCardPane({
    required this.card,
    required this.isKeep,
  });

  final BusinessCard card;
  final bool isKeep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: isKeep
          ? theme.colorScheme.primaryContainer.withOpacity(0.18)
          : null,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  card.displayTitle,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isKeep)
                const Chip(
                  label: Text('Останется'),
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.check, size: 16),
                ),
            ],
          ),
          if (card.displaySubtitle.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              card.displaySubtitle,
              style: const TextStyle(color: Colors.black54),
            ),
          ],
          const SizedBox(height: 8),
          _FieldLine(label: 'Телефон', value: card.phoneRaw.isNotEmpty
              ? card.phoneRaw
              : card.phone),
          _FieldLine(label: 'Telegram', value: card.telegram),
          _FieldLine(label: 'Email', value: card.email),
          _FieldLine(label: 'Сайт', value: card.website),
          _FieldLine(label: 'Адрес', value: card.address),
          _FieldLine(label: 'Заметки', value: card.notes),
          _FieldLine(label: 'Мероприятие', value: card.event),
          _FieldLine(label: 'Теги', value: card.tags.join(', ')),
          _FieldLine(label: 'Прочий текст', value: card.otherText),
          const SizedBox(height: 8),
          Text(
            'Заполнено полей: '
            '${DuplicateCandidate.filledFieldCount(card)}',
            style: const TextStyle(fontSize: 12, color: Colors.black45),
          ),
        ],
      ),
    );
  }
}

class _FieldLine extends StatelessWidget {
  const _FieldLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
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

class _MessageView extends StatelessWidget {
  const _MessageView({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Colors.black26),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}
