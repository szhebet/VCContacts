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
  List<DuplicateCandidate> findCandidates(
    List<BusinessCard> cards, {
    Set<String> blockedPairs = const {},
  }) {
    final result = <DuplicateCandidate>[];
    for (var i = 0; i < cards.length; i++) {
      for (var j = i + 1; j < cards.length; j++) {
        final first = cards[i];
        final second = cards[j];
        if (first.id == second.id) continue;
        if (blockedPairs.contains(pairKey(first.id, second.id))) continue;
        final reasons = [
          for (final rule in rules)
            if (rule.matches(first, second)) rule.label,
        ];
        if (reasons.isEmpty) continue;
        result.add(DuplicateCandidate(
          first: first,
          second: second,
          reasons: reasons,
        ));
      }
    }
    return result;
  }

  static String pairKey(String firstId, String secondId) {
    final ids = [firstId, secondId]..sort();
    return '${ids[0]}\u0000${ids[1]}';
  }
}
