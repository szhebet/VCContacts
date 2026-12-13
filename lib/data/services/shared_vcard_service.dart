import 'package:flutter/services.dart';

/// Приём vCard, переданных через системное «Поделиться» или «Открыть с
/// помощью». Нативная часть копирует content:// URI в кэш и возвращает пути.
class SharedVCardService {
  static const MethodChannel _channel =
      MethodChannel('vccontacts/shared_vcard');

  /// Забирает vCard, с которыми приложение было запущено.
  Future<List<String>> takeInitial() async {
    try {
      final paths = await _channel.invokeListMethod<String>('takeInitial');
      return paths ?? const [];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Обрабатывает vCard, пришедшие при уже запущенном приложении.
  void setHandler(Future<void> Function(List<String> paths) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'onSharedVcards') return;
      final raw = call.arguments;
      if (raw is! List) return;
      final paths = [
        for (final item in raw)
          if (item is String && item.isNotEmpty) item,
      ];
      if (paths.isNotEmpty) await handler(paths);
    });
  }
}
