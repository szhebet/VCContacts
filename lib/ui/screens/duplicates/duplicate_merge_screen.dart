import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/business_card.dart';
import '../../../data/repositories/card_repository.dart';

enum _ExtraKind { none, phone, email, company }

/// Поля, которые можно взять из любой карточки пары.
class _MergeField {
  const _MergeField({
    required this.label,
    required this.display,
    required this.apply,
    this.extraKind = _ExtraKind.none,
  });

  final String label;
  final String Function(BusinessCard) display;
  final BusinessCard Function(BusinessCard target, BusinessCard source) apply;

  /// Для телефона/email/компании можно сохранить значение второй карточки
  /// ещё и в дополнительный список.
  final _ExtraKind extraKind;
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
  final Map<int, List<String>> _extraValues = {};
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
      extraKind: _ExtraKind.company,
    ),
    _MergeField(
      label: 'Телефон',
      display: (c) => c.phoneRaw.trim().isNotEmpty ? c.phoneRaw : c.phone,
      apply: (target, source) => target.copyWith(
        phone: source.phone,
        phoneRaw: source.phoneRaw,
      ),
      extraKind: _ExtraKind.phone,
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
      extraKind: _ExtraKind.email,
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

  static String _extraValue(_ExtraKind kind, BusinessCard card) {
    return switch (kind) {
      _ExtraKind.phone =>
        card.phoneRaw.trim().isNotEmpty ? card.phoneRaw : card.phone,
      _ExtraKind.email => card.email,
      _ExtraKind.company => card.company,
      _ExtraKind.none => '',
    };
  }

  String _otherExtraValue(int index) {
    final source = (_useRemove[index] ?? false) ? widget.keep : widget.remove;
    return _extraValue(_fields[index].extraKind, source).trim();
  }

  void _addExtra(int index) {
    final field = _fields[index];
    if (field.extraKind == _ExtraKind.none) return;
    // Добавляем значение карточки, которая НЕ выбрана основной.
    final value = _otherExtraValue(index);
    if (value.isEmpty) return;
    final values = _extraValues.putIfAbsent(index, () => []);
    final isPhone = field.extraKind == _ExtraKind.phone;
    if (isPhone) {
      final key = BusinessCard.phoneKey(value);
      final primary = (_useRemove[index] ?? false)
          ? widget.remove
          : widget.keep;
      final primaryKeys = {
        BusinessCard.phoneKey(primary.phone),
        BusinessCard.phoneKey(primary.phoneRaw),
      }..remove('');
      if (key.isNotEmpty && primaryKeys.contains(key)) return;
      if (values.any((v) => BusinessCard.phoneKey(v) == key)) return;
    } else if (values.any((v) => v.toLowerCase() == value.toLowerCase())) {
      return;
    }
    setState(() => values.add(value));
  }

  void _removeExtra(int index, String value) {
    setState(() => _extraValues[index]?.remove(value));
  }

  static List<String> _uniqueValues(Iterable<String> values) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in values) {
      final value = raw.trim();
      if (value.isEmpty) continue;
      if (seen.add(value.toLowerCase())) result.add(value);
    }
    return result;
  }

  BusinessCard _applyExtras(BusinessCard card) {
    var phones = [...card.extraPhones];
    var emails = [...card.extraEmails];
    var companies = [...card.extraCompanies];
    for (final entry in _extraValues.entries) {
      if (entry.value.isEmpty) continue;
      switch (_fields[entry.key].extraKind) {
        case _ExtraKind.phone:
          phones = _uniqueValues([...phones, ...entry.value]);
        case _ExtraKind.email:
          emails = _uniqueValues([...emails, ...entry.value]);
        case _ExtraKind.company:
          companies = _uniqueValues([...companies, ...entry.value]);
        case _ExtraKind.none:
          break;
      }
    }
    // Если пользователь сначала добавил значение как дополнительное,
    // а потом выбрал его основным — не дублируем его в списке.
    final primaryPhone =
        card.phoneRaw.trim().isNotEmpty ? card.phoneRaw : card.phone;
    phones.removeWhere(
      (value) => _sameValue(value, primaryPhone) ||
          _sameValue(value, card.phone),
    );
    emails.removeWhere((value) => _sameValue(value, card.email));
    companies.removeWhere((value) => _sameValue(value, card.company));

    return card.copyWith(
      extraPhones: phones,
      extraEmails: emails,
      extraCompanies: companies,
    );
  }

  static bool _sameValue(String first, String second) =>
      first.trim().toLowerCase() == second.trim().toLowerCase();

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
      merged = _applyExtras(merged);
      merged = merged.copyWith(
        myVcard: widget.keep.myVcard || widget.remove.myVcard,
        favorite: widget.keep.favorite || widget.remove.favorite,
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
                    if (_fields[i].extraKind != _ExtraKind.none) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _otherExtraValue(i).isEmpty
                              ? null
                              : () => _addExtra(i),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Дополнительный'),
                        ),
                      ),
                      if (_extraValues[i]?.isNotEmpty ?? false)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final value in _extraValues[i]!)
                                InputChip(
                                  label: Text(value),
                                  onDeleted: () => _removeExtra(i, value),
                                ),
                            ],
                          ),
                        ),
                    ],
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
