import 'dart:async';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/daos/transaction_dao.dart';

/// Thin static wrapper around Firebase Analytics.
///
/// Every method uses the fire-and-forget pattern:
///   - `unawaited` so callers are never blocked.
///   - `.catchError((_) {})` so analytics errors never crash the app.
class AnalyticsService {
  AnalyticsService._();

  // ---------------------------------------------------------------------------
  // Onboarding events
  // ---------------------------------------------------------------------------

  static void trackOnboardingStarted() {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'onboarding_started')
          .catchError((_) {}),
    );
  }

  static void trackOnboardingStepCompleted(String stepName, {bool skipped = false}) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'onboarding_step_completed', parameters: {
            'step_name': stepName,
            'action': skipped ? 'skipped' : 'completed',
          })
          .catchError((_) {}),
    );
  }

  static void trackOnboardingCompleted() {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'onboarding_completed')
          .catchError((_) {}),
    );
  }

  static void trackWelcomeScreenShown({required String currency, required String language}) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'welcome_screen_shown', parameters: {
            'currency': currency,
            'language': language,
          })
          .catchError((_) {}),
    );
  }

  static void trackWelcomeLanguageChanged(String language) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'welcome_language_changed', parameters: {
            'language': language,
          })
          .catchError((_) {}),
    );
  }

  static void trackWelcomeCurrencyChanged(String currency) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'welcome_currency_changed', parameters: {
            'currency': currency,
          })
          .catchError((_) {}),
    );
  }

  static void trackWelcomeGetStartedTapped({required String currency, required String language}) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'welcome_get_started_tapped', parameters: {
            'currency': currency,
            'language': language,
          })
          .catchError((_) {}),
    );
  }

  // ---------------------------------------------------------------------------
  // First screen visit events
  // ---------------------------------------------------------------------------

  static void trackFirstWalletVisit() {
    unawaited(_fireOnce(
      key: 'analytics_first_wallet_visit',
      eventName: 'first_wallet_visit',
    ).catchError((_) {}));
  }

  static void trackFirstOverviewVisit() {
    unawaited(_fireOnce(
      key: 'analytics_first_overview_visit',
      eventName: 'first_overview_visit',
    ).catchError((_) {}));
  }

  static void trackFirstWealthVisit() {
    unawaited(_fireOnce(
      key: 'analytics_first_wealth_visit',
      eventName: 'first_wealth_visit',
    ).catchError((_) {}));
  }

  static void trackFirstSettingsVisit() {
    unawaited(_fireOnce(
      key: 'analytics_first_settings_visit',
      eventName: 'first_settings_visit',
    ).catchError((_) {}));
  }

  static void trackScreenView(String screenName, {String? screenClass}) {
    unawaited(
      FirebaseAnalytics.instance
          .logScreenView(
            screenName: screenName,
            screenClass: screenClass ?? screenName,
          )
          .catchError((_) {}),
    );
  }

  // ---------------------------------------------------------------------------
  // Transaction events
  // ---------------------------------------------------------------------------

  /// Fired only on the very first transaction ever saved.
  static void trackFirstTransactionAdded() {
    unawaited(_fireOnce(
      key: 'analytics_first_transaction_added',
      eventName: 'first_transaction_added',
    ).catchError((_) {}));
  }

  /// Fired once-ever when the user has saved at least 10 transactions.
  static void trackTenTransactionsAdded() {
    unawaited(_fireOnce(
      key: 'analytics_ten_transactions_added',
      eventName: 'ten_transactions_added',
    ).catchError((_) {}));
  }

  // ---------------------------------------------------------------------------
  // Churn / re-engagement events
  // ---------------------------------------------------------------------------

  static bool _noTx7DaysChecked = false;

  /// Fired on the first cold-open per session when the user has made zero
  /// transactions in the last 7 days. Acts as a churn signal.
  static Future<void> checkAndTrackNoTransactionsIn7Days(
    TransactionDao dao,
    int profileId,
  ) async {
    if (_noTx7DaysChecked) return;
    _noTx7DaysChecked = true;
    try {
      final totalCount = await dao.countAllTransactions(profileId);
      if (totalCount < 3) return;
      final cutoff = DateTime.now().subtract(const Duration(days: 7));
      final recentCount = await dao.countTransactionsSince(profileId, cutoff);
      if (recentCount == 0) {
        await FirebaseAnalytics.instance
            .logEvent(name: 'no_transaction_in_7_days');
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Engagement events
  // ---------------------------------------------------------------------------

  /// Fired every time the "Feedback from the Founder" modal is shown.
  /// The modal itself is already once-ever gated by [FounderFeedbackService],
  /// so this event will naturally fire at most once per device.
  static void trackFounderFeedbackShown() {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'founder_feedback_shown')
          .catchError((_) {}),
    );
  }

  /// Fired when the founder feedback modal is shown because the user reached
  /// 100 transactions. Once-ever gated by [FounderFeedbackService].
  static void trackFounderFeedbackTx100Shown() {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'founder_feedback_tx100_shown')
          .catchError((_) {}),
    );
  }

  // ---------------------------------------------------------------------------
  // Budget events
  // ---------------------------------------------------------------------------

  /// Fired only on the very first budget ever created.
  static void trackFirstBudgetCreated() {
    unawaited(_fireOnce(
      key: 'analytics_first_budget_created',
      eventName: 'first_budget_created',
    ).catchError((_) {}));
  }

  // ---------------------------------------------------------------------------
  // Account / Goal / Analytics / Backup events
  // ---------------------------------------------------------------------------

  /// Fired only on the very first account ever added.
  static void logFirstAccountAdded() {
    unawaited(_fireOnce(
      key: 'first_account_added_fired',
      eventName: 'first_account_added',
    ).catchError((_) {}));
  }

  /// Fired only on the very first goal ever created.
  static void logFirstGoalCreated() {
    unawaited(_fireOnce(
      key: 'first_goal_created_fired',
      eventName: 'first_goal_created',
    ).catchError((_) {}));
  }

  /// Fired only the first time the user visits the Deep Analytics tab.
  static void logFirstDeepAnalyticVisit() {
    unawaited(_fireOnce(
      key: 'first_deep_analytic_visit_fired',
      eventName: 'first_deep_analytic_visit',
    ).catchError((_) {}));
  }

  /// Fired only on the very first debt ever created.
  static void logFirstDebtCreated() {
    unawaited(_fireOnce(
      key: 'first_debt_created_fired',
      eventName: 'first_debt_created',
    ).catchError((_) {}));
  }

  /// Fired only the first time the user toggles the daily cloud backup switch.
  static void logToggleDailyBackup({required bool enabled}) {
    unawaited(_fireOnce(
      key: 'toggle_daily_backup_fired',
      eventName: 'toggle_daily_backup',
    ).catchError((_) {}));
  }

  // ---------------------------------------------------------------------------
  // Report export events
  // ---------------------------------------------------------------------------

  /// Fired every time a report is successfully exported from the Advanced
  /// Reports modal. [reportType] is a short snake_case event name that
  /// identifies which report was exported.
  static void logReportExported(String reportType) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: reportType)
          .catchError((_) {}),
    );
  }

  // ---------------------------------------------------------------------------
  // Premium events
  // ---------------------------------------------------------------------------

  /// Fired every time the premium gate modal is shown.
  static void trackPremiumModalGateOpen() {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'premium_modal_gate_open')
          .catchError((_) {}),
    );
  }

  /// Fired when the user taps the "Get Premium" / "Unlock Premium" button.
  /// [source] is either `'modal'` (premium gate modal) or `'settings'`.
  static void trackGetPremiumTapped({required String source}) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'get_premium', parameters: {
            'source': source,
          })
          .catchError((_) {}),
    );
  }

  // ---------------------------------------------------------------------------
  // Sign-in events
  // ---------------------------------------------------------------------------

  static void logSignInProvider({required String provider}) {
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: 'sign_in_provider', parameters: {
            'provider': provider,
          })
          .catchError((_) {}),
    );
  }

  // ---------------------------------------------------------------------------
  // Receipt scan events (never carry receipt content)
  // ---------------------------------------------------------------------------

  static void trackScanStarted() => _logSafe('scan_started');

  static void trackScanSucceeded() => _logSafe('scan_succeeded');

  /// [reason] is the failure type only, e.g. `offline` or `limit_reached`.
  static void trackScanFailed(String reason) =>
      _logSafe('scan_failed', {'reason': reason});

  static void trackScanSaved({required int itemCount}) =>
      _logSafe('scan_saved', {'item_count': itemCount});

  /// [count] is how many items are now compared with the anchor (0-4).
  static void trackItemCompareAdded({required int count}) =>
      _logSafe('item_compare_added', {'count': count});

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  static Future<void> _fireOnce({
    required String key,
    required String eventName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(key) ?? false) return;
    await prefs.setBool(key, true);
    await FirebaseAnalytics.instance.logEvent(name: eventName);
  }

  /// Like the other events, but also swallows the synchronous error
  /// `FirebaseAnalytics.instance` throws when Firebase isn't initialised.
  static void _logSafe(String name, [Map<String, Object>? parameters]) {
    try {
      unawaited(
        FirebaseAnalytics.instance
            .logEvent(name: name, parameters: parameters)
            .catchError((_) {}),
      );
    } catch (_) {}
  }
}
