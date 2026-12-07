import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-app text size (Settings > Preferences > Text Size).
///
/// Saved on the device in SharedPreferences — not in the database — so it
/// needs no schema migration and does not travel with backups. Stored by
/// [Enum.name], so reordering values can never reinterpret a saved choice.
enum AppTextSize {
  standard(1.0),
  large(1.15),
  extraLarge(1.3);

  const AppTextSize(this.minScale);

  /// Smallest text scale factor the app will use. The phone's own font size
  /// still wins when it is larger.
  final double minScale;

  static AppTextSize fromName(String? name) => AppTextSize.values.firstWhere(
        (size) => size.name == name,
        orElse: () => AppTextSize.standard,
      );
}

const _prefKey = 'app_text_size';

/// Reads the saved size. Called in `main()` before `runApp` so the first frame
/// is already drawn at the right size.
Future<AppTextSize> loadAppTextSize() async {
  final prefs = await SharedPreferences.getInstance();
  return AppTextSize.fromName(prefs.getString(_prefKey));
}

class AppTextSizeNotifier extends StateNotifier<AppTextSize> {
  AppTextSizeNotifier(super.initial);

  Future<void> set(AppTextSize size) async {
    state = size;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, size.name);
  }
}

/// Overridden in `main()` with the value from [loadAppTextSize].
final appTextSizeProvider =
    StateNotifierProvider<AppTextSizeNotifier, AppTextSize>(
  (ref) => AppTextSizeNotifier(AppTextSize.standard),
);

/// The text scaler the app uses: the larger of the phone's font size and the
/// in-app choice. Standard returns the phone's scaler unchanged, so users who
/// never touch the setting see exactly the pre-feature behaviour, and the two
/// settings never multiply (1.3 × 1.3).
TextScaler effectiveTextScaler(TextScaler system, AppTextSize size) {
  if (size == AppTextSize.standard) return system;
  // Compare at body-text size: Android 14+ may scale non-linearly.
  const bodySize = 14.0;
  if (system.scale(bodySize) >= bodySize * size.minScale) return system;
  return TextScaler.linear(size.minScale);
}
