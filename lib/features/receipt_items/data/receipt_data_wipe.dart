import 'package:flutter/foundation.dart';

import '../../../core/database/database.dart';
import 'receipt_photo_store.dart';

/// Runs the destructive DB wipes together with the receipt photo files they
/// orphan. Files are only touched after the DB work has committed, so a failed
/// delete never leaves rows pointing at missing photos.
class ReceiptDataWipe {
  final AppDatabase db;
  final ReceiptPhotoStore photos;

  const ReceiptDataWipe({required this.db, required this.photos});

  /// "Clear all data": wipes every table, then the whole receipts directory.
  Future<void> clearAllData() async {
    await db.clearAllData();
    try {
      await photos.deleteAll();
    } on Exception catch (e) {
      // The data is gone already; a leftover file must not fail the wipe.
      debugPrint('ReceiptDataWipe.clearAllData: photo cleanup failed: $e');
    }
  }

  /// Deletes [profileId] with its data, then that profile's receipt photos.
  Future<void> deleteProfile(int profileId) async {
    final paths = await db.clearAndDeleteProfile(profileId);
    for (final path in paths) {
      try {
        await photos.delete(path);
      } on Exception catch (e) {
        debugPrint('ReceiptDataWipe.deleteProfile: photo cleanup failed: $e');
      }
    }
  }
}
