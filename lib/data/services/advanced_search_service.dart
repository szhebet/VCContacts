import '../models/business_card.dart';

/// Поля, доступные в расширенном поиске.
enum AdvancedSearchField {
  fullName('Имя'),
  position('Должность'),
  company('Компания'),
  phone('Телефон'),
  email('Email'),
  telegram('Telegram'),
  website('Сайт'),
  address('Адрес'),
  notes('Заметки'),
  event('Мероприятие'),
  tags('Теги');

  const AdvancedSearchField(this.label);

  final String label;

  List<String> valuesFor(BusinessCard card) => switch (this) {
        AdvancedSearchField.fullName => [card.fullName],
        AdvancedSearchField.position => [card.position],
        AdvancedSearchField.company => [card.company, ...card.extraCompanies],
        AdvancedSearchField.phone => [
            card.phone,
            card.phoneRaw,
            ...card.extraPhones,
          ],
        AdvancedSearchField.email => [card.email, ...card.extraEmails],
        AdvancedSearchField.telegram => [card.telegram],
        AdvancedSearchField.website => [card.website],
        AdvancedSearchField.address => [card.address],
        AdvancedSearchField.notes => [card.notes],
        AdvancedSearchField.event => [card.event],
        AdvancedSearchField.tags => card.tags,
      };
}

enum AdvancedLogicOperator {
  and('И'),
  or('ИЛИ');

  const AdvancedLogicOperator(this.label);

  final String label;
}

class AdvancedSearchFilter {
  const AdvancedSearchFilter({
    required this.field,
    required this.pattern,
    this.logic = AdvancedLogicOperator.and,
  });

  final AdvancedSearchField field;
  final String pattern;

  /// Связь с предыдущим активным условием. У первого условия игнорируется.
  final AdvancedLogicOperator logic;

  bool get isEmpty => pattern.trim().isEmpty;
}

/// Поиск по подстрокам: `*` — любое количество любых символов.
/// Несколько условий объединяются логическим «И».
class AdvancedSearchService {
  const AdvancedSearchService();

  List<BusinessCard> search(
    List<BusinessCard> cards,
    List<AdvancedSearchFilter> filters,
  ) {
    final active = filters.where((filter) => !filter.isEmpty).toList();
    if (active.isEmpty) return cards;

    // AND имеет приоритет над OR: A И B ИЛИ C И D = (A & B) | (C & D).
    final groups = <List<AdvancedSearchFilter>>[];
    for (var i = 0; i < active.length; i++) {
      final filter = active[i];
      if (i == 0 || filter.logic == AdvancedLogicOperator.or) {
        groups.add([filter]);
      } else {
        groups.last.add(filter);
      }
    }

    return cards.where((card) {
      return groups.any((group) {
        return group.every((filter) {
          final values = filter.field.valuesFor(card);
          if (values.isEmpty) return false;
          return values.any((value) => matches(value, filter.pattern));
        });
      });
    }).toList();
  }

  /// `Ив*Пет` → `.*ив.*пет.*` (регистр не важен).
  static bool matches(String value, String pattern) {
    final normalizedPattern = pattern.trim().toLowerCase();
    if (normalizedPattern.isEmpty) return true;
    final buffer = StringBuffer('.*');
    for (final char in normalizedPattern.split('')) {
      if (char == '*') {
        buffer.write('.*');
      } else {
        buffer.write(RegExp.escape(char));
      }
    }
    buffer.write('.*');
    return RegExp(
      buffer.toString(),
      caseSensitive: false,
      unicode: true,
      dotAll: true,
    ).hasMatch(value.toLowerCase());
  }
}
