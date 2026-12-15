import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/features/receipt_items/data/receipt_data_wipe.dart';
import 'package:rich_together/features/receipt_items/data/receipt_photo_store.dart';

void main() {
  late AppDatabase db;
  late Directory tmp;
  late ReceiptPhotoStore store;
  late ReceiptDataWipe wipe;

  Future<int> addProfile(String name, {bool active = false}) => db
      .into(db.profiles)
      .insert(
        ProfilesCompanion.insert(
          name: name,
          isActive: Value(active),
          createdAt: DateTime(2026, 1, 1),
        ),
      );

  Future<int> addAccount(int pid) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          profileId: pid,
          name: 'Wallet',
          type: AccountType.cash,
          currency: Currency.idr,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );

  Future<void> addTx(int pid, int acc, String? photo) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          profileId: pid,
          accountId: acc,
          type: TransactionType.expense,
          amount: 1000,
          date: DateTime(2026, 3, 1),
          receiptPhotoPath: Value(photo),
          createdAt: DateTime(2026, 3, 1),
        ),
      );

  Future<String> savePhoto() => store.save(Uint8List.fromList([0xFF, 0xD8, 1]));

  Future<bool> exists(String rel) async => (await store.resolve(rel)) != null;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tmp = await Directory.systemTemp.createTemp('receipt_wipe_test');
    store = ReceiptPhotoStore(docsDir: () async => tmp);
    wipe = ReceiptDataWipe(db: db, photos: store);
  });

  tearDown(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test(
    'Given receipt photos on disk When clearAllData Then the receipts directory is removed',
    () async {
      final pid = await addProfile('Personal', active: true);
      final acc = await addAccount(pid);
      final a = await savePhoto();
      final orphan = await savePhoto();
      await addTx(pid, acc, a);

      await wipe.clearAllData();

      expect(await exists(a), isFalse);
      expect(await exists(orphan), isFalse);
      expect(await Directory('${tmp.path}/receipts').exists(), isFalse);
      expect(await db.select(db.transactions).get(), isEmpty);
    },
  );

  test('Given no receipts directory When clearAllData Then no throw', () async {
    await addProfile('Personal', active: true);
    await wipe.clearAllData();
    expect(await db.select(db.profiles).get(), hasLength(1));
  });

  test(
    'Given two profiles with photos When deleteProfile Then only that profile photos are deleted',
    () async {
      final keep = await addProfile('Keep', active: true);
      final gone = await addProfile('Gone');
      final keepAcc = await addAccount(keep);
      final goneAcc = await addAccount(gone);
      final keepPhoto = await savePhoto();
      final gonePhoto1 = await savePhoto();
      final gonePhoto2 = await savePhoto();
      await addTx(keep, keepAcc, keepPhoto);
      await addTx(gone, goneAcc, gonePhoto1);
      await addTx(gone, goneAcc, gonePhoto2);
      await addTx(gone, goneAcc, null);

      await wipe.deleteProfile(gone);

      expect(await exists(gonePhoto1), isFalse);
      expect(await exists(gonePhoto2), isFalse);
      expect(await exists(keepPhoto), isTrue);
      final profiles = await db.select(db.profiles).get();
      expect(profiles.map((p) => p.id), contains(keep));
      expect(profiles.map((p) => p.id), isNot(contains(gone)));
    },
  );

  test(
    'Given the DB delete fails When deleteProfile Then no photo is deleted',
    () async {
      // The DB seeds one default profile; it is the only one here.
      final only = (await db.select(db.profiles).getSingle()).id;
      final acc = await addAccount(only);
      final photo = await savePhoto();
      await addTx(only, acc, photo);

      // Deleting the last profile throws before anything is removed.
      await expectLater(wipe.deleteProfile(only), throwsException);

      expect(await exists(photo), isTrue);
      expect(await db.select(db.transactions).get(), hasLength(1));
    },
  );

  test(
    'Given clearAndDeleteProfile When it commits Then it returns that profile photo paths',
    () async {
      final keep = await addProfile('Keep', active: true);
      final gone = await addProfile('Gone');
      final keepAcc = await addAccount(keep);
      final goneAcc = await addAccount(gone);
      await addTx(keep, keepAcc, 'receipts/keep.jpg');
      await addTx(gone, goneAcc, 'receipts/gone.jpg');
      await addTx(gone, goneAcc, null);

      final paths = await db.clearAndDeleteProfile(gone);

      expect(paths, ['receipts/gone.jpg']);
    },
  );
}
