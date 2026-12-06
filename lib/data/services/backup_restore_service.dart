import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/errors/app_exceptions.dart';
import '../models/business_card.dart';
import '../repositories/card_repository.dart';
import 'card_photo_service.dart';
import 'voice_note_service.dart';

/// Результат восстановления базы из ZIP.
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.imported,
    required this.skipped,
  });

  final int imported;
  final int skipped;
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
  })  : _repository = repository,
        _photos = photos,
        _voiceNotes = voiceNotes,
        _uuid = uuid ?? const Uuid();

  final CardRepository _repository;
  final CardPhotoService _photos;
  final VoiceNoteService _voiceNotes;
  final Uuid _uuid;

  Future<BackupRestoreResult> restore(Uint8List bytes) async {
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

    var imported = 0;
    var skipped = 0;
    for (final raw in rawCards) {
      if (raw is! Map) {
        skipped++;
        continue;
      }
      try {
        final map = raw.cast<String, Object?>();
        final card = await _restoreCard(archive, map);
        await _repository.importCard(card);
        imported++;
      } on Object {
        skipped++;
      }
    }
    return BackupRestoreResult(imported: imported, skipped: skipped);
  }

  Future<BusinessCard> _restoreCard(
    Archive archive,
    Map<String, Object?> map,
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
      website: _str(map['website']),
      address: _str(map['address']),
      notes: _str(map['notes']),
      tags: BusinessCard.normalizeTags(_strings(map['tags'])),
      otherText: _str(map['other_text']),
      event: _str(map['event']),
      ocrText: _str(map['ocr_text']),
      cardImagePath: cardImagePath,
      ownerImagePath: ownerImagePath,
      voiceNotePath: voiceNotePath,
      voiceNoteDurationMs: _int(map['voice_note_duration_ms']),
      verified: map['verified'] == true,
      myVcard: map['my_vcard'] == true,
      createdAt: createdAt,
      updatedAt: updatedAt,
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
