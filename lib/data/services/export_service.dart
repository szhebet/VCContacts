import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/errors/app_exceptions.dart';
import '../models/business_card.dart';

/// Локальный экспорт: vCard 3.0 и CSV.
/// Файлы пишутся во временный каталог приложения и отправляются через
/// системный share-sheet — данные уходят только туда, куда явно отправит
/// пользователь (никаких серверов).
class ExportService {
  /// vCard 3.0 — универсальный формат для «Контактов»/Google/Apple.
  String toVCard(BusinessCard card) {
    final nameParts = card.fullName.trim().split(RegExp(r'\s+'));
    final last = nameParts.isNotEmpty ? nameParts.first : '';
    final first = nameParts.length > 1 ? nameParts.sublist(1).join(' ') : '';

    final lines = [
      'BEGIN:VCARD',
      'VERSION:3.0',
      'N:$last;$first;;;',
      'FN:${card.fullName.trim()}',
      if (card.company.trim().isNotEmpty)
        'ORG:${card.company.trim().replaceAll(',', '\\,')}',
      for (final company in card.extraCompanies)
        if (company.trim().isNotEmpty)
          'ORG:${company.trim().replaceAll(',', '\\,')}',
      if (card.position.trim().isNotEmpty)
        'TITLE:${card.position.trim().replaceAll(',', '\\,')}',
      if (card.phone.trim().isNotEmpty) 'TEL;TYPE=CELL:${card.phone.trim()}',
      for (final phone in card.extraPhones)
        if (phone.trim().isNotEmpty) 'TEL;TYPE=CELL:${phone.trim()}',
      if (card.telegram.trim().isNotEmpty) 'X-TELEGRAM:${card.telegram.trim()}',
      if (card.email.trim().isNotEmpty)
        'EMAIL;TYPE=INTERNET:${card.email.trim()}',
      for (final email in card.extraEmails)
        if (email.trim().isNotEmpty)
          'EMAIL;TYPE=INTERNET:${email.trim()}',
      if (card.website.trim().isNotEmpty) 'URL:${card.website.trim()}',
      if (card.address.trim().isNotEmpty)
        'ADR;TYPE=WORK:;;${card.address.trim().replaceAll(',', '\\,')};;;;',
      // Заметки и теги намеренно не передаются в vCard.
      'REV:${DateTime.now().toIso8601String()}',
      'END:VCARD',
    ];
    return lines.join('\r\n');
  }

  /// vCard 4.0 для QR-кода. Отличается от vCard 3.0 URI-телефонами
  /// (`TEL;VALUE=uri:tel:...`) и поддержкой CATEGORIES для тегов.
  String toVCard4(
    BusinessCard card, {
    bool includeExtras = true,
    bool includeWebsite = true,
    bool includeAddress = true,
    bool includePosition = true,
  }) {
    final nameParts = card.fullName.trim().split(RegExp(r'\s+'));
    final last = nameParts.isNotEmpty ? nameParts.first : '';
    final first = nameParts.length > 1 ? nameParts.sublist(1).join(' ') : '';
    final phones = <String>[
      if (card.phone.trim().isNotEmpty) card.phone.trim(),
      if (card.phone.trim().isEmpty && card.phoneRaw.trim().isNotEmpty)
        card.phoneRaw.trim(),
      if (includeExtras)
        ...card.extraPhones.where((p) => p.trim().isNotEmpty),
    ];
    final lines = <String>[
      'BEGIN:VCARD',
      'VERSION:4.0',
      'N:${_vEscape(last)};${_vEscape(first)};;;',
      'FN:${_vEscape(card.fullName.trim())}',
      if (card.company.trim().isNotEmpty)
        'ORG:${_vEscape(card.company.trim())}',
      if (includeExtras)
        for (final company in card.extraCompanies)
          if (company.trim().isNotEmpty)
            'ORG:${_vEscape(company.trim())}',
      if (includePosition && card.position.trim().isNotEmpty)
        'TITLE:${_vEscape(card.position.trim())}',
      for (final phone in phones) 'TEL;TYPE=cell;VALUE=uri:${_telUri(phone)}',
      if (card.email.trim().isNotEmpty) 'EMAIL:${_vEscape(card.email.trim())}',
      if (includeExtras)
        for (final email in card.extraEmails)
          if (email.trim().isNotEmpty) 'EMAIL:${_vEscape(email.trim())}',
      if (includeWebsite && card.website.trim().isNotEmpty)
        'URL:${_vEscape(card.website.trim())}',
      if (includeAddress && card.address.trim().isNotEmpty)
        'ADR;TYPE=work:;;${_vEscape(card.address.trim())};;;;',
      // Заметки и теги намеренно не передаются в vCard.
      'REV:${DateTime.now().toUtc().toIso8601String()}',
      'END:VCARD',
    ];
    return lines.join('\r\n');
  }

  static String _telUri(String value) {
    final cleaned = value.replaceAll(RegExp(r'[^\d+]'), '');
    return 'tel:$cleaned';
  }

  static String _vEscape(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('\r\n', '\\n')
      .replaceAll('\r', '\\n')
      .replaceAll('\n', '\\n')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,');

  /// CSV с BOM (чтобы Excel корректно открыл кириллицу).
  String toCsv(List<BusinessCard> cards) {
    final buffer = StringBuffer('\uFEFF');
    buffer.writeln(
      'Имя;Должность;Компания;Доп. компании;Телефон;Telegram;Email;'
      'Доп. email;Сайт;Адрес;Заметки;Теги',
    );
    for (final c in cards.where((card) => card.isCurrent)) {
      final phones = [
        if (c.phone.trim().isNotEmpty) c.phone.trim(),
        ...c.extraPhones.where((p) => p.trim().isNotEmpty),
      ].join(' / ');
      buffer.writeln([
        _csv(c.fullName),
        _csv(c.position),
        _csv(c.company),
        _csv(c.extraCompanies.join(', ')),
        _csv(phones),
        _csv(c.telegram),
        _csv(c.email),
        _csv(c.extraEmails.join(', ')),
        _csv(c.website),
        _csv(c.address),
        _csv(c.notes),
        _csv(c.tags.join(', ')),
      ].join(';'));
    }
    return buffer.toString();
  }

  static String _csv(String v) =>
      '"${v.replaceAll('"', '""').replaceAll('\n', ' ')}"';

  /// Несколько vCard 3.0 в одном .vcf-файле — стандартный формат для
  /// импорта в «Контакты», Google Contacts и Apple Contacts.
  String toVCards(List<BusinessCard> cards) => cards
      .where((card) => card.isCurrent)
      .map(toVCard)
      .join('\r\n');

  /// Сохраняет vCard во временный каталог и открывает share-sheet.
  Future<XFileResult> shareVCard(BusinessCard card) async {
    if (!card.isCurrent) {
      throw const ExportException(
        'Карточка удалена',
        userMessage: 'Эту карточку нельзя экспортировать: она удалена',
      );
    }
    if (card.isEmpty) {
      throw const ExportException(
        'Пустая карточка не экспортируется',
        userMessage: 'Сначала заполните хотя бы одно поле',
      );
    }
    final file =
        await _writeTemp('${_safeFileName(card.fullName)}.vcf', toVCard(card));
    await _shareFile(file, 'Визитка ${card.fullName}'.trim());
    return XFileResult(file);
  }

  /// Сохраняет все переданные карточки одним .vcf и открывает share-sheet.
  /// Список обычно приходит из текущего отфильтрованного состояния списка.
  Future<XFileResult> shareVCards(List<BusinessCard> cards) async {
    final active = cards.where((card) => card.isCurrent).toList();
    if (active.isEmpty) {
      throw const ExportException(
        'Нет карточек для экспорта',
        userMessage: 'Нет контактов, удовлетворяющих фильтру',
      );
    }
    final file = await _writeTemp(
      'vc_contacts_${_stamp()}.vcf',
      toVCards(active),
    );
    await _shareFile(file, 'Экспорт ${active.length} контактов');
    return XFileResult(file);
  }

  /// Сохраняет CSV всех карточек и открывает share-sheet.
  Future<XFileResult> shareCsv(List<BusinessCard> cards) async {
    final active = cards.where((card) => card.isCurrent).toList();
    if (active.isEmpty) {
      throw const ExportException(
        'Нет карточек для экспорта',
        userMessage: 'Список визиток пуст',
      );
    }
    final file = await _writeTemp('vc_contacts_${_stamp()}.csv', toCsv(active));
    await _shareFile(file, 'Экспорт ${active.length} визиток');
    return XFileResult(file);
  }

  Future<File> _writeTemp(String name, String content) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, name));
      await file.writeAsString(content, flush: true);
      return file;
    } on Exception catch (e) {
      throw ExportException(
        'Не удалось записать файл экспорта: $e',
        userMessage: 'Не удалось сохранить файл',
        cause: e,
      );
    }
  }

  Future<void> _shareFile(File file, String text) async {
    try {
      await Share.shareXFiles([XFile(file.path)], text: text);
    } on Exception catch (e) {
      throw ExportException(
        'Share sheet недоступен: $e',
        userMessage: 'Не удалось открыть отправку файла',
        cause: e,
      );
    }
  }

  static String _safeFileName(String name) {
    // unicode: true — чтобы \p{L}/\p{N} работали с кириллицей.
    final cleaned =
        name.trim().replaceAll(RegExp(r'[^\p{L}\p{N}_-]+', unicode: true), '_');
    return cleaned.isEmpty ? 'contact_${_stamp()}' : cleaned;
  }

  static String _stamp() =>
      DateTime.now().millisecondsSinceEpoch.toRadixString(36);
}

class XFileResult {
  const XFileResult(this.file);
  final File file;
}
