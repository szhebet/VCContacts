import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/models/business_card.dart';
import '../../data/services/export_service.dart';

/// QR-код визитки в формате vCard 4.0.
///
/// Показывается на главном экране для карточки с флагом MyVcard и на
/// экране просмотра текущей карточки.
class VCardQrDialog extends StatelessWidget {
  const VCardQrDialog({super.key, required this.card});

  final BusinessCard card;

  static Future<void> show(BuildContext context, BusinessCard card) {
    return showDialog<void>(
      context: context,
      builder: (_) => VCardQrDialog(card: card),
    );
  }

  /// Подбираем реально валидный для QR вариант, а не просто считаем байты:
  /// у разных уровней коррекции и версий ёмкость отличается.
  _QrPayload? _payload() {
    final exporter = ExportService();
    final full = exporter.toVCard4(card);
    final withoutExtras = exporter.toVCard4(card, includeExtras: false);
    final minimal = exporter.toVCard4(
      card,
      includeExtras: false,
      includeWebsite: false,
      includeAddress: false,
      includePosition: false,
    );

    final attempts = [
      (full, QrErrorCorrectLevel.M),
      (withoutExtras, QrErrorCorrectLevel.M),
      (minimal, QrErrorCorrectLevel.M),
      // Если не помещается с M, пробуем менее устойчивую, но более ёмкую L.
      (full, QrErrorCorrectLevel.L),
      (withoutExtras, QrErrorCorrectLevel.L),
      (minimal, QrErrorCorrectLevel.L),
    ];
    for (final (data, level) in attempts) {
      final result = QrValidator.validate(
        data: data,
        version: QrVersions.auto,
        errorCorrectionLevel: level,
      );
      if (result.isValid) {
        return _QrPayload(qrCode: result.qrCode!);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final payload = _payload();
    // Не используем LayoutBuilder внутри AlertDialog: расчёт intrinsic
    // размеров диалога не поддерживает LayoutBuilder и виджет не строится.
    final qrSize = (MediaQuery.sizeOf(context).shortestSide * 0.6)
        .clamp(160.0, 260.0)
        .toDouble();
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.qr_code_2),
          SizedBox(width: 8),
          Expanded(child: Text('QR-код визитки')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (payload == null)
              const Text(
                'В карточке слишком много данных для одного QR-кода. '
                'Сократите поля карточки.',
                textAlign: TextAlign.center,
              )
            else
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFD7DEE8)),
                ),
                child: SizedBox(
                  width: qrSize,
                  height: qrSize,
                  child: CustomPaint(
                    painter: QrPainter.withQr(
                      qr: payload.qrCode,
                      gapless: true,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              card.displayTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'vCard 4.0 · отсканируйте камерой телефона',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}

class _QrPayload {
  const _QrPayload({required this.qrCode});

  final QrCode qrCode;
}
