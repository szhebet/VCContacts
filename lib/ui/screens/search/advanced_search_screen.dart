import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/business_card.dart';
import '../../../data/models/bulk_card_field.dart';
import '../../../data/repositories/card_repository.dart';
import '../../../data/services/advanced_search_service.dart';
import '../../widgets/business_card_tile.dart';
import '../detail/card_detail_screen.dart';

class _FilterRow {
  _FilterRow({this.logic = AdvancedLogicOperator.and})
      : field = AdvancedSearchField.fullName,
        controller = TextEditingController();

  AdvancedSearchField field;
  AdvancedLogicOperator logic;
  final TextEditingController controller;

  void dispose() => controller.dispose();
}

/// Расширенный поиск: несколько условий по полям, объединённых через «И»,
/// с поддержкой `*` как любого количества символов.
class AdvancedSearchScreen extends StatefulWidget {
  const AdvancedSearchScreen({super.key});

  @override
  State<AdvancedSearchScreen> createState() => _AdvancedSearchScreenState();
}

class _AdvancedSearchScreenState extends State<AdvancedSearchScreen> {
  final _service = const AdvancedSearchService();
  final List<_FilterRow> _filters = [_FilterRow()];
  final _scrollController = ScrollController();
  final _searchCardKey = GlobalKey();

  List<BusinessCard> _allCards = const [];
  List<BusinessCard> _results = const [];
  final Set<String> _selectedIds = {};
  bool _selectionMode = false;
  bool _bulkBusy = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCards();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    for (final filter in _filters) {
      filter.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCards() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cards = await sl<CardRepository>().getAll();
      if (!mounted) return;
      _allCards = cards;
      _results = _service.search(cards, _currentFilters);
      final visibleIds = _results.map((card) => card.id).toSet();
      _selectedIds.retainWhere(visibleIds.contains);
      if (_selectedIds.isEmpty) _selectionMode = false;
      setState(() => _loading = false);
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
        _error = 'Не удалось загрузить визитки: $e';
      });
    }
  }

  List<AdvancedSearchFilter> get _currentFilters => [
        for (final row in _filters)
          AdvancedSearchFilter(
            field: row.field,
            pattern: row.controller.text,
            logic: row.logic,
          ),
      ];

  void _search() {
    setState(() {
      _results = _service.search(_allCards, _currentFilters);
      _selectionMode = false;
      _selectedIds.clear();
    });
    FocusScope.of(context).unfocus();
  }

  void _addFilter(AdvancedLogicOperator logic) {
    setState(() => _filters.add(_FilterRow(logic: logic)));
  }

  void _removeFilter(int index) {
    if (_filters.length == 1) return;
    setState(() {
      _filters.removeAt(index).dispose();
    });
  }

  Future<void> _openCard(BusinessCard card) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => CardDetailScreen(card: card)),
    );
    if (!mounted) return;
    await _loadCards();
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  void _onCardTap(BusinessCard card) {
    if (!_selectionMode) {
      _openCard(card);
      return;
    }
    setState(() {
      if (!_selectedIds.remove(card.id)) _selectedIds.add(card.id);
    });
  }

  void _onCardLongPress(BusinessCard card) {
    if (_bulkBusy) return;
    if (_selectionMode) {
      setState(() {
        if (!_selectedIds.remove(card.id)) _selectedIds.add(card.id);
      });
      return;
    }

    // Запоминаем высоту меню поиска до появления кнопок выбора, чтобы
    // после перестройки компенсировать рост меню прокруткой: карточка,
    // по которой сделан длинный тап, должна остаться на том же месте.
    final oldHeight = _searchCardKey.currentContext?.size?.height;
    setState(() {
      _selectionMode = true;
      _selectedIds
        ..clear()
        ..add(card.id);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final newHeight = _searchCardKey.currentContext?.size?.height;
      if (oldHeight == null || newHeight == null) return;
      final delta = newHeight - oldHeight;
      if (delta.abs() < 0.5 || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      final target = (_scrollController.offset + delta)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((target - _scrollController.offset).abs() < 0.5) return;
      _scrollController.jumpTo(target);
    });
  }

  void _selectAll() {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(_results.map((card) => card.id));
    });
  }

  void _clearSelection() {
    setState(() => _selectedIds.clear());
  }

  void _invertSelection() {
    final visibleIds = _results.map((card) => card.id).toSet();
    setState(() {
      final next = visibleIds
          .where((id) => !_selectedIds.contains(id))
          .toSet();
      _selectedIds
        ..clear()
        ..addAll(next);
    });
  }

  Future<void> _openSetFieldDialog() async {
    if (_bulkBusy || _selectedIds.isEmpty) return;
    final input = await showDialog<({BulkCardField field, String value})>(
      context: context,
      builder: (_) => const _SetFieldDialog(),
    );
    if (input == null || !mounted) return;

    final field = input.field;
    final value = input.value.trim();
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Подтвердите массовую операцию'),
        content: Text(
          value.isEmpty
              ? 'Очистить поле «${field.label}» у выбранных визиток '
                  '($count шт.)?'
              : 'Заменить поле «${field.label}» на «$value» у выбранных '
                  'визиток ($count шт.)?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Нет'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Да'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _applyBulkField(field, value);
  }

  Future<void> _applyBulkField(BulkCardField field, String value) async {
    final ids = List<String>.of(_selectedIds);
    setState(() => _bulkBusy = true);
    try {
      final updated = await sl<CardRepository>().replaceFieldForCards(
        cardIds: ids,
        field: field,
        value: value,
      );
      if (!mounted) return;
      _exitSelectionMode();
      await _loadCards();
      if (!mounted) return;
      _show('Обновлено визиток: $updated');
    } on AppException catch (e) {
      if (mounted) _show(e.userMessage ?? e.message);
    } on Object catch (e) {
      if (mounted) _show('Не удалось обновить визитки: $e');
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectionMode
              ? 'Выбрано: ${_selectedIds.length}'
              : 'Расширенный поиск',
        ),
        leading: _selectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Выйти из режима выбора',
                onPressed: _bulkBusy ? null : _exitSelectionMode,
              )
            : null,
      ),
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Card(
                key: _searchCardKey,
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < _filters.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _FilterRowWidget(
                            row: _filters[i],
                            isFirst: i == 0,
                            canRemove: _filters.length > 1,
                            onRemove: () => _removeFilter(i),
                            onChanged: () => setState(() {}),
                            onLogicChanged: (logic) =>
                                setState(() => _filters[i].logic = logic),
                            onSubmitted: (_) => _search(),
                          ),
                        ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () =>
                                _addFilter(AdvancedLogicOperator.and),
                            child: const Text('И'),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                _addFilter(AdvancedLogicOperator.or),
                            child: const Text('ИЛИ'),
                          ),
                          FilledButton.icon(
                            onPressed: _loading ? null : _search,
                            icon: const Icon(Icons.search, size: 18),
                            label: const Text('Поиск'),
                          ),
                        ],
                      ),
                      if (_selectionMode) ...[
                        const Divider(height: 22),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: _bulkBusy || _results.isEmpty
                                  ? null
                                  : _selectAll,
                              child: const Text('Выбрать все'),
                            ),
                            OutlinedButton(
                              onPressed: _bulkBusy || _selectedIds.isEmpty
                                  ? null
                                  : _clearSelection,
                              child: const Text('Очистить'),
                            ),
                            OutlinedButton(
                              onPressed: _bulkBusy || _results.isEmpty
                                  ? null
                                  : _invertSelection,
                              child: const Text('Инвертировать'),
                            ),
                            FilledButton.icon(
                              onPressed: _bulkBusy || _selectedIds.isEmpty
                                  ? null
                                  : _openSetFieldDialog,
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: const Text('Установить поле'),
                            ),
                          ],
                        ),
                        if (_bulkBusy) ...[
                          const SizedBox(height: 10),
                          const LinearProgressIndicator(),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
              child: Text(
                _loading
                    ? 'Загрузка…'
                    : _error ?? 'Найдено визиток: ${_results.length}',
                style: TextStyle(
                  fontSize: 13,
                  color: _error == null ? Colors.black54 : Colors.red,
                ),
              ),
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: OutlinedButton(
                  onPressed: _loadCards,
                  child: const Text('Повторить'),
                ),
              ),
            )
          else if (_results.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Нет визиток, удовлетворяющих условиям',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (_, index) {
                    final card = _results[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: BusinessCardTile(
                        card: card,
                        selectionMode: _selectionMode,
                        selected: _selectedIds.contains(card.id),
                        onTap: () => _onCardTap(card),
                        onLongPress: () => _onCardLongPress(card),
                      ),
                    );
                  },
                  childCount: _results.length,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SetFieldDialog extends StatefulWidget {
  const _SetFieldDialog();

  @override
  State<_SetFieldDialog> createState() => _SetFieldDialogState();
}

class _SetFieldDialogState extends State<_SetFieldDialog> {
  BulkCardField _field = BulkCardField.company;
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      title: const Text('Установить поле'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<BulkCardField>(
            value: _field,
            decoration: const InputDecoration(
              labelText: 'Поле',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final field in BulkCardField.values)
                DropdownMenuItem(
                  value: field,
                  child: Text(field.label),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _field = value);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Новое значение',
              hintText: _field == BulkCardField.tags
                  ? 'Через запятую: клиент, партнёр'
                  : 'Оставьте пустым, чтобы очистить поле',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            (field: _field, value: _controller.text),
          ),
          child: const Text('Заменить'),
        ),
      ],
    );
  }
}

class _FilterRowWidget extends StatelessWidget {
  const _FilterRowWidget({
    required this.row,
    required this.isFirst,
    required this.canRemove,
    required this.onRemove,
    required this.onChanged,
    required this.onLogicChanged,
    required this.onSubmitted,
  });

  final _FilterRow row;
  final bool isFirst;
  final bool canRemove;
  final VoidCallback onRemove;
  final VoidCallback onChanged;
  final ValueChanged<AdvancedLogicOperator> onLogicChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: isFirst
              ? const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    'Где',
                    style: TextStyle(fontSize: 12, color: Colors.black45),
                  ),
                )
              : DropdownButton<AdvancedLogicOperator>(
                  value: row.logic,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final logic in AdvancedLogicOperator.values)
                      DropdownMenuItem(
                        value: logic,
                        child: Text(logic.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) onLogicChanged(value);
                  },
                ),
        ),
        Expanded(
          flex: 2,
          child: DropdownButtonFormField<AdvancedSearchField>(
            value: row.field,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Поле',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: [
              for (final field in AdvancedSearchField.values)
                DropdownMenuItem(
                  value: field,
                  child: Text(field.label, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              row.field = value;
              onChanged();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: TextField(
            controller: row.controller,
            decoration: const InputDecoration(
              labelText: 'Подстрока',
              hintText: '* — любое количество символов',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: onSubmitted,
          ),
        ),
        if (canRemove)
          IconButton(
            tooltip: 'Удалить условие',
            onPressed: onRemove,
            icon: const Icon(Icons.remove_circle_outline),
          )
        else
          const SizedBox(width: 8),
      ],
    );
  }
}
