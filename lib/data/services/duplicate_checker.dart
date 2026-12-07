import 'dart:convert';

import '../models/business_card.dart';
import 'duplicate_rules.dart';

/// Проверки для импорта: полный дубль и «потенциальный дубль».
///
/// Полный дубль — совпадают все содержательные поля карточки. Технические
/// данные (id, даты, пути к файлам, флаги выверки/MyVcard) не сравниваются:
/// после восстановления из ZIP они всегда новые.
class DuplicateChecker {
  DuplicateChecker({DuplicateDetector? detector})
      : _detector = detector ?? DuplicateDetector();

  final DuplicateDetector _detector;

  /// Есть ли в [existing] карточка, полностью совпадающая с [candidate].
  bool isFullDuplicate(
    BusinessCard candidate,
    Iterable<BusinessCard> existing,
  ) {
    for (final card in existing) {
      if (card.id != candidate.id && isFullDuplicatePair(candidate, card)) {
        return true;
      }
    }
    return false;
  }

  bool isFullDuplicatePair(BusinessCard first, BusinessCard second) =>
      contentSignature(first) == contentSignature(second);

  /// Быстрый ключ полного дубля: все содержательные поля в нормализованном
  /// виде. Позволяет проверять импорт через Set, а не перебор всех карточек.
  String contentSignature(BusinessCard card) => jsonEncode([
        _norm(card.fullName),
        _norm(card.position),
        _norm(card.company),
        _norm(card.phone),
        _norm(card.phoneRaw),
        _normList(card.extraPhones),
        _norm(card.telegram),
        _norm(card.email),
        _normList(card.extraEmails),
        _normList(card.extraCompanies),
        _norm(card.website),
        _norm(card.address),
        _norm(card.notes),
        _norm(card.otherText),
        _norm(card.event),
        _norm(card.ocrText),
        _normList(card.tags),
      ]);

  /// Все непустые поля [incoming] содержатся в [existing] и совпадают.
  ///
  /// Телефоны/email/компании сравниваются как наборы: значение загружаемой
  /// карточки должно найтись среди основных или дополнительных значений
  /// существующей. Дополнительные поля существующей допускаются — это и
  /// есть случай «в БД запись богаче загружаемой».
  bool isCoveredBy(BusinessCard existing, BusinessCard incoming) {
    bool covered(String current, String candidate) {
      final value = _norm(candidate);
      return value.isEmpty || _norm(current) == value;
    }

    if (!covered(existing.fullName, incoming.fullName) ||
        !covered(existing.position, incoming.position) ||
        !covered(existing.telegram, incoming.telegram) ||
        !covered(existing.website, incoming.website) ||
        !covered(existing.address, incoming.address) ||
        !covered(existing.notes, incoming.notes) ||
        !covered(existing.otherText, incoming.otherText) ||
        !covered(existing.event, incoming.event) ||
        !covered(existing.ocrText, incoming.ocrText)) {
      return false;
    }

    final existingPhones = _phones(existing);
    final incomingPhones = _phones(incoming);
    if (!incomingPhones.every(existingPhones.contains)) return false;

    final existingEmails = _emails(existing);
    final incomingEmails = _emails(incoming);
    if (!incomingEmails.every(existingEmails.contains)) return false;

    final existingCompanies = _companies(existing);
    final incomingCompanies = _companies(incoming);
    if (!incomingCompanies.every(existingCompanies.contains)) return false;

    final existingTags = _tags(existing);
    final incomingTags = _tags(incoming);
    if (!incomingTags.every(existingTags.contains)) return false;

    return true;
  }

  /// Ключи для быстрого поиска карточки, которая может покрывать [card].
  /// Достаточно любого совпавшего ключа, затем выполняется точная проверка
  /// [isCoveredBy].
  Set<String> contentKeys(BusinessCard card) {
    final keys = <String>{};
    void add(String field, String value) {
      final normalized = _norm(value);
      if (normalized.isNotEmpty) keys.add('$field:$normalized');
    }

    add('name', card.fullName);
    add('position', card.position);
    add('telegram', card.telegram);
    add('website', card.website);
    add('address', card.address);
    add('notes', card.notes);
    add('other', card.otherText);
    add('event', card.event);
    add('ocr', card.ocrText);
    for (final phone in _phones(card)) {
      keys.add('phone:$phone');
    }
    for (final email in _emails(card)) {
      keys.add('email:$email');
    }
    for (final company in _companies(card)) {
      keys.add('company:$company');
    }
    for (final tag in _tags(card)) {
      keys.add('tag:$tag');
    }
    return keys;
  }

  bool hasPotentialDuplicate(
    BusinessCard candidate,
    Iterable<BusinessCard> allCards,
  ) {
    for (final card in allCards) {
      if (card.id == candidate.id) continue;
      if (_detector.rules.any((rule) => rule.matches(candidate, card))) {
        return true;
      }
    }
    return false;
  }

  /// Сколько из [imported] имеют потенциальный дубль в итоговой базе.
  int countPotentialDuplicates({
    required Iterable<BusinessCard> imported,
    required Iterable<BusinessCard> allCards,
  }) {
    final potential = _detector.potentialDuplicateIds(allCards.toList());
    return imported.where((card) => potential.contains(card.id)).length;
  }

  static Set<String> _phones(BusinessCard card) {
    final values = <String>[
      card.phone,
      card.phoneRaw,
      ...card.extraPhones,
    ];
    return {
      for (final value in values)
        if (_digits(value).isNotEmpty) _digits(value),
    };
  }

  static String _digits(String value) {
    var digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 && digits.startsWith('8')) {
      digits = '7${digits.substring(1)}';
    } else if (digits.length == 10) {
      digits = '7$digits';
    }
    return digits;
  }

  static Set<String> _emails(BusinessCard card) => {
        for (final email in [card.email, ...card.extraEmails])
          if (_norm(email).isNotEmpty) _norm(email),
      };

  static Set<String> _companies(BusinessCard card) => {
        for (final company in [card.company, ...card.extraCompanies])
          if (_norm(company).isNotEmpty) _norm(company),
      };

  static Set<String> _tags(BusinessCard card) => {
        for (final tag in card.tags)
          if (_norm(tag).isNotEmpty) _norm(tag),
      };

  static String _norm(String value) => value.trim().toLowerCase();

  static List<String> _normList(List<String> values) {
    final result = values
        .map(_norm)
        .where((value) => value.isNotEmpty)
        .toList()
      ..sort();
    return result;
  }
}

/// Индекс существующих карточек для проверки покрытия при импорте.
class DuplicateCoverageIndex {
  DuplicateCoverageIndex(this._checker, Iterable<BusinessCard> cards) {
    for (final card in cards) {
      add(card);
    }
  }

  final DuplicateChecker _checker;
  final List<BusinessCard> _cards = [];
  final Map<String, List<int>> _byKey = {};

  void add(BusinessCard card) {
    final index = _cards.length;
    _cards.add(card);
    for (final key in _checker.contentKeys(card)) {
      _byKey.putIfAbsent(key, () => []).add(index);
    }
  }

  /// Карточка из БД, которая полностью покрывает [incoming], либо null.
  BusinessCard? findCovering(BusinessCard incoming) {
    final candidates = <int>{};
    for (final key in _checker.contentKeys(incoming)) {
      candidates.addAll(_byKey[key] ?? const []);
    }
    for (final index in candidates) {
      final existing = _cards[index];
      if (existing.id != incoming.id &&
          _checker.isCoveredBy(existing, incoming)) {
        return existing;
      }
    }
    return null;
  }
}
