import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/models/account_model.dart';
import '../../../core/models/transaction_category.dart';
import '../../../core/models/transaction_model.dart';
import '../../../core/providers/account_providers.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/transaction_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass_card.dart';
import 'widgets/add_transaction_modal.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String get currency => ref.watch(currencySymbolProvider);

  // Filter Presets
  int _selectedFilterIndex = 0; // 0: All, 1: Today, 2: Income, 3: Expense, 4: This Week, 5: This Month, 6: Custom Range
  final List<String> _filters = ['All', 'Today', 'Income', 'Expense', 'This Week', 'This Month', 'Custom Range'];

  // Search State
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();

  // Advanced Filter State
  Set<String> _selectedAccountIds = {}; // empty = all accounts
  Set<String> _selectedCategoryIds = {}; // empty = all categories
  String _typeFilter = 'All'; // 'All', 'Income', 'Expense'
  DateTimeRange? _customDateRange;
  final TextEditingController _minAmountController = TextEditingController();
  final TextEditingController _maxAmountController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    _minAmountController.dispose();
    _maxAmountController.dispose();
    super.dispose();
  }

  int get _activeFilterCount {
    int count = 0;
    if (_selectedAccountIds.isNotEmpty) count++;
    if (_selectedCategoryIds.isNotEmpty) count++;
    if (_typeFilter != 'All') count++;
    if (_selectedFilterIndex != 0) count++;
    if (_customDateRange != null) count++;
    if (_minAmountController.text.trim().isNotEmpty || _maxAmountController.text.trim().isNotEmpty) count++;
    if (_searchController.text.trim().isNotEmpty) count++;
    return count;
  }

  void _resetAllFilters() {
    setState(() {
      _selectedFilterIndex = 0;
      _isSearching = false;
      _searchController.clear();
      _selectedAccountIds.clear();
      _selectedCategoryIds.clear();
      _typeFilter = 'All';
      _customDateRange = null;
      _minAmountController.clear();
      _maxAmountController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final txAsync = ref.watch(transactionsStreamProvider);
    final rate = ref.watch(currencyRateProvider);
    final allTransactions = txAsync.value ?? [];

    final minAmt = double.tryParse(_minAmountController.text.trim());
    final maxAmt = double.tryParse(_maxAmountController.text.trim());
    final now = DateTime.now();

    final allCategories = [
      ...CategoryProvider.getIncomeCategories(),
      ...CategoryProvider.getExpenseCategories(),
    ];

    final transactions = allTransactions.where((t) {
      // 1. Transaction Type filter
      if (_typeFilter == 'Income' && !t.isIncome) return false;
      if (_typeFilter == 'Expense' && t.isIncome) return false;

      // 2. Account filter
      if (_selectedAccountIds.isNotEmpty && !_selectedAccountIds.contains(t.accountId)) {
        return false;
      }

      // 3. Category filter
      if (_selectedCategoryIds.isNotEmpty && !_selectedCategoryIds.contains(t.categoryId)) {
        return false;
      }

      // 4. Amount Range filter
      final amt = t.amount.abs() * rate;
      if (minAmt != null && amt < minAmt) return false;
      if (maxAmt != null && amt > maxAmt) return false;

      // 5. Preset & Date Range Filter
      if (_selectedFilterIndex == 1) {
        if (t.date.year != now.year || t.date.month != now.month || t.date.day != now.day) return false;
      } else if (_selectedFilterIndex == 2) {
        if (!t.isIncome) return false;
      } else if (_selectedFilterIndex == 3) {
        if (t.isIncome) return false;
      } else if (_selectedFilterIndex == 4) {
        final weekAgo = now.subtract(const Duration(days: 7));
        if (t.date.isBefore(weekAgo)) return false;
      } else if (_selectedFilterIndex == 5) {
        if (t.date.year != now.year || t.date.month != now.month) return false;
      } else if (_selectedFilterIndex == 6 || _customDateRange != null) {
        if (_customDateRange != null) {
          final start = DateTime(_customDateRange!.start.year, _customDateRange!.start.month, _customDateRange!.start.day);
          final end = DateTime(_customDateRange!.end.year, _customDateRange!.end.month, _customDateRange!.end.day, 23, 59, 59);
          if (t.date.isBefore(start) || t.date.isAfter(end)) return false;
        }
      }

      // 6. Real-time Search Query Filter
      final query = _searchController.text.trim().toLowerCase();
      if (query.isNotEmpty) {
        final catName = allCategories
            .firstWhere((c) => c.id == t.categoryId, orElse: () => allCategories.first)
            .name
            .toLowerCase();
        final account = ref.watch(accountByIdProvider(t.accountId));
        final accName = (account?.name ?? '').toLowerCase();
        final note = t.note.toLowerCase();
        final amtFormatted = (t.amount.abs() * rate).toStringAsFixed(2);

        if (!note.contains(query) && !catName.contains(query) && !accName.contains(query) && !amtFormatted.contains(query)) {
          return false;
        }
      }

      return true;
    }).toList();

    final accent = AppColors.accent(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 110),
        children: [
          _header(),
          if (_isSearching) _searchBar(),
          const SizedBox(height: 14),
          _filterChips(),
          if (_hasCustomFiltersActive()) _activeFilterPillsBar(),
          _periodSummaryBar(transactions, rate),
          const SizedBox(height: 12),
          if (txAsync.isLoading)
            const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
          else if (transactions.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(
                child: Column(
                  children: [
                    Icon(LucideIcons.filterX, size: 36, color: AppColors.muted(context).withValues(alpha: 0.5)),
                    const SizedBox(height: 12),
                    Text('No matching transactions found', style: TextStyle(color: AppColors.muted(context), fontSize: 13.5)),
                    if (_activeFilterCount > 0)
                      TextButton(
                        onPressed: _resetAllFilters,
                        child: Text('Reset All Filters', style: TextStyle(color: accent, fontWeight: FontWeight.w600, fontSize: 13)),
                      ),
                  ],
                ),
              ),
            )
          else
            ...transactions.map((tx) => _buildTxItem(tx, rate)),
        ],
      ),
    );
  }

  bool _hasCustomFiltersActive() {
    return _selectedAccountIds.isNotEmpty ||
        _selectedCategoryIds.isNotEmpty ||
        _customDateRange != null ||
        _minAmountController.text.trim().isNotEmpty ||
        _maxAmountController.text.trim().isNotEmpty ||
        _typeFilter != 'All';
  }

  Widget _header() {
    final activeCount = _activeFilterCount;
    final accent = AppColors.accent(context);
    final accentFg = AppColors.accentFg(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 52, 20, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Recent', style: TextStyle(fontSize: 13, color: AppColors.muted(context))),
              Text(
                'Transactions',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text(context),
                  height: 1.1,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          Row(
            children: [
              GestureDetector(
                onTap: () {
                  setState(() {
                    _isSearching = !_isSearching;
                    if (!_isSearching) _searchController.clear();
                  });
                },
                child: _iconBtn(LucideIcons.search, isActive: _isSearching),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () => _showAdvancedFilterSheet(context),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _iconBtn(LucideIcons.slidersHorizontal, isActive: activeCount > 0),
                    if (activeCount > 0)
                      Positioned(
                        top: -4,
                        right: -4,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                          child: Center(
                            child: Text(
                              '$activeCount',
                              style: TextStyle(
                                color: accentFg,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _searchBar() {
    final isDark = AppColors.isDark(context);
    final hairline = isDark ? Colors.white.withValues(alpha: 0.10) : const Color(0xFFE2E8F0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: hairline),
        ),
        child: TextField(
          controller: _searchController,
          autofocus: true,
          style: TextStyle(color: AppColors.text(context), fontSize: 13),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search note, category, account, or amount...',
            hintStyle: TextStyle(color: AppColors.muted(context), fontSize: 13),
            prefixIcon: Icon(LucideIcons.search, size: 17, color: AppColors.muted(context)),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: Icon(LucideIcons.x, size: 16, color: AppColors.muted(context)),
                    onPressed: () => setState(() => _searchController.clear()),
                  )
                : null,
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
      ),
    );
  }

  Widget _iconBtn(IconData icon, {bool isActive = false}) {
    final isDark = AppColors.isDark(context);
    final accent = AppColors.accent(context);
    final accentTint = AppColors.accentTint(context);

    return AppCard(
      padding: EdgeInsets.zero,
      isDark: isDark,
      centerGlow: isActive,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isActive ? accentTint : null,
          border: isActive ? Border.all(color: accent.withValues(alpha: 0.45)) : null,
        ),
        child: Icon(
          icon,
          color: isActive ? accent : AppColors.text(context).withValues(alpha: 0.8),
          size: 19,
        ),
      ),
    );
  }

  Widget _filterChips() {
    final isDark = AppColors.isDark(context);
    final accent = AppColors.accent(context);
    final accentFg = AppColors.accentFg(context);
    final hairline = isDark ? AppColors.border : const Color(0xFFE2E8F0);

    return SizedBox(
      height: 36,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: _filters.length,
        itemBuilder: (context, index) {
          final active = _selectedFilterIndex == index;
          return GestureDetector(
            onTap: () async {
              if (index == 6) {
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2030),
                  initialDateRange: _customDateRange ??
                      DateTimeRange(
                        start: DateTime.now().subtract(const Duration(days: 30)),
                        end: DateTime.now(),
                      ),
                  builder: (context, child) => Theme(
                    data: isDark ? ThemeData.dark() : ThemeData.light(),
                    child: child!,
                  ),
                );
                if (picked != null) {
                  setState(() {
                    _customDateRange = picked;
                    _selectedFilterIndex = 6;
                  });
                }
              } else {
                setState(() {
                  _selectedFilterIndex = index;
                  if (index != 6) _customDateRange = null;
                });
              }
            },
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: active
                    ? accent
                    : (isDark ? AppColors.cardElevated.withValues(alpha: 0.7) : Colors.white),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: active ? accent : hairline, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (index == 6) ...[
                    Icon(
                      LucideIcons.calendar,
                      size: 13,
                      color: active ? accentFg : AppColors.muted(context),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    index == 6 && _customDateRange != null
                        ? '${DateFormat('MMM dd').format(_customDateRange!.start)} - ${DateFormat('MMM dd').format(_customDateRange!.end)}'
                        : _filters[index],
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? accentFg : (isDark ? AppColors.textPrimary.withValues(alpha: 0.85) : const Color(0xFF475569)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _activeFilterPillsBar() {
    final negative = AppColors.negative(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (_selectedAccountIds.isNotEmpty)
              _buildActivePill(
                label: 'Accounts (${_selectedAccountIds.length})',
                onRemove: () => setState(() => _selectedAccountIds.clear()),
              ),
            if (_selectedCategoryIds.isNotEmpty)
              _buildActivePill(
                label: 'Categories (${_selectedCategoryIds.length})',
                onRemove: () => setState(() => _selectedCategoryIds.clear()),
              ),
            if (_typeFilter != 'All')
              _buildActivePill(
                label: 'Type: $_typeFilter',
                onRemove: () => setState(() => _typeFilter = 'All'),
              ),
            if (_customDateRange != null)
              _buildActivePill(
                label: '${DateFormat('MMM dd').format(_customDateRange!.start)} – ${DateFormat('MMM dd').format(_customDateRange!.end)}',
                onRemove: () => setState(() {
                  _customDateRange = null;
                  if (_selectedFilterIndex == 6) _selectedFilterIndex = 0;
                }),
              ),
            if (_minAmountController.text.trim().isNotEmpty)
              _buildActivePill(
                label: 'Min $currency${_minAmountController.text}',
                onRemove: () => setState(() => _minAmountController.clear()),
              ),
            if (_maxAmountController.text.trim().isNotEmpty)
              _buildActivePill(
                label: 'Max $currency${_maxAmountController.text}',
                onRemove: () => setState(() => _maxAmountController.clear()),
              ),
            GestureDetector(
              onTap: _resetAllFilters,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  'Reset all',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: negative),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivePill({required String label, required VoidCallback onRemove}) {
    final accent = AppColors.accent(context);
    final accentTint = AppColors.accentTint(context);

    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: accentTint,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: accent),
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: onRemove,
            child: Icon(LucideIcons.x, size: 12, color: accent),
          ),
        ],
      ),
    );
  }

  Widget _periodSummaryBar(List<TransactionModel> txs, double rate) {
    final hasAnyFilter = _selectedFilterIndex != 0 || _hasCustomFiltersActive() || _searchController.text.trim().isNotEmpty;
    if (!hasAnyFilter) return const SizedBox.shrink();

    final formatter = NumberFormat('#,##0.00');
    final accounts = ref.watch(accountsStreamProvider).value ?? [];
    final enabledAccountIds = accounts
        .where((a) => a.isEnabled && !a.excludeFromTotal)
        .map((a) => a.id)
        .toSet();

    final filteredTxs = _selectedAccountIds.isNotEmpty
        ? txs
        : txs.where((t) => enabledAccountIds.contains(t.accountId)).toList();

    final income = filteredTxs.where((t) => t.isIncome).fold<double>(0.0, (sum, t) => sum + t.amount) * rate;
    final expense = filteredTxs.where((t) => !t.isIncome).fold<double>(0.0, (sum, t) => sum + t.amount) * rate;
    final net = income - expense;

    final isDark = AppColors.isDark(context);
    final positive = AppColors.positive(context);
    final negative = AppColors.negative(context);
    final hairline = isDark ? Colors.white.withValues(alpha: 0.10) : const Color(0xFFE2E8F0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: hairline),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _summaryMetric('IN', '$currency${formatter.format(income)}', positive),
            _summaryMetric('OUT', '$currency${formatter.format(expense)}', negative),
            _summaryMetric(
              'NET (${filteredTxs.length})',
              '${net >= 0 ? '+' : '-'}$currency${formatter.format(net.abs())}',
              net >= 0 ? positive : negative,
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryMetric(String label, String value, Color valueColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
            color: AppColors.muted(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: valueColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  void _showAdvancedFilterSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _AdvancedFilterModal(
          initialAccountIds: Set.from(_selectedAccountIds),
          initialCategoryIds: Set.from(_selectedCategoryIds),
          initialTypeFilter: _typeFilter,
          initialMinAmount: _minAmountController.text,
          initialMaxAmount: _maxAmountController.text,
          initialDateRange: _customDateRange,
          currency: currency,
          onApply: (accIds, catIds, type, minStr, maxStr, dateRange) {
            setState(() {
              _selectedAccountIds = accIds;
              _selectedCategoryIds = catIds;
              _typeFilter = type;
              _minAmountController.text = minStr;
              _maxAmountController.text = maxStr;
              _customDateRange = dateRange;
              if (dateRange != null) {
                _selectedFilterIndex = 6;
              } else if (_selectedFilterIndex == 6) {
                _selectedFilterIndex = 0;
              }
            });
          },
          onReset: _resetAllFilters,
        );
      },
    );
  }

  Widget _buildTxItem(TransactionModel tx, double rate) {
    final isExpense = !tx.isIncome;
    final isDark = AppColors.isDark(context);
    final accentGreen = AppColors.accent(context);
    final expenseColor = isDark ? const Color(0xFFFF5252) : const Color(0xFFDC2626);
    final color = isExpense ? expenseColor : accentGreen;
    final iconBg = isExpense
        ? (isDark ? expenseColor.withValues(alpha: 0.12) : const Color(0xFFFEE2E2))
        : (isDark ? accentGreen.withValues(alpha: 0.12) : AppColors.primaryLightTint);
    final icon = isExpense ? LucideIcons.arrowUpRight : LucideIcons.arrowDownLeft;

    final allCategories = [
      ...CategoryProvider.getIncomeCategories(),
      ...CategoryProvider.getExpenseCategories(),
    ];
    final categoryName = allCategories
        .firstWhere((c) => c.id == tx.categoryId, orElse: () => allCategories.first)
        .name;

    final account = ref.watch(accountByIdProvider(tx.accountId));
    final defaultDesc = account?.name ?? categoryName;
    final metaLine =
        '${account != null ? '${account.name} \u2022 ' : ''}${categoryName.isNotEmpty ? '$categoryName \u2022 ' : ''}${DateFormat('MMM dd, yyyy').format(tx.date)} \u2022 ${DateFormat('hh:mm a').format(tx.date)}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12, left: 20, right: 20),
      child: GestureDetector(
        onTap: () => AddTransactionModal.show(context, isExpense: isExpense, transaction: tx),
        child: AppCard(
          isDark: false,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withValues(alpha: 0.2)),
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx.note.isNotEmpty ? tx.note : defaultDesc,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.text(context)),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaLine,
                      style: TextStyle(fontSize: 11.5, color: AppColors.muted(context)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${isExpense ? '-' : '+'}$currency${(tx.amount.abs() * rate).toStringAsFixed(2)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdvancedFilterModal extends ConsumerStatefulWidget {
  final Set<String> initialAccountIds;
  final Set<String> initialCategoryIds;
  final String initialTypeFilter;
  final String initialMinAmount;
  final String initialMaxAmount;
  final DateTimeRange? initialDateRange;
  final String currency;
  final void Function(
    Set<String> accountIds,
    Set<String> categoryIds,
    String typeFilter,
    String minAmt,
    String maxAmt,
    DateTimeRange? dateRange,
  ) onApply;
  final VoidCallback onReset;

  const _AdvancedFilterModal({
    required this.initialAccountIds,
    required this.initialCategoryIds,
    required this.initialTypeFilter,
    required this.initialMinAmount,
    required this.initialMaxAmount,
    required this.initialDateRange,
    required this.currency,
    required this.onApply,
    required this.onReset,
  });

  @override
  ConsumerState<_AdvancedFilterModal> createState() => _AdvancedFilterModalState();
}

class _AdvancedFilterModalState extends ConsumerState<_AdvancedFilterModal> {
  late Set<String> _accountIds;
  late Set<String> _categoryIds;
  late String _typeFilter;
  late TextEditingController _minController;
  late TextEditingController _maxController;
  DateTimeRange? _dateRange;

  @override
  void initState() {
    super.initState();
    _accountIds = Set.from(widget.initialAccountIds);
    _categoryIds = Set.from(widget.initialCategoryIds);
    _typeFilter = widget.initialTypeFilter;
    _minController = TextEditingController(text: widget.initialMinAmount);
    _maxController = TextEditingController(text: widget.initialMaxAmount);
    _dateRange = widget.initialDateRange;
  }

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  IconData _accountIcon(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return LucideIcons.landmark;
      case AccountType.creditCard:
        return LucideIcons.creditCard;
      case AccountType.cash:
        return LucideIcons.wallet;
    }
  }

  int _previewMatchCount(List<TransactionModel> allTransactions, double rate) {
    final minAmt = double.tryParse(_minController.text.trim());
    final maxAmt = double.tryParse(_maxController.text.trim());

    return allTransactions.where((t) {
      if (_typeFilter == 'Income' && !t.isIncome) return false;
      if (_typeFilter == 'Expense' && t.isIncome) return false;
      if (_accountIds.isNotEmpty && !_accountIds.contains(t.accountId)) return false;
      if (_categoryIds.isNotEmpty && !_categoryIds.contains(t.categoryId)) return false;

      final amt = t.amount.abs() * rate;
      if (minAmt != null && amt < minAmt) return false;
      if (maxAmt != null && amt > maxAmt) return false;

      if (_dateRange != null) {
        final start = DateTime(_dateRange!.start.year, _dateRange!.start.month, _dateRange!.start.day);
        final end = DateTime(_dateRange!.end.year, _dateRange!.end.month, _dateRange!.end.day, 23, 59, 59);
        if (t.date.isBefore(start) || t.date.isAfter(end)) return false;
      }
      return true;
    }).length;
  }

  bool get _hasAnyDraftFilter =>
      _accountIds.isNotEmpty ||
      _categoryIds.isNotEmpty ||
      _typeFilter != 'All' ||
      _minController.text.trim().isNotEmpty ||
      _maxController.text.trim().isNotEmpty ||
      _dateRange != null;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final accent = AppColors.accent(context);
    final accentFg = AppColors.accentFg(context);
    final accentTint = AppColors.accentTint(context);
    final negative = AppColors.negative(context);
    final primaryInk = AppColors.text(context);
    final mutedInk = AppColors.muted(context);

    final sheetBg = isDark ? const Color(0xFF061210) : Colors.white;
    final tileBg = isDark ? const Color(0xFF0A1512) : const Color(0xFFF8FAFC);
    final wellBg = isDark ? const Color(0xFF0A1512) : const Color(0xFFF1F5F9);
    final hairline = isDark ? Colors.white.withValues(alpha: 0.10) : const Color(0xFFE2E8F0);

    final accounts = ref.watch(accountsStreamProvider).value ?? [];
    final allTransactions = ref.watch(transactionsStreamProvider).value ?? [];
    final rate = ref.watch(currencyRateProvider);

    final incomeCategories = CategoryProvider.getIncomeCategories();
    final expenseCategories = CategoryProvider.getExpenseCategories();

    final List<TransactionCategory> categoriesToDisplay;
    if (_typeFilter == 'Income') {
      categoriesToDisplay = incomeCategories;
    } else if (_typeFilter == 'Expense') {
      categoriesToDisplay = expenseCategories;
    } else {
      categoriesToDisplay = [...incomeCategories, ...expenseCategories];
    }

    final matchCount = _previewMatchCount(allTransactions, rate);

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: hairline), left: BorderSide(color: hairline), right: BorderSide(color: hairline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Enterprise Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.slidersHorizontal, size: 17, color: accent),
                    const SizedBox(width: 9),
                    Text(
                      'Filter Transactions',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: primaryInk,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    if (_hasAnyDraftFilter)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          setState(() {
                            _accountIds.clear();
                            _categoryIds.clear();
                            _typeFilter = 'All';
                            _minController.clear();
                            _maxController.clear();
                            _dateRange = null;
                          });
                          widget.onReset();
                          Navigator.pop(context);
                        },
                        child: Text(
                          'Reset',
                          style: TextStyle(color: negative, fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    IconButton(
                      icon: Icon(LucideIcons.x, size: 19, color: mutedInk),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: hairline),

          // Scrollable Filter Body
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              children: [
                // 1. TRANSACTION TYPE — Segmented Control
                _sectionLabel('TRANSACTION TYPE', mutedInk),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: wellBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    children: ['All', 'Income', 'Expense'].map((type) {
                      final selected = _typeFilter == type;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _typeFilter = type;
                              // Prune category IDs that do not match the new type
                              if (type == 'Income') {
                                final validIds = incomeCategories.map((c) => c.id).toSet();
                                _categoryIds.removeWhere((id) => !validIds.contains(id));
                              } else if (type == 'Expense') {
                                final validIds = expenseCategories.map((c) => c.id).toSet();
                                _categoryIds.removeWhere((id) => !validIds.contains(id));
                              }
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: selected ? accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: Text(
                                type,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                                  color: selected ? accentFg : mutedInk,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 22),

                // 2. ACCOUNTS — Monochrome Hairline Pills
                _sectionHeaderWithAction(
                  label: 'ACCOUNTS',
                  badge: _accountIds.isEmpty ? 'ALL' : '${_accountIds.length} SELECTED',
                  hasSelection: _accountIds.isNotEmpty,
                  accent: accent,
                  mutedInk: mutedInk,
                  negative: negative,
                  onSelectAll: () => setState(() => _accountIds = accounts.map((a) => a.id).toSet()),
                  onClear: () => setState(() => _accountIds.clear()),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: accounts.map((acc) {
                    final selected = _accountIds.contains(acc.id);
                    return _enterpriseChip(
                      selected: selected,
                      icon: _accountIcon(acc.type),
                      label: acc.name,
                      subTag: acc.excludeFromTotal ? 'HOLD' : null,
                      accent: accent,
                      accentTint: accentTint,
                      tileBg: tileBg,
                      hairline: hairline,
                      primaryInk: primaryInk,
                      mutedInk: mutedInk,
                      onTap: () {
                        setState(() {
                          if (selected) {
                            _accountIds.remove(acc.id);
                          } else {
                            _accountIds.add(acc.id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 22),

                // 3. CATEGORIES — Monochrome Hairline Pills
                _sectionHeaderWithAction(
                  label: 'CATEGORIES',
                  badge: _categoryIds.isEmpty ? 'ALL' : '${_categoryIds.length} SELECTED',
                  hasSelection: _categoryIds.isNotEmpty,
                  accent: accent,
                  mutedInk: mutedInk,
                  negative: negative,
                  onSelectAll: () => setState(() => _categoryIds = categoriesToDisplay.map((c) => c.id).toSet()),
                  onClear: () => setState(() => _categoryIds.clear()),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: categoriesToDisplay.map((cat) {
                    final selected = _categoryIds.contains(cat.id);
                    return _enterpriseChip(
                      selected: selected,
                      icon: cat.icon,
                      label: cat.name,
                      accent: accent,
                      accentTint: accentTint,
                      tileBg: tileBg,
                      hairline: hairline,
                      primaryInk: primaryInk,
                      mutedInk: mutedInk,
                      onTap: () {
                        setState(() {
                          if (selected) {
                            _categoryIds.remove(cat.id);
                          } else {
                            _categoryIds.add(cat.id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 22),

                // 4. AMOUNT RANGE
                _sectionLabel('AMOUNT RANGE (${widget.currency})', mutedInk),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _amountField(
                        controller: _minController,
                        hint: 'Min',
                        currency: widget.currency,
                        primaryInk: primaryInk,
                        mutedInk: mutedInk,
                        tileBg: tileBg,
                        hairline: hairline,
                        accent: accent,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text('–', style: TextStyle(color: mutedInk, fontSize: 16)),
                    ),
                    Expanded(
                      child: _amountField(
                        controller: _maxController,
                        hint: 'Max',
                        currency: widget.currency,
                        primaryInk: primaryInk,
                        mutedInk: mutedInk,
                        tileBg: tileBg,
                        hairline: hairline,
                        accent: accent,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),

                // 5. CUSTOM DATE RANGE
                _sectionLabel('DATE RANGE', mutedInk),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                      initialDateRange: _dateRange ??
                          DateTimeRange(
                            start: DateTime.now().subtract(const Duration(days: 30)),
                            end: DateTime.now(),
                          ),
                      builder: (context, child) => Theme(
                        data: isDark ? ThemeData.dark() : ThemeData.light(),
                        child: child!,
                      ),
                    );
                    if (picked != null) {
                      setState(() => _dateRange = picked);
                    }
                  },
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: _dateRange != null ? accentTint : tileBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _dateRange != null ? accent : hairline),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.calendar,
                              size: 15,
                              color: _dateRange != null ? accent : mutedInk,
                            ),
                            const SizedBox(width: 9),
                            Text(
                              _dateRange == null
                                  ? 'Select start and end dates'
                                  : '${DateFormat('MMM dd, yyyy').format(_dateRange!.start)} – ${DateFormat('MMM dd, yyyy').format(_dateRange!.end)}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _dateRange != null ? FontWeight.w600 : FontWeight.w500,
                                color: _dateRange != null ? accent : mutedInk,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        if (_dateRange != null)
                          GestureDetector(
                            onTap: () => setState(() => _dateRange = null),
                            child: Icon(LucideIcons.x, size: 15, color: accent),
                          )
                        else
                          Icon(LucideIcons.chevronRight, size: 15, color: mutedInk),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Sticky CTA Footer
          Container(
            padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(context).padding.bottom + 14),
            decoration: BoxDecoration(
              color: sheetBg,
              border: Border(top: BorderSide(color: hairline)),
            ),
            child: SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: accentFg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
                onPressed: () {
                  widget.onApply(
                    _accountIds,
                    _categoryIds,
                    _typeFilter,
                    _minController.text.trim(),
                    _maxController.text.trim(),
                    _dateRange,
                  );
                  Navigator.pop(context);
                },
                child: Text(
                  'Apply Filters ($matchCount ${matchCount == 1 ? 'result' : 'results'})',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: accentFg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, Color mutedInk) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: mutedInk,
      ),
    );
  }

  Widget _sectionHeaderWithAction({
    required String label,
    required String badge,
    required bool hasSelection,
    required Color accent,
    required Color mutedInk,
    required Color negative,
    required VoidCallback onSelectAll,
    required VoidCallback onClear,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            _sectionLabel(label, mutedInk),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: hasSelection ? accent.withValues(alpha: 0.10) : mutedInk.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                  color: hasSelection ? accent : mutedInk,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            GestureDetector(
              onTap: onSelectAll,
              child: Text('Select All', style: TextStyle(fontSize: 12, color: accent, fontWeight: FontWeight.w600)),
            ),
            if (hasSelection) ...[
              const SizedBox(width: 12),
              GestureDetector(
                onTap: onClear,
                child: Text('Clear', style: TextStyle(fontSize: 12, color: negative, fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _enterpriseChip({
    required bool selected,
    required IconData icon,
    required String label,
    String? subTag,
    required Color accent,
    required Color accentTint,
    required Color tileBg,
    required Color hairline,
    required Color primaryInk,
    required Color mutedInk,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accentTint : tileBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? accent : hairline, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: selected ? accent : mutedInk,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? accent : primaryInk,
                ),
              ),
            ),
            if (subTag != null) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: mutedInk.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  subTag,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: mutedInk),
                ),
              ),
            ],
            if (selected) ...[
              const SizedBox(width: 5),
              Icon(LucideIcons.check, size: 13, color: accent),
            ],
          ],
        ),
      ),
    );
  }

  Widget _amountField({
    required TextEditingController controller,
    required String hint,
    required String currency,
    required Color primaryInk,
    required Color mutedInk,
    required Color tileBg,
    required Color hairline,
    required Color accent,
  }) {
    return SizedBox(
      height: 42,
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}),
        style: TextStyle(
          color: primaryInk,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: mutedInk, fontSize: 12.5),
          prefixText: '$currency ',
          prefixStyle: TextStyle(color: mutedInk, fontSize: 12.5, fontWeight: FontWeight.w500),
          filled: true,
          fillColor: tileBg,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: hairline),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: accent, width: 1.2),
          ),
        ),
      ),
    );
  }
}
