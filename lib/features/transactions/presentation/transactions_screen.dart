import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/providers/settings_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/transaction_providers.dart';
import '../../../core/models/transaction_model.dart';
import '../../../core/providers/account_providers.dart';
import '../../../core/models/transaction_category.dart';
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
    var allTransactions = txAsync.value ?? [];
    
    final minAmt = double.tryParse(_minAmountController.text.trim());
    final maxAmt = double.tryParse(_maxAmountController.text.trim());
    final now = DateTime.now();

    // Combine default and custom categories for text matching
    final allCategories = [...CategoryProvider.getIncomeCategories(), ...CategoryProvider.getExpenseCategories()];

    // Apply comprehensive filtering logic
    var transactions = allTransactions.where((t) {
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
      if (_selectedFilterIndex == 1) { // Today
        if (t.date.year != now.year || t.date.month != now.month || t.date.day != now.day) return false;
      } else if (_selectedFilterIndex == 2) { // Income
        if (!t.isIncome) return false;
      } else if (_selectedFilterIndex == 3) { // Expense
        if (t.isIncome) return false;
      } else if (_selectedFilterIndex == 4) { // This Week
        final weekAgo = now.subtract(const Duration(days: 7));
        if (t.date.isBefore(weekAgo)) return false;
      } else if (_selectedFilterIndex == 5) { // This Month
        if (t.date.year != now.year || t.date.month != now.month) return false;
      } else if (_selectedFilterIndex == 6 || _customDateRange != null) { // Custom Range
        if (_customDateRange != null) {
          final start = DateTime(_customDateRange!.start.year, _customDateRange!.start.month, _customDateRange!.start.day);
          final end = DateTime(_customDateRange!.end.year, _customDateRange!.end.month, _customDateRange!.end.day, 23, 59, 59);
          if (t.date.isBefore(start) || t.date.isAfter(end)) return false;
        }
      }

      // 6. Real-time Search Query Filter
      final query = _searchController.text.trim().toLowerCase();
      if (query.isNotEmpty) {
        final catName = allCategories.firstWhere((c) => c.id == t.categoryId, orElse: () => allCategories.first).name.toLowerCase();
        final account = ref.watch(accountByIdProvider(t.accountId));
        final accName = (account?.name ?? '').toLowerCase();
        final note = t.note.toLowerCase();
        final amtFormatted = (t.amount.abs() * rate).toStringAsFixed(2);

        final matchesNote = note.contains(query);
        final matchesCat = catName.contains(query);
        final matchesAcc = accName.contains(query);
        final matchesAmt = amtFormatted.contains(query);

        if (!matchesNote && !matchesCat && !matchesAcc && !matchesAmt) {
          return false;
        }
      }

      return true;
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 110), // space for floating nav
        children: [
          _header(),
          if (_isSearching) _searchBar(),
          const SizedBox(height: 12),
          _filterChips(),
          if (_hasCustomFiltersActive()) _activeFilterPillsBar(),
          _periodSummaryBar(transactions, rate),
          const SizedBox(height: 14),
          if (txAsync.isLoading)
            const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
          else if (transactions.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(
                child: Column(
                  children: [
                    Icon(LucideIcons.filterX, size: 40, color: AppColors.muted(context).withOpacity(0.5)),
                    const SizedBox(height: 12),
                    Text('No matching transactions found', style: TextStyle(color: AppColors.muted(context), fontSize: 14)),
                    if (_activeFilterCount > 0)
                      TextButton(
                        onPressed: _resetAllFilters,
                        child: const Text('Reset All Filters', style: TextStyle(color: Color(0xFF00D9A8), fontWeight: FontWeight.bold)),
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
                    _iconBtn(LucideIcons.listFilter, isActive: activeCount > 0),
                    if (activeCount > 0)
                      Positioned(
                        top: -4,
                        right: -4,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Color(0xFF00D9A8),
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                          child: Center(
                            child: Text(
                              '$activeCount',
                              style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          )
        ],
      ),
    );
  }

  Widget _searchBar() {
    final isDark = AppColors.isDark(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withOpacity(0.06) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
        ),
        child: TextField(
          controller: _searchController,
          autofocus: true,
          style: TextStyle(color: AppColors.text(context), fontSize: 13.5),
          onChanged: (val) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search note, category, account, or amount...',
            hintStyle: TextStyle(color: AppColors.muted(context), fontSize: 13),
            prefixIcon: Icon(LucideIcons.search, size: 18, color: AppColors.muted(context)),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(LucideIcons.x, size: 16),
                    onPressed: () {
                      setState(() {
                        _searchController.clear();
                      });
                    },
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
    final activeColor = const Color(0xFF00D9A8);

    return AppCard(
      padding: EdgeInsets.zero,
      isDark: isDark,
      centerGlow: isActive,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isActive ? activeColor.withOpacity(0.15) : null,
          border: isActive ? Border.all(color: activeColor.withOpacity(0.5)) : null,
        ),
        child: Icon(
          icon,
          color: isActive ? activeColor : AppColors.text(context).withOpacity(0.8),
          size: 20,
        ),
      ),
    );
  }

  Widget _filterChips() {
    final isDark = AppColors.isDark(context);
    final accentGreen = AppColors.accent(context);

    return SizedBox(
      height: 38,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: _filters.length,
        itemBuilder: (context, index) {
          final active = _selectedFilterIndex == index;
          return GestureDetector(
            onTap: () async {
              if (index == 6) { // Custom Range tapped
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2030),
                  initialDateRange: _customDateRange ?? DateTimeRange(
                    start: DateTime.now().subtract(const Duration(days: 30)),
                    end: DateTime.now(),
                  ),
                  builder: (context, child) {
                    return Theme(
                      data: isDark ? ThemeData.dark() : ThemeData.light(),
                      child: child!,
                    );
                  },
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
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: active
                    ? accentGreen
                    : (isDark ? AppColors.cardElevated.withOpacity(0.7) : const Color(0xFFF1F5F9)),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: active ? accentGreen : (isDark ? AppColors.border : AppColors.borderLight),
                  width: 1,
                ),
                boxShadow: active
                    ? [BoxShadow(color: AppColors.accentGlow(context), blurRadius: 14, offset: const Offset(0, 3))]
                    : [],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (index == 6) ...[
                    Icon(LucideIcons.calendar, size: 13, color: active ? Colors.white : AppColors.muted(context)),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    index == 6 && _customDateRange != null
                        ? '${DateFormat('MMM dd').format(_customDateRange!.start)} - ${DateFormat('MMM dd').format(_customDateRange!.end)}'
                        : _filters[index],
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active
                          ? Colors.white
                          : (isDark ? AppColors.textPrimary.withOpacity(0.8) : const Color(0xFF475569)),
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
    final isDark = AppColors.isDark(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // Selected Accounts pill
            if (_selectedAccountIds.isNotEmpty)
              _buildActivePill(
                label: 'Accounts (${_selectedAccountIds.length})',
                onRemove: () => setState(() => _selectedAccountIds.clear()),
              ),

            // Selected Categories pill
            if (_selectedCategoryIds.isNotEmpty)
              _buildActivePill(
                label: 'Categories (${_selectedCategoryIds.length})',
                onRemove: () => setState(() => _selectedCategoryIds.clear()),
              ),

            // Type filter pill
            if (_typeFilter != 'All')
              _buildActivePill(
                label: 'Type: $_typeFilter',
                onRemove: () => setState(() => _typeFilter = 'All'),
              ),

            // Custom Range pill
            if (_customDateRange != null)
              _buildActivePill(
                label: 'Date: ${DateFormat('MMM dd').format(_customDateRange!.start)} - ${DateFormat('MMM dd').format(_customDateRange!.end)}',
                onRemove: () => setState(() {
                  _customDateRange = null;
                  if (_selectedFilterIndex == 6) _selectedFilterIndex = 0;
                }),
              ),

            // Min Amount pill
            if (_minAmountController.text.trim().isNotEmpty)
              _buildActivePill(
                label: 'Min: $currency${_minAmountController.text}',
                onRemove: () => setState(() => _minAmountController.clear()),
              ),

            // Max Amount pill
            if (_maxAmountController.text.trim().isNotEmpty)
              _buildActivePill(
                label: 'Max: $currency${_maxAmountController.text}',
                onRemove: () => setState(() => _maxAmountController.clear()),
              ),

            // Clear All Button
            GestureDetector(
              onTap: _resetAllFilters,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  'Reset All',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFFF5252) : const Color(0xFFDC2626),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivePill({required String label, required VoidCallback onRemove}) {
    final isDark = AppColors.isDark(context);
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF00D9A8).withOpacity(0.15) : const Color(0xFFE6F9F4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF00D9A8).withOpacity(0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF00D9A8),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: const Icon(LucideIcons.x, size: 12, color: Color(0xFF00D9A8)),
          ),
        ],
      ),
    );
  }

  Widget _periodSummaryBar(List<TransactionModel> txs, double rate) {
    final formatter = NumberFormat('#,##0.00');
    final accounts = ref.watch(accountsStreamProvider).value ?? [];
    final enabledAccountIds = accounts
        .where((a) => a.isEnabled && !a.excludeFromTotal)
        .map((a) => a.id)
        .toSet();

    // If account filter is specified, respect account selection; else use enabled accounts
    final filteredTxs = _selectedAccountIds.isNotEmpty
        ? txs
        : txs.where((t) => enabledAccountIds.contains(t.accountId)).toList();

    final income = filteredTxs.where((t) => t.isIncome).fold<double>(0.0, (sum, t) => sum + t.amount) * rate;
    final expense = filteredTxs.where((t) => !t.isIncome).fold<double>(0.0, (sum, t) => sum + t.amount) * rate;
    final net = income - expense;

    final isDark = AppColors.isDark(context);
    final emeraldPrimary = isDark ? const Color(0xFF00D9A8) : const Color(0xFF005A36);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withOpacity(0.04) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.arrowDownLeft, size: 14, color: emeraldPrimary),
                    const SizedBox(width: 4),
                    Text(
                      'Inc: $currency${formatter.format(income)}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: emeraldPrimary),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(LucideIcons.arrowUpRight, size: 14, color: Color(0xFFEF4444)),
                    const SizedBox(width: 4),
                    Text(
                      'Exp: $currency${formatter.format(expense)}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      net >= 0 ? LucideIcons.trendingUp : LucideIcons.trendingDown,
                      size: 14,
                      color: net >= 0 ? emeraldPrimary : const Color(0xFFEF4444),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Net: $currency${formatter.format(net.abs())}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: net >= 0 ? emeraldPrimary : const Color(0xFFEF4444),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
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
              }
            });
          },
          onReset: () {
            _resetAllFilters();
          },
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
        ? (isDark ? expenseColor.withOpacity(0.12) : const Color(0xFFFEE2E2))
        : (isDark ? accentGreen.withOpacity(0.12) : AppColors.primaryLightTint);
    
    final allCategories = [...CategoryProvider.getIncomeCategories(), ...CategoryProvider.getExpenseCategories()];
    final category = allCategories.firstWhere((c) => c.id == tx.categoryId, orElse: () => allCategories.first);
    final categoryName = category.name;

    final account = ref.watch(accountByIdProvider(tx.accountId));
    final defaultDesc = account?.name ?? categoryName;
    final dateFormatted = '${categoryName.isNotEmpty ? '$categoryName \u2022 ' : ''}${DateFormat('MMM dd, yyyy').format(tx.date)} \u2022 ${DateFormat('hh:mm a').format(tx.date)}';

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
                  border: Border.all(color: color.withOpacity(0.2)),
                ),
                child: Icon(category.icon, size: 20, color: category.color),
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
                      '${account != null ? '${account.name} \u2022 ' : ''}$dateFormatted',
                      style: TextStyle(fontSize: 11.5, color: AppColors.muted(context)),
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
  final Function(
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

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final accounts = ref.watch(accountsStreamProvider).value ?? [];
    final incomeCategories = CategoryProvider.getIncomeCategories();
    final expenseCategories = CategoryProvider.getExpenseCategories();

    List<TransactionCategory> categoriesToDisplay;
    if (_typeFilter == 'Income') {
      categoriesToDisplay = incomeCategories;
    } else if (_typeFilter == 'Expense') {
      categoriesToDisplay = expenseCategories;
    } else {
      categoriesToDisplay = [...incomeCategories, ...expenseCategories];
    }

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF121824) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag Handle
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: isDark ? Colors.white24 : Colors.black12,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.listFilter, size: 20, color: Color(0xFF00D9A8)),
                    const SizedBox(width: 8),
                    Text(
                      'Filter Transactions',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.text(context),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    TextButton(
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
                      child: const Text('Reset', style: TextStyle(color: Color(0xFFFF5252), fontSize: 13, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                )
              ],
            ),
          ),
          const Divider(height: 1),

          // Scrollable Filter Body
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // 1. Transaction Type Section
                _sectionHeader('Transaction Type', icon: LucideIcons.arrowUpRight),
                const SizedBox(height: 8),
                Row(
                  children: ['All', 'Income', 'Expense'].map((type) {
                    final selected = _typeFilter == type;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _typeFilter = type),
                        child: Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF00D9A8)
                                : (isDark ? Colors.white.withOpacity(0.05) : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected ? const Color(0xFF00D9A8) : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                            ),
                          ),
                          child: Center(
                            child: Text(
                              type,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: selected ? Colors.black : AppColors.text(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 24),

                // 2. Accounts Section
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _sectionHeader('Accounts (${_accountIds.isEmpty ? 'All' : _accountIds.length})', icon: LucideIcons.wallet),
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _accountIds = accounts.map((a) => a.id).toSet();
                            });
                          },
                          child: const Text('Select All', style: TextStyle(fontSize: 11.5, color: Color(0xFF00D9A8), fontWeight: FontWeight.bold)),
                        ),
                        if (_accountIds.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          GestureDetector(
                            onTap: () => setState(() => _accountIds.clear()),
                            child: const Text('Clear', style: TextStyle(fontSize: 11.5, color: Color(0xFFFF5252), fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: accounts.map((acc) {
                    final selected = _accountIds.contains(acc.id);
                    final color = Color(acc.colorValue);
                    return FilterChip(
                      selected: selected,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Text(acc.name, style: TextStyle(fontSize: 12, color: selected ? Colors.black : AppColors.text(context))),
                        ],
                      ),
                      selectedColor: const Color(0xFF00D9A8),
                      backgroundColor: isDark ? Colors.white.withOpacity(0.05) : const Color(0xFFF1F5F9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(color: selected ? const Color(0xFF00D9A8) : (isDark ? Colors.white12 : const Color(0xFFE2E8F0))),
                      ),
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _accountIds.add(acc.id);
                          } else {
                            _accountIds.remove(acc.id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 24),

                // 3. Categories Section
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _sectionHeader('Categories (${_categoryIds.isEmpty ? 'All' : _categoryIds.length})', icon: LucideIcons.layoutGrid),
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _categoryIds = categoriesToDisplay.map((c) => c.id).toSet();
                            });
                          },
                          child: const Text('Select All', style: TextStyle(fontSize: 11.5, color: Color(0xFF00D9A8), fontWeight: FontWeight.bold)),
                        ),
                        if (_categoryIds.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          GestureDetector(
                            onTap: () => setState(() => _categoryIds.clear()),
                            child: const Text('Clear', style: TextStyle(fontSize: 11.5, color: Color(0xFFFF5252), fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: categoriesToDisplay.map((cat) {
                    final selected = _categoryIds.contains(cat.id);
                    return FilterChip(
                      selected: selected,
                      avatar: Icon(cat.icon, size: 14, color: selected ? Colors.black : cat.color),
                      label: Text(cat.name, style: TextStyle(fontSize: 12, color: selected ? Colors.black : AppColors.text(context))),
                      selectedColor: const Color(0xFF00D9A8),
                      backgroundColor: isDark ? Colors.white.withOpacity(0.05) : const Color(0xFFF1F5F9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(color: selected ? const Color(0xFF00D9A8) : (isDark ? Colors.white12 : const Color(0xFFE2E8F0))),
                      ),
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _categoryIds.add(cat.id);
                          } else {
                            _categoryIds.remove(cat.id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 24),

                // 4. Amount Range Section
                _sectionHeader('Amount Range (${widget.currency})', icon: LucideIcons.banknote),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minController,
                        keyboardType: TextInputType.number,
                        style: TextStyle(color: AppColors.text(context), fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Min Amount',
                          hintStyle: TextStyle(color: AppColors.muted(context), fontSize: 12),
                          prefixText: '${widget.currency} ',
                          filled: true,
                          fillColor: isDark ? Colors.white.withOpacity(0.05) : const Color(0xFFF1F5F9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('-', style: TextStyle(color: AppColors.muted(context), fontSize: 18)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _maxController,
                        keyboardType: TextInputType.number,
                        style: TextStyle(color: AppColors.text(context), fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Max Amount',
                          hintStyle: TextStyle(color: AppColors.muted(context), fontSize: 12),
                          prefixText: '${widget.currency} ',
                          filled: true,
                          fillColor: isDark ? Colors.white.withOpacity(0.05) : const Color(0xFFF1F5F9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // 5. Date Range Selector
                _sectionHeader('Custom Date Range', icon: LucideIcons.calendar),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                      initialDateRange: _dateRange ?? DateTimeRange(
                        start: DateTime.now().subtract(const Duration(days: 30)),
                        end: DateTime.now(),
                      ),
                      builder: (context, child) {
                        return Theme(
                          data: isDark ? ThemeData.dark() : ThemeData.light(),
                          child: child!,
                        );
                      },
                    );
                    if (picked != null) {
                      setState(() => _dateRange = picked);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withOpacity(0.05) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _dateRange != null ? const Color(0xFF00D9A8) : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(LucideIcons.calendar, size: 16, color: Color(0xFF00D9A8)),
                            const SizedBox(width: 8),
                            Text(
                              _dateRange == null
                                  ? 'Select Date Range'
                                  : '${DateFormat('MMM dd, yyyy').format(_dateRange!.start)} - ${DateFormat('MMM dd, yyyy').format(_dateRange!.end)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _dateRange != null ? const Color(0xFF00D9A8) : AppColors.muted(context),
                              ),
                            ),
                          ],
                        ),
                        if (_dateRange != null)
                          GestureDetector(
                            onTap: () => setState(() => _dateRange = null),
                            child: const Icon(LucideIcons.x, size: 16, color: Color(0xFFFF5252)),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Apply Button Footer
          Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, MediaQuery.of(context).padding.bottom + 16),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00D9A8),
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
                child: const Text(
                  'Apply Filters',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, {required IconData icon}) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppColors.muted(context)),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            color: AppColors.text(context),
          ),
        ),
      ],
    );
  }
}
