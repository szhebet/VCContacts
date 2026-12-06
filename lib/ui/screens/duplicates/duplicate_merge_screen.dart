import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/business_card.dart';
import '../../../data/repositories/card_repository.dart';

/// Поля, которые можно взять из любой карточки пары.
class _MergeField {
  const _MergeField({
    required this.label,
    required this.display,
    required this.apply,
  });

  final String label;
  final String Function(BusinessCard) display;
  final BusinessCard Function(BusinessCard target, BusinessCard source) apply;
}

/// Выбор полей при объединении двух дублей.
///
/// Слева (первый вариант) — значение карточки, которая останется.
/// Второй вариант — значение удаляемой карточки; его можно выбрать
/// для каждого поля отдельно.
class DuplicateMergeScreen extends StatefulWidget {
  const DuplicateMergeScreen({
    super.key,
    required this.keep,
    required this.remove,
  });

  final BusinessCard keep;
  final BusinessCard remove;

  @override
  State<DuplicateMergeScreen> createState() => _DuplicateMergeScreenState();
}

class _DuplicateMergeScreenState extends State<DuplicateMergeScreen> {
  final Map<int, bool> _useRemove = {};
  bool _saving = false;

  static final List<_MergeField> _fields = [
    _MergeField(
      label: 'Имя',
      display: (c) => c.fullName,
      apply: (target, source) => target.copyWith(fullName: source.fullName),
    ),
    _MergeField(
      label: 'Должность',
      display: (c) => c.position,
      apply: (target, source) => target.copyWith(position: source.position),
    ),
    _MergeField(
      label: 'Компания',
      display: (c) => c.company,
      apply: (target, source) => target.copyWith(company: source.company),
    ),
    _MergeField(
      label: 'Телефон',
      display: (c) => c.phoneRaw.trim().isNotEmpty ? c.phoneRaw : c.phone,
      apply: (target, source) => target.copyWith(
        phone: source.phone,
        phoneRaw: source.phoneRaw,
      ),
    ),
    _MergeField(
      label: 'Дополнительные телефоны',
      display: (c) => c.extraPhones.join(', '),
      apply: (target, source) =>
          target.copyWith(extraPhones: source.extraPhones),
    ),
    _MergeField(
      label: 'Telegram',
      display: (c) => c.telegram,
      apply: (target, source) => target.copyWith(telegram: source.telegram),
    ),
    _MergeField(
      label: 'Email',
      display: (c) => c.email,
      apply: (target, source) => target.copyWith(email: source.email),
    ),
    _MergeField(
      label: 'Сайт',
      display: (c) => c.website,
      apply: (target, source) => target.copyWith(website: source.website),
    ),
    _MergeField(
      label: 'Адрес',
      display: (c) => c.address,
      apply: (target, source) => target.copyWith(address: source.address),
    ),
    _MergeField(
      label: 'Заметки',
      display: (c) => c.notes,
      apply: (target, source) => target.copyWith(notes: source.notes),
    ),
    _MergeField(
      label: 'Прочий текст',
      display: (c) => c.otherText,
      apply: (target, source) => target.copyWith(otherText: source.otherText),
    ),
    _MergeField(
      label: 'Мероприятие',
      display: (c) => c.event,
      apply: (target, source) => target.copyWith(event: source.event),
    ),
    _MergeField(
      label: 'Теги',
      display: (c) => c.tags.join(', '),
      apply: (target, source) => target.copyWith(tags: source.tags),
    ),
  ];

  String _value(_MergeField field, BusinessCard card) {
    final value = field.display(card).trim();
    return value.isEmpty ? '—' : value;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      var merged = widget.keep;
      for (var i = 0; i < _fields.length; i++) {
        if (_useRemove[i] == true) {
          merged = _fields[i].apply(merged, widget.remove);
        }
      }
      merged = merged.copyWith(
        myVcard: widget.keep.myVcard || widget.remove.myVcard,
        verified: true,
      );
      final repository = sl<CardRepository>();
      await repository.saveDraft(merged, existingId: widget.keep.id);
      await repository.delete(widget.remove.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AppException catch (e) {
      _showError(e.userMessage ?? e.message);
    } on Object catch (e) {
      _showError('Не удалось объединить карточки: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Выверка дубля')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Text(
            'Останется: ${widget.keep.displayTitle}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Удаляемая карточка: ${widget.remove.displayTitle}',
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 12),
          Text(
            'Выберите значение для каждого поля. По умолчанию остаются '
            'данные первой карточки.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _fields.length; i++)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fields[i].label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    RadioListTile<bool>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      groupValue: _useRemove[i] ?? false,
                      onChanged: (value) =>
                          setState(() => _useRemove[i] = value ?? false),
                      title: Text(
                        _value(_fields[i], widget.keep),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    RadioListTile<bool>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      groupValue: _useRemove[i] ?? false,
                      onChanged: (value) =>
                          setState(() => _useRemove[i] = value ?? false),
                      title: Text(
                        _value(_fields[i], widget.remove),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Сохранить и удалить дубль'),
          ),
        ),
      ),
    );
  }
}
