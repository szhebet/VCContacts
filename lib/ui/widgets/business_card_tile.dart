import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/models/business_card.dart';

/// Элемент списка визиток: инициалы, имя, подпись, дата обновления.
class BusinessCardTile extends StatelessWidget {
  static final _dateFormat = DateFormat('dd.MM.yyyy');
  static final _whitespace = RegExp(r'\s+');

  const BusinessCardTile({
    super.key,
    required this.card,
    required this.onTap,
    this.onDelete,
    this.onLongPress,
    this.selected = false,
    this.selectionMode = false,
  });

  final BusinessCard card;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool selectionMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      color: selected
          ? theme.colorScheme.primaryContainer.withOpacity(0.45)
          : null,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress ?? onDelete,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              if (selectionMode) ...[
                Icon(
                  selected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: selected
                      ? theme.colorScheme.primary
                      : Colors.black38,
                ),
                const SizedBox(width: 10),
              ],
              _avatar(theme),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (card.displaySubtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        card.displaySubtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.black.withOpacity(0.55),
                        ),
                      ),
                    ],
                    if (card.event.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.local_activity_outlined,
                            size: 14,
                            color: Colors.black.withOpacity(0.45),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              card.event.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.black.withOpacity(0.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _dateFormat.format(card.updatedAt),
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.black.withOpacity(0.45),
                    ),
                  ),
                  if (card.verified)
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(Icons.verified,
                          size: 16, color: Color(0xFF2E7D32)),
                    )
                  else
                    const Icon(Icons.chevron_right, color: Colors.black26),
                  if (card.myVcard)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.qr_code_2,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  if (card.favorite)
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.star,
                        size: 16,
                        color: Color(0xFFF9A825),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Круглая аватарка: фото владельца визитки, если оно есть, иначе
  /// инициалы. Битый/удалённый файл не ломает список — откатываемся
  /// к инициалам через errorBuilder.
  Widget _avatar(ThemeData theme) {
    final path = card.ownerImagePath;
    if (path == null || path.trim().isEmpty) return _initialsAvatar(theme);
    return ClipOval(
      child: Image.file(
        File(path),
        width: 48,
        height: 48,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _initialsAvatar(theme),
      ),
    );
  }

  Widget _initialsAvatar(ThemeData theme) => CircleAvatar(
        radius: 24,
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Text(
          _initials(card),
          style: TextStyle(
            color: theme.colorScheme.onPrimaryContainer,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  static String _initials(BusinessCard card) {
    final source = card.fullName.trim().isNotEmpty
        ? card.fullName
        : (card.company.trim().isNotEmpty ? card.company : card.phone);
    final parts = source
        .split(_whitespace)
        .where((p) => p.isNotEmpty)
        .take(2)
        .toList();
    if (parts.isEmpty) return '?';
    return parts.map((p) => p[0].toUpperCase()).join();
  }
}
