import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/providers/service_providers.dart';
import '../../../../core/services/iap_service.dart';
import '../../../../core/services/premium_auth_service.dart';
import '../../../../core/services/remote_config_service.dart';
import '../../data/receipt_photo_store.dart';
import '../../data/receipt_scan_service.dart';
import '../../data/scan_consent_store.dart';

final receiptScanServiceProvider = Provider<ReceiptScanService>(
  (ref) => const ReceiptScanService(invoke: ReceiptScanService.supabaseInvoke),
);

final receiptPhotoStoreProvider = Provider<ReceiptPhotoStore>(
  (ref) => ReceiptPhotoStore(docsDir: getApplicationDocumentsDirectory),
);

final scanConsentStoreProvider = Provider<ScanConsentStore>(
  (ref) => ScanConsentStore(),
);

/// Scan entry points show only for premium users while the Remote Config flag is on.
final receiptScanEnabledProvider = Provider<bool>((ref) {
  final premium = ref.watch(premiumStatusProvider);
  return premium && RemoteConfigService().receiptScanEnabled;
});

/// Opens the camera or gallery; null when the user cancels.
final receiptImagePickerProvider = Provider<Future<XFile?> Function(ImageSource)>(
  (ref) => (source) => ImagePicker().pickImage(source: source),
);

/// Compresses a picked photo into the JPEG the server accepts.
final receiptImagePreparerProvider = Provider<Future<Uint8List> Function(XFile)>(
  (ref) => prepareImage,
);

/// Resolves the identity sent with each scan-receipt call.
final scanIdentityProvider = Provider<Future<Map<String, dynamic>> Function()>(
  (ref) => scanIdentity,
);

/// The one identity field the scan-receipt function expects: `user_id` when
/// signed in, otherwise the same temporary id [IapService] sends.
Future<Map<String, dynamic>> scanIdentity() async {
  final userId = PremiumAuthService().userId;
  if (userId != null && userId.isNotEmpty) return {'user_id': userId};
  return {'temporary_user_id': await IapService().getOrCreateTemporaryUserId()};
}
