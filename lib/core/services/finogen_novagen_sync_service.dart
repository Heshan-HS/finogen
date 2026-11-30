import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../providers/novagen_business_provider.dart';

class FinogenPortfolioSnapshot {
  final double totalBalance;
  final double totalIncome;
  final double totalExpense;
  final double monthlyIncome;
  final double monthlyExpense;
  final double excludedBalance;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> recentPersonalTransactions;

  const FinogenPortfolioSnapshot({
    required this.totalBalance,
    required this.totalIncome,
    required this.totalExpense,
    required this.monthlyIncome,
    required this.monthlyExpense,
    required this.excludedBalance,
    required this.accounts,
    required this.recentPersonalTransactions,
  });

  Map<String, dynamic> toJson() => {
        'totalBalance': totalBalance,
        'totalIncome': totalIncome,
        'totalExpense': totalExpense,
        'savings': totalIncome - totalExpense,
        'monthlyIncome': monthlyIncome,
        'monthlyExpense': monthlyExpense,
        'excludedBalance': excludedBalance,
        'accounts': accounts,
        'recentPersonalTransactions': recentPersonalTransactions,
      };
}

class FinogenNovagenSyncService {
  static const String _primaryUrl = 'https://novagenvpn.com/api/billing/finogen-sync';
  static const String _fallbackUrl = 'http://152.53.236.30:5000/api/billing/finogen-sync';
  static const String _apiKey = 'finogen-secure-2024';

  static Timer? _debounce;
  static String? _lastHash;

  static void scheduleSync(NovaGenBusinessState state, {FinogenPortfolioSnapshot? portfolio}) {
    final pHash = portfolio == null
        ? 'no_p'
        : '${portfolio.totalBalance.toStringAsFixed(2)}_${portfolio.totalIncome.toStringAsFixed(2)}_${portfolio.totalExpense.toStringAsFixed(2)}_${portfolio.accounts.length}';
    final hash =
        '${state.totalRevenue.toStringAsFixed(2)}_${state.todayRevenue.toStringAsFixed(2)}_${state.thisWeekRevenue.toStringAsFixed(2)}_${state.thisMonthRevenue.toStringAsFixed(2)}_${state.netProfit.toStringAsFixed(2)}_${state.businessTransactions.length}_$pHash';
    if (_lastHash == hash) return;
    _lastHash = hash;

    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1500), () {
      pushNow(state, portfolio: portfolio);
    });
  }

  static Future<void> pushNow(NovaGenBusinessState state, {FinogenPortfolioSnapshot? portfolio}) async {
    final bodyMap = <String, dynamic>{
      'source': kIsWeb ? 'finogen-web' : 'finogen-app',
      'snapshot': {
        'totalRevenue': state.totalRevenue,
        'todayRevenue': state.todayRevenue,
        'thisWeekRevenue': state.thisWeekRevenue,
        'thisMonthRevenue': state.thisMonthRevenue,
        'netProfit': state.netProfit,
        'totalExpenses': state.totalExpenses,
        'totalServerCost': state.totalServerCost,
        'monthlyServerFee': state.monthlyServerFee,
        'daysUntilRenewal': state.daysUntilRenewal,
        'isServerPaidThisCycle': state.isServerPaidThisCycle,
      },
      'transactions': state.businessTransactions.map((t) {
        return {
          'id': t.id,
          'externalRefId': t.externalRefId,
          'amount': t.amount,
          'isIncome': t.isIncome,
          'categoryId': t.categoryId,
          'note': t.note,
          'date': t.date.toIso8601String(),
        };
      }).toList(),
    };
    if (portfolio != null) {
      bodyMap['portfolio'] = portfolio.toJson();
    }
    final payload = jsonEncode(bodyMap);

    for (final url in [_primaryUrl, _fallbackUrl]) {
      try {
        final resp = await http
            .post(
              Uri.parse(url),
              headers: {
                'Content-Type': 'application/json',
                'x-finogen-api-key': _apiKey,
              },
              body: payload,
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          debugPrint('[FinogenNovagenSync] Synced to $url OK');
          return;
        }
      } catch (e) {
        debugPrint('[FinogenNovagenSync] Sync to $url failed: $e');
      }
    }
  }
}
