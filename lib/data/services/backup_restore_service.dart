import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/errors/app_exceptions.dart';
import '../models/business_card.dart';
import '../models/import_progress.dart';
import '../models/import_stats.dart';
import '../repositories/card_repository.dart';
import 'card_photo_service.dart';
import 'duplicate_checker.dart';
import 'voice_note_service.dart';

/// Результат восстановления базы из ZIP.
class BackupRestoreResult {
  const BackupRestoreResult({required this.stats});

  final ImportStats stats;
}

/// Восстановление карточек из ZIP, созданного [BackupService].
///
/// Импорт безопасен для непустой базы: карточки добавляются с новыми id и
/// не перезаписывают существующие. Фото и голосовые копируются в каталоги
/// приложения, поэтому ZIP можно удалить после импорта.
class BackupRestoreService {
  BackupRestoreService({
    required CardRepository repository,
    required CardPhotoService photos,
    required VoiceNoteService voiceNotes,
    Uuid? uuid,
    DuplicateChecker? checker,
  })  : _repository = repository,
        _photos = photos,
        _voiceNotes = voiceNotes,
        _uuid = uuid ?? const Uuid(),
        _checker = checker ?? DuplicateChecker();

  final CardRepository _repository;
  final CardPhotoService _photos;
  final VoiceNoteService _voiceNotes;
  final Uuid _uuid;
  final DuplicateChecker _checker;

  Future<BackupRestoreResult> restore(
    Uint8List bytes, {
    void Function(ImportProgress)? onProgress,
  }) async {
    onProgress?.call(const ImportProgress(phase: 'Чтение ZIP…'));
    await Future<void>.delayed(Duration.zero);

    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } on Object catch (e) {
      throw BackupException(
        'Не удалось прочитать ZIP: $e',
        userMessage: 'Файл базы повреждён или не является ZIP',
        cause: e,
      );
    }

    final manifestFile = archive.findFile('manifest.json');
    if (manifestFile == null) {
      throw const BackupException(
        'В ZIP нет manifest.json',
        userMessage: 'Это не файл резервной копии VCContacts',
      );
    }

    final Map<String, dynamic> manifest;
    try {
      final decoded = jsonDecode(utf8.decode(manifestFile.content));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('manifest.json is not an object');
      }
      manifest = decoded;
    } on Object catch (e) {
      throw BackupException(
        'Не удалось разобрать manifest.json: $e',
        userMessage: 'Файл базы повреждён',
        cause: e,
      );
    }

    final rawCards = manifest['cards'];
    if (rawCards is! List) {
      throw const BackupException(
        'В manifest.json нет списка cards',
        userMessage: 'Файл базы повреждён',
      );
    }

    onProgress?.call(ImportProgress(
      phase: 'Разбор базы…',
      total: rawCards.length,
    ));

    // Удалённые карточки нужны только для пропуска повторного импорта;
    // статистика потенциальных дублей считается по активным.
    final allExisting = (await _repository.getAll(
      includeDeleted: true,
      includeHistory: true,
    ))
        .toList();
    final activeCards = allExisting.where((card) => card.isCurrent).toList();
    final coverage = DuplicateCoverageIndex(_checker, allExisting);
    final importedCards = <BusinessCard>[];
    var duplicates = 0;
    var total = 0;
    var processed = 0;

    for (final raw in rawCards) {
      processed++;
      if (raw is! Map) {
        onProgress?.call(ImportProgress(
          phase: 'Загрузка контактов…',
          processed: processed,
          total: rawCards.length,
        ));
        if (processed % 25 == 0) await Future<void>.delayed(Duration.zero);
        continue;
      }
      final Map<String, Object?> map;
      try {
        map = raw.cast<String, Object?>();
      } on Object {
        onProgress?.call(ImportProgress(
          phase: 'Загрузка контактов…',
          processed: processed,
          total: rawCards.length,
        ));
        if (processed % 25 == 0) await Future<void>.delayed(Duration.zero);
        continue;
      }

      final BusinessCard base;
      try {
        base = _parseCard(map);
      } on Object {
        onProgress?.call(ImportProgress(
          phase: 'Загрузка контактов…',
          processed: processed,
          total: rawCards.length,
        ));
        if (processed % 25 == 0) await Future<void>.delayed(Duration.zero);
        continue;
      }
      total++;

      // Загружаемая карточка полностью покрыта существующей:
      // не копируем ни карточку, ни её медиа.
      if (coverage.findCovering(base) != null) {
        duplicates++;
      } else {
        BusinessCard card;
        try {
          card = await _restoreMedia(archive, map, base);
        } on Object {
          card = base;
        }
        try {
          await _repository.importCard(card);
          importedCards.add(card);
          activeCards.add(card);
          coverage.add(card);
        } on Object {
          // Если одна карточка не записалась, остальные всё равно импортируем.
        }
      }

      onProgress?.call(ImportProgress(
        phase: 'Загрузка контактов…',
        processed: processed,
        total: rawCards.length,
      ));
      if (processed % 25 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    final potential = _checker.countPotentialDuplicates(
      imported: importedCards,
      allCards: activeCards,
    );
    return BackupRestoreResult(
      stats: ImportStats(
        total: total,
        duplicatesSkipped: duplicates,
        imported: importedCards.length,
        potentialDuplicates: potential,
      ),
    );
  }

  BusinessCard _parseCard(Map<String, Object?> map) {
    final createdAt = _date(map['created_at']) ?? DateTime.now();
    final updatedAt = _date(map['updated_at']) ?? createdAt;

    return BusinessCard(
      id: _uuid.v4(),
      fullName: _str(map['full_name']),
      position: _str(map['position']),
      company: _str(map['company']),
      phone: _str(map['phone']),
      phoneRaw: _str(map['phone_raw']),
      extraPhones: _strings(map['extra_phones']),
      telegram: _str(map['telegram']),
      email: _str(map['email']),
      extraEmails: _strings(map['extra_emails']),
      extraCompanies: _strings(map['extra_companies']),
      website: _str(map['website']),
      address: _str(map['address']),
      notes: _str(map['notes']),
      tags: BusinessCard.normalizeTags(_strings(map['tags'])),
      otherText: _str(map['other_text']),
      event: _str(map['event']),
      ocrText: _str(map['ocr_text']),
      voiceNoteDurationMs: _int(map['voice_note_duration_ms']),
      verified: map['verified'] == true,
      myVcard: map['my_vcard'] == true,
      favorite: map['favorite'] == true,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Future<BusinessCard> _restoreMedia(
    Archive archive,
    Map<String, Object?> map,
    BusinessCard base,
  ) async {
    final photos = map['photos'];
    final photoMap = photos is Map
        ? photos.cast<Object?, Object?>()
        : const <Object?, Object?>{};
    final cardPhoto = _photoEntry(photoMap['card']);
    final ownerPhoto = _photoEntry(photoMap['owner']);
    final voiceEntry = map['voice_note']?.toString();

    final cardImagePath = await _restoreImage(
      archive,
      cardPhoto,
      prefix: 'card',
    );
    final ownerImagePath = await _restoreImage(
      archive,
      ownerPhoto,
      prefix: 'owner',
    );
    final voiceNotePath = await _restoreVoice(archive, voiceEntry);

    return base.copyWith(
      cardImagePath: cardImagePath,
      ownerImagePath: ownerImagePath,
      voiceNotePath: voiceNotePath,
    );
  }

  String? _photoEntry(Object? raw) {
    final value = raw?.toString().trim() ?? '';
    return value.isEmpty ? null : value;
  }

  Future<String?> _restoreImage(
    Archive archive,
    String? relativePath, {
    required String prefix,
  }) async {
    if (relativePath == null) return null;
    final file = archive.findFile(relativePath);
    if (file == null) return null;
    try {
      final ext = p.extension(relativePath).toLowerCase();
      return await _photos.saveImportedImage(
        file.content,
        prefix: prefix,
        extension: ext.isEmpty ? '.webp' : ext,
      );
    } on Object {
      return null;
    }
  }

  Future<String?> _restoreVoice(
    Archive archive,
    String? relativePath,
  ) async {
    if (relativePath == null) return null;
    final file = archive.findFile(relativePath);
    if (file == null) return null;
    try {
      final ext = p.extension(relativePath).toLowerCase();
      return await _voiceNotes.saveImportedNote(
        file.content,
        extension: ext.isEmpty ? '.wav' : ext,
      );
    } on Object {
      return null;
    }
  }

  static String _str(Object? value) => value?.toString().trim() ?? '';

  static int _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static DateTime? _date(Object? value) {
    final raw = value?.toString();
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  static List<String> _strings(Object? value) {
    if (value is! List) return const [];
    return [
      for (final item in value)
        if (item.toString().trim().isNotEmpty) item.toString().trim(),
    ];
  }
}
