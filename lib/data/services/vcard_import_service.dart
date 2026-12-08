import 'dart:convert';
import 'dart:typed_data';

import '../models/business_card.dart';
import '../models/import_progress.dart';
import '../models/import_stats.dart';
import '../repositories/card_repository.dart';
import 'duplicate_checker.dart';
import 'vcard_parser.dart';

class VCardImportResult {
  const VCardImportResult({required this.stats});

  final ImportStats stats;
}

/// Импорт контактов из .vcf (одного или нескольких vCard).
///
/// Полные дубли существующих карточек пропускаются; карточки с любым
/// отличием добавляются с новыми id и не перезаписывают существующие.
class VCardImportService {
  VCardImportService(
    this._repository, {
    VCardParser? parser,
    DuplicateChecker? checker,
  })  : _parser = parser ?? const VCardParser(),
        _checker = checker ?? DuplicateChecker();

  final CardRepository _repository;
  final VCardParser _parser;
  final DuplicateChecker _checker;

  Future<VCardImportResult> importBytes(
    Uint8List bytes, {
    void Function(ImportProgress)? onProgress,
  }) {
    onProgress?.call(const ImportProgress(phase: 'Чтение файла…'));
    var text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    return importText(text, onProgress: onProgress);
  }

  Future<VCardImportResult> importText(
    String text, {
    void Function(ImportProgress)? onProgress,
  }) async {
    onProgress?.call(const ImportProgress(phase: 'Разбор vCard…'));
    final cards = _parser.parseAll(text);
    // Удалённые карточки тоже участвуют в проверке: импорт ранее удалённой
    // карточки должен быть пропущен. В статистику потенциальных дублей они
    // не попадают.
    final allExisting = (await _repository.getAll(
      includeDeleted: true,
      includeHistory: true,
    ))
        .toList();
    final activeCards = allExisting.where((card) => card.isCurrent).toList();
    final coverage = DuplicateCoverageIndex(_checker, allExisting);
    final importedCards = <BusinessCard>[];
    var duplicates = 0;
    var processed = 0;
    final total = cards.length;

    for (final BusinessCard card in cards) {
      if (coverage.findCovering(card) != null) {
        duplicates++;
      } else {
        try {
          final saved = await _repository.saveDraft(card);
          importedCards.add(saved);
          activeCards.add(saved);
          coverage.add(saved);
        } on Object {
          // Повреждённую/несохраняемую карточку пропускаем, остальные
          // контакты файла всё равно импортируются.
        }
      }
      processed++;
      onProgress?.call(ImportProgress(
        phase: 'Загрузка контактов…',
        processed: processed,
        total: total,
      ));
      if (processed % 25 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    final potential = _checker.countPotentialDuplicates(
      imported: importedCards,
      allCards: activeCards,
    );

    return VCardImportResult(
      stats: ImportStats(
        total: cards.length,
        duplicatesSkipped: duplicates,
        imported: importedCards.length,
        potentialDuplicates: potential,
      ),
    );
  }
}
