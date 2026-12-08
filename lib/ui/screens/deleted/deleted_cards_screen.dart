import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/di/injector.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/business_card.dart';
import '../../../data/repositories/card_repository.dart';
import '../edit/edit_card_screen.dart';

/// Удалённые визитки: можно отредактировать или восстановить.
class DeletedCardsScreen extends StatefulWidget {
  const DeletedCardsScreen({super.key});

  @override
  State<DeletedCardsScreen> createState() => _DeletedCardsScreenState();
}

class _DeletedCardsScreenState extends State<DeletedCardsScreen> {
  List<BusinessCard> _cards = const [];
  bool _loading = true;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cards = await sl<CardRepository>().getDeletedCards();
      if (!mounted) return;
      setState(() {
        _cards = cards;
        _loading = false;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.userMessage ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось загрузить удалённые карточки: $e';
      });
    }
  }

  Future<void> _restore(BusinessCard card) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Восстановить карточку?'),
        content: Text('«${card.displayTitle}» снова появится в списке.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Восстановить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await sl<CardRepository>().restoreDeleted(card.id);
      if (!mounted) return;
      _show('Карточка восстановлена');
      await _load();
    } on AppException catch (e) {
      if (mounted) _show(e.userMessage ?? e.message);
    } on Object catch (e) {
      if (mounted) _show('Не удалось восстановить карточку: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(BusinessCard card) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Для редактирования карточку нужно вернуть в актуальные.
      await sl<CardRepository>().restoreDeleted(card.id);
      final current = await sl<CardRepository>().getCurrentById(card.id);
      if (!mounted) return;
      if (current == null) {
        _show('Не удалось открыть карточку для редактирования');
        await _load();
        return;
      }
      await Navigator.of(context).push<BusinessCard>(
        MaterialPageRoute(builder: (_) => EditCardScreen(draft: current)),
      );
      if (mounted) await _load();
    } on AppException catch (e) {
      if (mounted) _show(e.userMessage ?? e.message);
    } on Object catch (e) {
      if (mounted) _show('Не удалось отредактировать карточку: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Удалённые визитки: ${_cards.length}'),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _load,
                          child: const Text('Повторить'),
                        ),
                      ],
                    ),
                  ),
                )
              : _cards.isEmpty
                  ? const Center(
                      child: Text('Удалённых визиток нет'),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount: _cards.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        final card = _cards[index];
                        return _DeletedCardTile(
                          card: card,
                          enabled: !_busy,
                          onEdit: () => _edit(card),
                          onRestore: () => _restore(card),
                        );
                      },
                    ),
    );
  }
}

class _DeletedCardTile extends StatelessWidget {
  const _DeletedCardTile({
    required this.card,
    required this.enabled,
    required this.onEdit,
    required this.onRestore,
  });

  final BusinessCard card;
  final bool enabled;
  final VoidCallback onEdit;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final deletedAt = card.validTo ?? card.updatedAt;
    final date = DateFormat('dd.MM.yyyy HH:mm').format(deletedAt);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const CircleAvatar(
          child: Icon(Icons.delete_outline),
        ),
        title: Text(
          card.displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            if (card.displaySubtitle.isNotEmpty) card.displaySubtitle,
            'Удалена $date',
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Редактировать и восстановить',
              onPressed: enabled ? onEdit : null,
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Очистить флаг isDeleted',
              onPressed: enabled ? onRestore : null,
              icon: const Icon(Icons.restore),
            ),
          ],
        ),
      ),
    );
  }
}
