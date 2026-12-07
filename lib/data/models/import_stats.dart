/// Статистика импорта контактов из ZIP или vCard.
class ImportStats {
  const ImportStats({
    required this.total,
    required this.duplicatesSkipped,
    required this.imported,
    required this.potentialDuplicates,
  });

  /// Контактов найдено в файле.
  final int total;

  /// Полных дублей, которые не были загружены повторно.
  final int duplicatesSkipped;

  /// Сколько карточек реально добавлено.
  final int imported;

  /// Из загруженных карточек: сколько имеют потенциальный дубль
  /// по правилам ФИО/телефона.
  final int potentialDuplicates;
}
