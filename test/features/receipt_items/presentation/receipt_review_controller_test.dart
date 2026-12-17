import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/daos/item_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/models/receipt_draft.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/receipt_items/data/receipt_photo_store.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_review_controller.dart';

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]);

ReceiptDraft _draft({Currency currency = Currency.idr, String? newCategory}) =>
    ReceiptDraft(
      storeName: 'Superindo',
      date: DateTime(2026, 12, 15),
      currency: currency,
      total: 28900,
      title: 'Belanja Superindo',
      newCategoryName: newCategory,
      items: const [
        DraftItem(
          rawText: 'TLR AYM NGR 10S',
          name: 'Telur Ayam Negeri 10S',
          quantity: 1,
          unitPrice: 28900,
          lineTotal: 28900,
        ),
      ],
    );

Account _account(int id, Currency c) => Account(
  id: id,
  profileId: 1,
  name: 'W$id',
  type: AccountType.cash,
  currency: c,
  initialBalance: 0,
  isActive: true,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  isSynced: false,
);

void main() {
  late AppDatabase db;
  late Directory tmp;
  late int profileId;
  late int idrAccount;
  late int sgdAccount;

  Future<int> addAccount(Currency c) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          profileId: profileId,
          name: 'Wallet ${c.code}',
          type: AccountType.cash,
          currency: c,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tmp = await Directory.systemTemp.createTemp('receipt_review_test');
    profileId = await db
        .into(db.profiles)
        .insert(ProfilesCompanion.insert(name: 'P', createdAt: DateTime(2026)));
    idrAccount = await addAccount(Currency.idr);
    sgdAccount = await addAccount(Currency.sgd);
  });

  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  ProviderContainer container(ReceiptReviewState seed) {
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        activeProfileIdProvider.overrideWithValue(profileId),
        receiptPhotoStoreProvider.overrideWithValue(
          ReceiptPhotoStore(docsDir: () async => tmp),
        ),
        receiptReviewSeedProvider.overrideWithValue(seed),
      ],
    );
    // Keep the auto-dispose controller alive for the whole test.
    c.listen(receiptReviewControllerProvider, (_, _) {});
    addTearDown(c.dispose);
    return c;
  }

  Future<List<FileSystemEntity>> receiptFiles() async {
    final dir = Directory('${tmp.path}/receipts');
    if (!await dir.exists()) return [];
    return dir.list().toList();
  }

  group('length limits', () {
    test('Given overlong typed text When set Then title, category and item name are clamped', () {
      final c = container(ReceiptReviewState(draft: _draft()));
      final ctrl = c.read(receiptReviewControllerProvider.notifier);

      ctrl.setTitle('T' * 300);
      ctrl.setNewCategory('C' * 300);
      ctrl.updateItem(0, _draft().items.single.copyWith(name: 'N' * 300));

      final d = c.read(receiptReviewControllerProvider).draft;
      expect(d.title.length, kReceiptTitleMaxLength);
      expect(d.newCategoryName!.length, kCategoryNameMaxLength);
      expect(d.items.single.name.length, kItemNameMaxLength);
    });
  });

  group('canSave', () {
    final accounts = [_account(1, Currency.idr), _account(2, Currency.sgd)];
    final categorised = _draft().copyWith(categoryId: 3);

    test('Given no wallet chosen When checked Then false', () {
      expect(canSave(ReceiptReviewState(draft: categorised), accounts), isFalse);
    });

    test('Given matching wallet, positive total and a category When checked Then true', () {
      expect(
        canSave(ReceiptReviewState(draft: categorised, accountId: 1), accounts),
        isTrue,
      );
    });

    test('Given a new category name instead of an existing one When checked Then true', () {
      expect(
        canSave(
          ReceiptReviewState(draft: _draft(newCategory: 'Groceries'), accountId: 1),
          accounts,
        ),
        isTrue,
      );
    });

    test('Given no category When checked Then false', () {
      expect(
        canSave(ReceiptReviewState(draft: _draft(), accountId: 1), accounts),
        isFalse,
      );
    });

    test('Given a blank new category name When checked Then false', () {
      expect(
        canSave(
          ReceiptReviewState(draft: _draft(newCategory: '  '), accountId: 1),
          accounts,
        ),
        isFalse,
      );
    });

    test('Given wallet in another currency When checked Then false', () {
      expect(
        canSave(ReceiptReviewState(draft: categorised, accountId: 2), accounts),
        isFalse,
      );
    });

    test('Given zero total When checked Then false', () {
      final s = ReceiptReviewState(
        draft: categorised.copyWith(total: 0),
        accountId: 1,
      );
      expect(canSave(s, accounts), isFalse);
    });

    test('Given wallet id not in list When checked Then false', () {
      expect(
        canSave(ReceiptReviewState(draft: categorised, accountId: 99), accounts),
        isFalse,
      );
    });
  });

  group('edits', () {
    test(
      'Given a chosen wallet When currency changes Then wallet is cleared',
      () {
        final c = container(ReceiptReviewState(draft: _draft()));
        final ctrl = c.read(receiptReviewControllerProvider.notifier);
        ctrl.setAccount(idrAccount);
        ctrl.setCurrency(Currency.sgd);
        final s = c.read(receiptReviewControllerProvider);
        expect(s.draft.currency, Currency.sgd);
        expect(s.accountId, isNull);
      },
    );

    test(
      'Given a new category suggestion When existing category picked Then suggestion dropped',
      () {
        final c = container(
          ReceiptReviewState(draft: _draft(newCategory: 'Groceries')),
        );
        c.read(receiptReviewControllerProvider.notifier).setCategory(5);
        final d = c.read(receiptReviewControllerProvider).draft;
        expect(d.categoryId, 5);
        expect(d.newCategoryName, isNull);
      },
    );

    test(
      'Given items When one is updated and another removed Then list reflects both',
      () {
        final base = _draft().copyWith(
          items: [
            ..._draft().items,
            const DraftItem(
              rawText: 'AQUA 600',
              name: 'Aqua 600ml',
              quantity: 1,
              unitPrice: 3500,
              lineTotal: 3500,
            ),
          ],
        );
        final c = container(ReceiptReviewState(draft: base));
        final ctrl = c.read(receiptReviewControllerProvider.notifier);
        ctrl.updateItem(1, base.items[1].copyWith(name: 'Aqua Botol 600ml'));
        ctrl.removeItem(0);
        final items = c.read(receiptReviewControllerProvider).draft.items;
        expect(items.map((i) => i.name), ['Aqua Botol 600ml']);
      },
    );
  });

  group('save', () {
    test(
      'Given a new category When saved Then category exists only after save',
      () async {
        final c = container(
          ReceiptReviewState(
            draft: _draft(newCategory: 'Groceries Receipt'),
            photo: _jpeg,
            savePhoto: false,
          ),
        );
        final ctrl = c.read(receiptReviewControllerProvider.notifier);
        ctrl.setAccount(idrAccount);

        Future<List<Category>> named() => (db.select(
          db.categories,
        )..where((t) => t.name.equals('Groceries Receipt'))).get();
        expect(await named(), isEmpty);

        final txId = await ctrl.save();

        expect(txId, isNotNull);
        final cats = await named();
        expect(cats, hasLength(1));
        final tx = await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(txId!))).getSingle();
        expect(tx.categoryId, cats.single.id);
        expect(tx.amount, 28900);
        expect(tx.accountId, idrAccount);
      },
    );

    test(
      'Given savePhoto off When saved Then no file is stored and path is null',
      () async {
        final c = container(
          ReceiptReviewState(draft: _draft(), photo: _jpeg, savePhoto: false),
        );
        final ctrl = c.read(receiptReviewControllerProvider.notifier);
        ctrl.setAccount(idrAccount);

        final txId = await ctrl.save();

        expect(await receiptFiles(), isEmpty);
        final tx = await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(txId!))).getSingle();
        expect(tx.receiptPhotoPath, isNull);
      },
    );

    test(
      'Given savePhoto on When saved Then the file is stored and linked',
      () async {
        final c = container(
          ReceiptReviewState(draft: _draft(), photo: _jpeg, savePhoto: true),
        );
        final ctrl = c.read(receiptReviewControllerProvider.notifier);
        ctrl.setAccount(idrAccount);

        final txId = await ctrl.save();

        final files = await receiptFiles();
        expect(files, hasLength(1));
        final tx = await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(txId!))).getSingle();
        expect(tx.receiptPhotoPath, startsWith('receipts/'));
        expect(
          await File('${tmp.path}/${tx.receiptPhotoPath}').readAsBytes(),
          _jpeg,
        );
      },
    );

    test(
      'Given the DAO throws When saved Then the saved photo is deleted and error rethrown',
      () async {
        final c = container(
          ReceiptReviewState(
            draft: _draft(), // IDR receipt
            photo: _jpeg,
            savePhoto: true,
          ),
        );
        final ctrl = c.read(receiptReviewControllerProvider.notifier);
        // Bypass the UI guard: an SGD wallet makes saveScannedReceipt throw.
        ctrl.setAccount(sgdAccount);

        await expectLater(ctrl.save(), throwsA(isA<StateError>()));

        expect(await receiptFiles(), isEmpty);
        expect(await db.select(db.transactions).get(), isEmpty);
      },
    );

    test('Given no wallet When saved Then nothing is written', () async {
      final c = container(
        ReceiptReviewState(draft: _draft(), photo: _jpeg, savePhoto: true),
      );

      final txId = await c
          .read(receiptReviewControllerProvider.notifier)
          .save();

      expect(txId, isNull);
      expect(await receiptFiles(), isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
    });
  });

  group('ItemDao.namesByIds', () {
    test(
      'Given saved names When looked up Then returns only this profile ids',
      () async {
        final dao = ItemDao(db);
        await dao.saveScannedReceipt(
          profileId: profileId,
          accountId: idrAccount,
          draft: _draft(),
        );
        final ids = (await db.select(db.itemNames).get())
            .map((n) => n.id)
            .toList();

        final names = await dao.namesByIds(profileId, ids);
        expect(names.values, ['Telur Ayam Negeri 10S']);
        expect(await dao.namesByIds(profileId + 1, ids), isEmpty);
        expect(await dao.namesByIds(profileId, const []), isEmpty);
      },
    );
  });
}
