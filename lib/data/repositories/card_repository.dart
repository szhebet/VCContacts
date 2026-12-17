import 'package:uuid/uuid.dart';

import '../../core/errors/app_exceptions.dart';
import '../models/business_card.dart';
import '../models/bulk_card_field.dart';
import '../local/card_database.dart';

/// Репозиторий визиток: единственная точка доступа к хранилищу.
/// Скрывает от бизнес-слоя детали SQL и формат БД.
class CardRepository {
  CardRepository(
    this._db, {
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final CardDatabase _db;
  final Uuid _uuid;

  /// Создать карточку или новую версию существующей.
  ///
  /// Версия создаётся только при изменении «версионируемых» полей (ФИО,
  /// компания, контакты, адрес и т.п.). Заметки, теги, мероприятие, медиа,
  /// verified и myVcard обновляются в текущей версии без записи в историю.
  Future<BusinessCard> saveDraft(BusinessCard draft,
      {String? existingId}) async {
    final now = DateTime.now();

    if (existingId == null) {
      final id = _uuid.v4();
      final card = draft.copyWith(
        id: id,
        rootId: id,
        versionNumber: 1,
        validFrom: now,
        clearValidTo: true,
        isDeleted: false,
        updatedAt: now,
      );
      await _db.insertCard(card, clearMyVcard: card.myVcard);
      return card;
    }

    final existing = await _db.getCurrentCardById(existingId);
    if (existing == null) {
      // Для новых черновиков из очереди сканирования id уже задан (это id
      // job'а), но строки в cards ещё нет. Если же строка есть, но не
      // current — это старая/удалённая версия, редактировать её нельзя.
      final anyVersion = await _db.getCardById(existingId);
      if (anyVersion != null) {
        throw const DatabaseException(
          'Текущая версия карточки не найдена',
          userMessage: 'Карточка уже изменена или удалена',
        );
      }
      final first = draft.copyWith(
        id: existingId,
        rootId: existingId,
        versionNumber: 1,
        validFrom: now,
        clearValidTo: true,
        isDeleted: false,
        updatedAt: now,
      );
      await _db.insertCard(first, clearMyVcard: first.myVcard);
      return first;
    }

    final target = draft.copyWith(
      id: existing.id,
      rootId: existing.rootId ?? existing.id,
      versionNumber: existing.versionNumber,
      validFrom: existing.validFrom,
      isDeleted: false,
      createdAt: existing.createdAt,
      updatedAt: now,
    );

    if (!_hasAnyChanges(existing, target)) return existing;

    if (_hasVersionedChanges(existing, target)) {
      final nextId = _uuid.v4();
      final next = target.copyWith(
        id: nextId,
        rootId: existing.rootId ?? existing.id,
        versionNumber: existing.versionNumber + 1,
        validFrom: now,
        clearValidTo: true,
        isDeleted: false,
        updatedAt: now,
      );
      await _db.replaceWithNewVersion(
        oldId: existing.id,
        replacedAt: now,
        next: next,
      );
      return next;
    }

    await _db.updateCard(target, clearMyVcard: target.myVcard);
    return target;
  }

  Future<BusinessCard?> getById(String id) => _db.getCardById(id);

  Future<BusinessCard?> getCurrentById(String id) =>
      _db.getCurrentCardById(id);

  Future<List<BusinessCard>> getHistory(String rootId) =>
      _db.getHistory(rootId);

  Future<List<BusinessCard>> getAll({
    String? query,
    bool? verified,
    bool includeDeleted = false,
    bool includeHistory = false,
  }) =>
      _db.getCards(
        query: query,
        verified: verified,
        includeDeleted: includeDeleted,
        includeHistory: includeHistory,
      );

  /// Вставка карточки при восстановлении резервной копии: id и даты уже
  /// заданы, поэтому saveDraft не подходит.
  Future<BusinessCard> importCard(BusinessCard card) async {
    final id = card.id.isEmpty ? _uuid.v4() : card.id;
    final imported = card.copyWith(
      id: id,
      rootId: card.rootId ?? id,
      versionNumber: card.versionNumber < 1 ? 1 : card.versionNumber,
      validFrom: card.validFrom ?? card.createdAt,
      clearValidTo: true,
      isDeleted: false,
    );
    await _db.insertCard(imported, clearMyVcard: imported.myVcard);
    return imported;
  }

  Future<void> markDuplicatePairAsNotDuplicate(String first, String second) =>
      _db.addDuplicateBlock(first, second);

  Future<Set<String>> getDuplicateBlockKeys() => _db.duplicateBlockKeys();

  /// Мягкое удаление: закрывает интервал текущей версии, карточка остаётся
  /// в БД и истории. Медиа не удаляем, чтобы запись можно было восстановить.
  Future<void> delete(String id) => _db.deleteCard(id);

  Future<List<BusinessCard>> getDeletedCards() => _db.getDeletedCards();

  Future<void> restoreDeleted(String id) async {
    final restored = await _db.restoreDeletedCard(id);
    if (restored != 1) {
      throw const DatabaseException(
        'Удалённая карточка не найдена',
        userMessage: 'Не удалось восстановить карточку',
      );
    }
  }

  Future<int> count() => _db.count();

  /// Массовая замена (или очистка при пустом значении) поля у выбранных
  /// карточек. Изменения идут через [saveDraft], чтобы сохранялись
  /// правила версионирования и истории.
  Future<int> replaceFieldForCards({
    required Iterable<String> cardIds,
    required BulkCardField field,
    required String value,
  }) async {
    var updated = 0;
    final seen = <String>{};
    for (final id in cardIds) {
      if (!seen.add(id)) continue;
      final current = await _db.getCurrentCardById(id);
      if (current == null) continue;
      final next = field.apply(current, value);
      await saveDraft(next, existingId: current.id);
      updated++;
    }
    return updated;
  }

  static bool _hasVersionedChanges(BusinessCard old, BusinessCard next) =>
      old.fullName != next.fullName ||
      old.position != next.position ||
      old.company != next.company ||
      old.phone != next.phone ||
      old.phoneRaw != next.phoneRaw ||
      !_sameList(old.extraPhones, next.extraPhones) ||
      old.telegram != next.telegram ||
      old.email != next.email ||
      !_sameList(old.extraEmails, next.extraEmails) ||
      !_sameList(old.extraCompanies, next.extraCompanies) ||
      old.website != next.website ||
      old.address != next.address;

  static bool _hasAnyChanges(BusinessCard old, BusinessCard next) =>
      _hasVersionedChanges(old, next) ||
      old.notes != next.notes ||
      old.voiceNotePath != next.voiceNotePath ||
      old.voiceNoteDurationMs != next.voiceNoteDurationMs ||
      !_sameList(old.tags, next.tags) ||
      old.otherText != next.otherText ||
      old.event != next.event ||
      old.ocrText != next.ocrText ||
      old.photoPath != next.photoPath ||
      old.cardImagePath != next.cardImagePath ||
      old.ownerImagePath != next.ownerImagePath ||
      old.verified != next.verified ||
      old.myVcard != next.myVcard ||
      old.favorite != next.favorite;

  static bool _sameList(List<String> first, List<String> second) {
    if (first.length != second.length) return false;
    for (var i = 0; i < first.length; i++) {
      if (first[i] != second[i]) return false;
    }
    return true;
  }
}
