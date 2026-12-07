/// Прогресс импорта ZIP/vCard.
class ImportProgress {
  const ImportProgress({
    required this.phase,
    this.processed = 0,
    this.total = 0,
  });

  final String phase;
  final int processed;
  final int total;

  /// null — общий прогресс ещё неизвестен (индикатор без значения).
  double? get value {
    if (total <= 0) return null;
    return (processed / total).clamp(0.0, 1.0);
  }
}
