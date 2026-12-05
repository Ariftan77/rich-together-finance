import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Which moment caused the founder feedback modal to appear.
enum FounderFeedbackTrigger { thirdOpen, tx100 }

/// Service that manages the "Feedback from the Founder" modal and submits
/// feedback to Supabase.
///
/// The modal is shown at most twice per device: once on the 3rd app open, and
/// once more after the user has 100 transactions (all profiles combined).
class FounderFeedbackService {
  static const String _openCountKey = 'app_open_count';
  static const String _modalShownKey = 'founder_modal_shown';
  static const String _tx100ShownKey = 'founder_modal_tx100_shown';
  static const int _targetOpenCount = 3;
  static const int _txThreshold = 100;

  /// Increments the app open counter and returns which prompt to show on this
  /// launch, or null for none.
  ///
  /// Flags are marked as shown before returning, so concurrent calls cannot
  /// trigger the modal twice. The 100-transaction prompt never fires before
  /// the 3rd open (e.g. a backup restored on a fresh install), and a user who
  /// already has 100+ transactions at the 3rd open is only asked once.
  static Future<FounderFeedbackTrigger?> promptToShow(
    Future<int> Function() countTransactions,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final firstShown = prefs.getBool(_modalShownKey) ?? false;
      final tx100Shown = prefs.getBool(_tx100ShownKey) ?? false;

      // Increment open count regardless — we always want an accurate tally.
      final newCount = (prefs.getInt(_openCountKey) ?? 0) + 1;
      await prefs.setInt(_openCountKey, newCount);

      if (!firstShown && newCount == _targetOpenCount) {
        await prefs.setBool(_modalShownKey, true);
        if (!tx100Shown && await countTransactions() >= _txThreshold) {
          await prefs.setBool(_tx100ShownKey, true);
        }
        return FounderFeedbackTrigger.thirdOpen;
      }

      if (tx100Shown || newCount < _targetOpenCount) return null;
      if (await countTransactions() < _txThreshold) return null;

      await prefs.setBool(_tx100ShownKey, true);
      return FounderFeedbackTrigger.tx100;
    } catch (_) {
      // If SharedPreferences or the count fails, do not show the modal.
      return null;
    }
  }

  /// Fire-and-forget: inserts a row into the `founder_feedback` Supabase
  /// table.  All errors are silently dropped — the app must never crash from
  /// this path.
  ///
  /// Feedback from the 100-transaction prompt gets " (100th)" appended to the
  /// contact so it can be told apart in the table without a schema change.
  static void submitFeedback({
    required String message,
    String? contact,
    required FounderFeedbackTrigger trigger,
  }) {
    final base = contact ?? '';
    final taggedContact = trigger == FounderFeedbackTrigger.tx100
        ? '$base (100th)'.trim()
        : base;
    unawaited(
      Future(() async {
        await Supabase.instance.client.from('founder_feedback').insert({
          'contact': taggedContact,
          'message': message,
          'created_at': DateTime.now().toIso8601String(),
        });
      }).catchError((_) {}),
    );
  }
}
