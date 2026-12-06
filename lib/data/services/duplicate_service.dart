import '../models/business_card.dart';
import '../repositories/card_repository.dart';
import 'duplicate_rules.dart';

/// Поиск дублей и сохранение решения «это не дубли».
class DuplicateService {
  DuplicateService(
    this._repository, {
    DuplicateDetector? detector,
  }) : _detector = detector ?? DuplicateDetector();

  final CardRepository _repository;
  final DuplicateDetector _detector;

  Future<List<DuplicateCandidate>> findCandidates() async {
    final cards = await _repository.getAll();
    final blocked = await _repository.getDuplicateBlockKeys();
    return _detector.findCandidates(cards, blockedPairs: blocked);
  }

  Future<void> markNotDuplicate(DuplicateCandidate candidate) =>
      _repository.markDuplicatePairAsNotDuplicate(
        candidate.first.id,
        candidate.second.id,
      );

  /// Сохраняет объединённую карточку и удаляет вторую.
  Future<BusinessCard> merge({
    required BusinessCard keep,
    required BusinessCard remove,
  }) async {
    final saved = await _repository.saveDraft(keep, existingId: keep.id);
    if (remove.id != keep.id) {
      await _repository.delete(remove.id);
    }
    return saved;
  }
}
