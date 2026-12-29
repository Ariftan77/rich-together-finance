import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/service_providers.dart';
import '../../../../core/services/iap_service.dart';
import '../../../../core/services/premium_auth_service.dart';
import '../../../../shared/widgets/premium_gate_modal.dart';
import '../../data/receipt_data_wipe.dart';
import '../../data/receipt_photo_store.dart';
import '../../data/receipt_scan_service.dart';
import '../../data/scan_consent_store.dart';
import '../screens/receipt_camera_screen.dart';

export '../../../../core/providers/service_providers.dart'
    show receiptScanFlagProvider;

final receiptScanServiceProvider = Provider<ReceiptScanService>(
  (ref) => const ReceiptScanService(invoke: ReceiptScanService.supabaseInvoke),
);

final receiptPhotoStoreProvider = Provider<ReceiptPhotoStore>(
  (ref) => ReceiptPhotoStore(docsDir: getApplicationDocumentsDirectory),
);

/// DB wipes that also remove the receipt photos they orphan.
final receiptDataWipeProvider = Provider<ReceiptDataWipe>(
  (ref) => ReceiptDataWipe(
    db: ref.watch(databaseProvider),
    photos: ref.watch(receiptPhotoStoreProvider),
  ),
);

final scanConsentStoreProvider = Provider<ScanConsentStore>(
  (ref) => ScanConsentStore(),
);

/// Scanning itself is allowed only for premium users while the flag is on.
final receiptScanEnabledProvider = Provider<bool>((ref) {
  final premium = ref.watch(premiumStatusProvider);
  return premium && ref.watch(receiptScanFlagProvider);
});

/// Shows the premium gate for scanning; resolves true after a purchase/restore.
final scanPremiumGateProvider =
    Provider<Future<bool> Function(BuildContext, WidgetRef)>(
  (ref) => (context, widgetRef) {
    final trans = widgetRef.read(translationsProvider);
    return showPremiumGateModal(
      context,
      widgetRef,
      title: trans.scanPremiumTitle,
      description: trans.scanPremiumDesc,
      icon: Icons.document_scanner_outlined,
    );
  },
);

/// Opens the in-app rear camera screen; null when the user cancels.
final receiptCameraCaptureProvider =
    Provider<Future<XFile?> Function(BuildContext)>(
  (ref) => (context) => Navigator.of(context).push<XFile>(
    MaterialPageRoute(builder: (_) => const ReceiptCameraScreen()),
  ),
);

/// Opens the gallery picker; null when the user cancels.
final receiptImagePickerProvider = Provider<Future<XFile?> Function(ImageSource)>(
  (ref) => (source) => ImagePicker().pickImage(source: source),
);

/// A photo taken just before Android closed the app, if any.
final receiptLostPhotoProvider = Provider<Future<XFile?> Function()>(
  (ref) => () async {
    if (!Platform.isAndroid) return null;
    return (await ImagePicker().retrieveLostData()).files?.firstOrNull;
  },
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
Future<Map<String, dynamic>> scanIdentity() => resolveScanIdentity(
  waitForSession: PremiumAuthService().waitForSessionRestore,
  userId: () => PremiumAuthService().userId,
  temporaryId: IapService().getOrCreateTemporaryUserId,
);

Future<Map<String, dynamic>> resolveScanIdentity({
  required Future<void> Function() waitForSession,
  required String? Function() userId,
  required Future<String> Function() temporaryId,
}) async {
  // Right after launch a signed-in user's session may still be restoring;
  // sending the temporary id then would look like a non-premium user.
  if (userId() == null) await waitForSession();
  final id = userId();
  if (id != null && id.isNotEmpty) return {'user_id': id};
  return {'temporary_user_id': await temporaryId()};
}
