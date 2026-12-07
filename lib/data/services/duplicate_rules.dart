import '../models/business_card.dart';

/// Одно правило потенциального дубля.
///
/// Правила намеренно вынесены в отдельные классы: новые признаки (email,
/// сайт, Telegram и т.п.) добавляются без изменения UI и БД.
abstract class DuplicateRule {
  const DuplicateRule();

  /// Подпись для интерфейса: почему карточки попали в пару.
  String get label;

  bool matches(BusinessCard first, BusinessCard second);

  /// Ключи для индексного поиска. Карточки с одинаковым непустым ключом
  /// гарантированно матчатся по этому правилу (например, нормализованный
  /// телефон или набор слов ФИО). Правило без ключей работает через
  /// полный перебор пар.
  Iterable<String> keys(BusinessCard card) => const [];
}

/// Совпадение ФИО с точностью до перестановки слов.
///
/// Сравниваются нормализованные наборы слов, поэтому «Иван Петров» и
/// «Петров Иван» считаются одной парой. Слишком короткие имена (одно слово)
/// не сравниваем, чтобы не плодить ложные пары.
class FullNamePermutationRule extends DuplicateRule {
  const FullNamePermutationRule();

  @override
  String get label => 'Совпадает ФИО';

  @override
  bool matches(BusinessCard first, BusinessCard second) {
    final a = _nameWords(first.fullName);
    final b = _nameWords(second.fullName);
    if (a.length < 2 || b.length < 2) return false;
    return a.join('\u0000') == b.join('\u0000');
  }

  @override
  Iterable<String> keys(BusinessCard card) {
    final words = _nameWords(card.fullName);
    if (words.length < 2) return const [];
    return ['name:${words.join('\u0000')}'];
  }

  static List<String> _nameWords(String value) {
    final words = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    words.sort();
    return words;
  }
}

/// Совпадение любого телефона: основного, phoneRaw или дополнительных.
class SamePhoneRule extends DuplicateRule {
  const SamePhoneRule();

  @override
  String get label => 'Совпадает телефон';

  @override
  bool matches(BusinessCard first, BusinessCard second) {
    final a = _phones(first);
    final b = _phones(second);
    if (a.isEmpty || b.isEmpty) return false;
    return a.any(b.contains);
  }

  @override
  Iterable<String> keys(BusinessCard card) =>
      [for (final phone in _phones(card)) 'phone:$phone'];

  static Set<String> _phones(BusinessCard card) {
    final values = <String>[
      card.phone,
      card.phoneRaw,
      ...card.extraPhones,
    ];
    return {
      for (final value in values)
        if (_digits(value).length >= 7) _digits(value),
    };
  }

  static String _digits(String value) {
    var digits = value.replaceAll(RegExp(r'\D'), '');
    // Российский городской/мобильный формат: 8XXXXXXXXXX и +7XXXXXXXXXX —
    // один и тот же номер.
    if (digits.length == 11 && digits.startsWith('8')) {
      digits = '7${digits.substring(1)}';
    } else if (digits.length == 10) {
      digits = '7$digits';
    }
    return digits;
  }
}

/// Пара карточек, которая может быть дублем.
class DuplicateCandidate {
  const DuplicateCandidate({
    required this.first,
    required this.second,
    required this.reasons,
  });

  final BusinessCard first;
  final BusinessCard second;

  /// Сработавшие правила — показываются в интерфейсе.
  final List<String> reasons;

  /// Оставляем карточку с большим числом заполненных полей.
  BusinessCard get keep => filledFieldCount(first) >= filledFieldCount(second)
      ? first
      : second;

  BusinessCard get remove => identical(keep, first) ? second : first;

  static int filledFieldCount(BusinessCard card) {
    var count = {
      card.fullName,
      card.position,
      card.company,
      card.phone,
      card.phoneRaw,
      card.email,
      card.website,
      card.address,
      card.notes,
      card.otherText,
      card.event,
      card.telegram,
    }.where((value) => value.trim().isNotEmpty).length;
    if (card.extraPhones.isNotEmpty) count++;
    if (card.extraEmails.isNotEmpty) count++;
    if (card.extraCompanies.isNotEmpty) count++;
    if (card.tags.isNotEmpty) count++;
    if (card.cardImagePath != null) count++;
    if (card.voiceNotePath != null) count++;
    return count;
  }
}

/// Поиск потенциальных дублей по набору правил.
class DuplicateDetector {
  DuplicateDetector({List<DuplicateRule>? rules})
      : rules = rules ??
            const [
              FullNamePermutationRule(),
              SamePhoneRule(),
            ];

  final List<DuplicateRule> rules;

  /// Возвращает пары, ещё не помеченные пользователем как «не дубли».
  ///
  /// Для правил с ключами используется индекс по ключу: 1000 контактов
  /// с разными телефонами/ФИО не дают ~500 000 полных сравнений.
  List<DuplicateCandidate> findCandidates(
    List<BusinessCard> cards, {
    Set<String> blockedPairs = const {},
  }) {
    final found = <String, _PairAccumulator>{};
    final indexedRules = <DuplicateRule>[];
    final unindexedRules = <DuplicateRule>[];

    for (final rule in rules) {
      final canIndex = cards.any((card) => rule.keys(card).isNotEmpty);
      (canIndex ? indexedRules : unindexedRules).add(rule);
    }

    for (final rule in indexedRules) {
      final buckets = <String, List<BusinessCard>>{};
      for (final card in cards) {
        for (final key in rule.keys(card).toSet()) {
          buckets.putIfAbsent(key, () => []).add(card);
        }
      }
      for (final bucket in buckets.values) {
        for (var i = 0; i < bucket.length; i++) {
          for (var j = i + 1; j < bucket.length; j++) {
            _addPair(
              found,
              rule,
              bucket[i],
              bucket[j],
              blockedPairs,
            );
          }
        }
      }
    }

    // Пользовательские правила без индекса: fallback на полный перебор.
    for (final rule in unindexedRules) {
      for (var i = 0; i < cards.length; i++) {
        for (var j = i + 1; j < cards.length; j++) {
          _addPair(found, rule, cards[i], cards[j], blockedPairs);
        }
      }
    }

    return [
      for (final pair in found.values)
        DuplicateCandidate(
          first: pair.first,
          second: pair.second,
          reasons: pair.reasons.toList(),
        ),
    ];
  }

  /// id карточек, у которых есть хотя бы один потенциальный дубль.
  /// Используется при импорте для статистики без построения всех пар.
  Set<String> potentialDuplicateIds(List<BusinessCard> cards) {
    final result = <String>{};
    for (final rule in rules) {
      final canIndex = cards.any((card) => rule.keys(card).isNotEmpty);
      if (canIndex) {
        final buckets = <String, Set<String>>{};
        for (final card in cards) {
          for (final key in rule.keys(card).toSet()) {
            buckets.putIfAbsent(key, () => <String>{}).add(card.id);
          }
        }
        for (final ids in buckets.values) {
          if (ids.length > 1) result.addAll(ids);
        }
      } else {
        for (var i = 0; i < cards.length; i++) {
          for (var j = i + 1; j < cards.length; j++) {
            if (rule.matches(cards[i], cards[j])) {
              result.add(cards[i].id);
              result.add(cards[j].id);
            }
          }
        }
      }
    }
    return result;
  }

  static void _addPair(
    Map<String, _PairAccumulator> found,
    DuplicateRule rule,
    BusinessCard first,
    BusinessCard second,
    Set<String> blockedPairs,
  ) {
    if (first.id == second.id) return;
    final key = pairKey(first.id, second.id);
    if (blockedPairs.contains(key)) return;
    if (!rule.matches(first, second)) return;
    final existing = found[key];
    if (existing != null) {
      existing.reasons.add(rule.label);
      return;
    }
    found[key] = _PairAccumulator(
      first: first,
      second: second,
      reasons: {rule.label},
    );
  }

  static String pairKey(String firstId, String secondId) {
    final ids = [firstId, secondId]..sort();
    return '${ids[0]}\u0000${ids[1]}';
  }
}

class _PairAccumulator {
  _PairAccumulator({
    required this.first,
    required this.second,
    required this.reasons,
  });

  final BusinessCard first;
  final BusinessCard second;
  final Set<String> reasons;
}
