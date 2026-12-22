import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/encryption_service.dart';
import '../services/premium_auth_service.dart';
import '../services/remote_config_service.dart';

// Dio provider
final dioProvider = Provider<Dio>((ref) {
  return Dio();
});

// Encryption service provider
final encryptionServiceProvider = Provider<EncryptionService>((ref) {
  return EncryptionService();
});

/// Thin provider that exposes [PremiumAuthService.isPremium] synchronously.
/// Reads directly from the cached SharedPreferences value — no async needed.
final premiumStatusProvider = Provider<bool>((ref) {
  return PremiumAuthService().isPremium;
});

final iapEnabledProvider = Provider<bool>((ref) {
  return RemoteConfigService().iapEnabled;
});

final premiumEnabledProvider = Provider<bool>((ref) {
  return RemoteConfigService().premiumEnabled;
});

/// Remote Config kill switch `receipt_scan_enabled` (default false). The scan
/// button shows whenever this is on; free users get the premium gate.
final receiptScanFlagProvider = Provider<bool>(
  (ref) => RemoteConfigService().receiptScanEnabled,
);
