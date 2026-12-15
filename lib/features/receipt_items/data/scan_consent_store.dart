import 'package:shared_preferences/shared_preferences.dart';

/// Remembers which AI provider label the user agreed to send receipts to,
/// and whether to keep the receipt photo by default.
class ScanConsentStore {
  static const _kProvider = 'receipt_scan_consent_provider';
  static const _kSavePhoto = 'receipt_scan_save_photo_default';

  Future<String?> acceptedProviderLabel() async =>
      (await SharedPreferences.getInstance()).getString(_kProvider);

  Future<void> accept(String label) async =>
      (await SharedPreferences.getInstance()).setString(_kProvider, label);

  Future<bool> savePhotoDefault() async =>
      (await SharedPreferences.getInstance()).getBool(_kSavePhoto) ?? true;

  Future<void> setSavePhotoDefault(bool value) async =>
      (await SharedPreferences.getInstance()).setBool(_kSavePhoto, value);
}
