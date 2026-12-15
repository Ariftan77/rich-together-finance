import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/features/receipt_items/data/receipt_photo_store.dart';
import 'package:rich_together/features/receipt_items/data/scan_consent_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tmp;
  late ReceiptPhotoStore store;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('receipt_store_test');
    store = ReceiptPhotoStore(docsDir: () async => tmp);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test(
    'Given jpeg bytes When save, resolve, delete Then round trip works',
    () async {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 9]);
      final rel = await store.save(bytes);
      expect(rel, matches(RegExp(r'^receipts/[0-9a-f-]{36}\.jpg$')));

      final file = await store.resolve(rel);
      expect(file, isNotNull);
      expect(await file!.readAsBytes(), bytes);

      await store.delete(rel);
      expect(await store.resolve(rel), isNull);
    },
  );

  test('Given a missing file When delete Then no throw', () async {
    await store.delete('receipts/nope.jpg');
    await store.delete(null);
  });

  test('Given a missing file When resolve Then null', () async {
    expect(await store.resolve('receipts/nope.jpg'), isNull);
  });

  test('Given a traversal path When resolve or delete Then ignored', () async {
    final outside = File(
      '${tmp.parent.path}/receipt_outside_${tmp.hashCode}.jpg',
    );
    await outside.writeAsBytes([1]);
    addTearDown(() async {
      if (await outside.exists()) await outside.delete();
    });
    final rel = '../${outside.uri.pathSegments.last}';
    expect(await store.resolve(rel), isNull);
    await store.delete(rel);
    expect(await outside.exists(), isTrue);
  });

  group('ScanConsentStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test(
      'Given fresh prefs Then no accepted label and savePhoto defaults true',
      () async {
        final c = ScanConsentStore();
        expect(await c.acceptedProviderLabel(), isNull);
        expect(await c.savePhotoDefault(), isTrue);
      },
    );

    test('Given accept and setSavePhotoDefault Then values persist', () async {
      final c = ScanConsentStore();
      await c.accept('Google Gemini');
      await c.setSavePhotoDefault(false);
      expect(await c.acceptedProviderLabel(), 'Google Gemini');
      expect(await c.savePhotoDefault(), isFalse);
    });
  });
}
