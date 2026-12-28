import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Controls whether headline balances on Overview and Wallet are masked (`••••••`).
/// Persisted in [SharedPreferences] so the user's privacy choice sticks across launches.
class BalancePrivacyNotifier extends StateNotifier<bool> {
  static const _prefsKey = 'in_app_balances_masked';

  BalancePrivacyNotifier() : super(false) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_prefsKey) ?? false;
      if (mounted) state = saved;
    } catch (_) {}
  }

  Future<void> toggle() async {
    final next = !state;
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, next);
    } catch (_) {}
  }
}

final balancePrivacyProvider =
    StateNotifierProvider<BalancePrivacyNotifier, bool>(
  (ref) => BalancePrivacyNotifier(),
);
