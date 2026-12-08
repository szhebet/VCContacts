import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/business_card.dart';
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

  List<BusinessCard> _allCards = const [];
  List<BusinessCard> _results = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCards();
  }

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Расширенный поиск')),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Card(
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
                        onTap: () => _openCard(card),
                        onDelete: () {},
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
