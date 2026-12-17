import 'business_card.dart';

/// Поля, доступные для массовой замены в расширенном поиске.
enum BulkCardField {
  company('Компания'),
  event('Мероприятие'),
  tags('Теги');

  const BulkCardField(this.label);

  final String label;

  /// Применяет новое значение к карточке. Пустая строка очищает поле.
  BusinessCard apply(BusinessCard card, String rawValue) {
    final value = rawValue.trim();
    return switch (this) {
      BulkCardField.company => card.copyWith(company: value),
      BulkCardField.event => card.copyWith(event: value),
      BulkCardField.tags => card.copyWith(
            tags: value.isEmpty
                ? const []
                : BusinessCard.normalizeTags(value.split(RegExp(r'[,;]'))),
          ),
    };
  }
}
