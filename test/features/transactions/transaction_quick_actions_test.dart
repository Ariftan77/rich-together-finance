import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/transactions/presentation/providers/highlight_provider.dart';
import 'package:rich_together/features/transactions/presentation/widgets/transaction_list_item.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';

class _SpyTransactionDao extends TransactionDao {
  _SpyTransactionDao(super.db);

  final deleted = <int>[];

  @override
  Future<int> deleteTransaction(int id) async {
    deleted.add(id);
    return 1;
  }
}

Transaction _tx({
  TransactionType type = TransactionType.expense,
  int? debtId,
}) =>
    Transaction(
      id: 1,
      profileId: 1,
      accountId: 1,
      categoryId: 7,
      type: type,
      amount: 25000,
      date: DateTime(2026, 12, 15, 12, 30),
      title: 'Nasi Padang',
      debtId: debtId,
      createdAt: DateTime(2026, 12, 15, 12, 30),
      isSynced: false,
    );

void main() {
  late AppDatabase db;
  late _SpyTransactionDao dao;

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('id');
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = _SpyTransactionDao(db);
  });

  tearDown(() => db.close());

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required Transaction transaction,
    bool enableQuickActions = true,
    AppThemeMode mode = AppThemeMode.defaultTheme,
    AppTranslations? trans,
    String lang = 'en',
    TransactionHighlight? highlight,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        activeProfileIdProvider.overrideWithValue(1),
        translationsProvider.overrideWithValue(trans ?? AppTranslationsEn()),
        localeProvider.overrideWithValue(Locale(lang)),
        showDecimalProvider.overrideWithValue(false),
        hideCategoryIconProvider.overrideWithValue(false),
        cardShadowProvider.overrideWithValue(false),
        transactionDaoProvider.overrideWithValue(dao),
      ],
    );
    addTearDown(container.dispose);
    if (highlight != null) {
      container.read(transactionHighlightProvider.notifier).state = highlight;
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: AppThemeProvider(
            themeMode: mode,
            child: Scaffold(
              body: SingleChildScrollView(
                child: TransactionListItem(
                  transaction: transaction,
                  enableQuickActions: enableQuickActions,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  final locales = <String, AppTranslations>{
    'en': AppTranslationsEn(),
    'id': AppTranslationsId(),
  };

  group('quick actions menu', () {
    for (final entry in locales.entries) {
      for (final mode in AppThemeMode.values) {
        testWidgets(
          'long-press on a plain expense opens duplicate + delete '
          '(${entry.key}, $mode)',
          (tester) async {
            final trans = entry.value;
            await pump(
              tester,
              transaction: _tx(),
              trans: trans,
              lang: entry.key,
              mode: mode,
            );

            await tester.longPress(find.text('Nasi Padang'));
            await tester.pumpAndSettle();

            expect(find.text(trans.txnActionDuplicate), findsOneWidget);
            expect(find.text(trans.delete), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('a transfer only offers delete (no duplicate)', (tester) async {
      final trans = AppTranslationsEn();
      await pump(tester, transaction: _tx(type: TransactionType.transfer));

      await tester.longPress(find.text('Nasi Padang'));
      await tester.pumpAndSettle();

      expect(find.text(trans.txnActionDuplicate), findsNothing);
      expect(find.text(trans.delete), findsOneWidget);
    });

    Future<void> holdWithoutTap(WidgetTester tester, Finder target) async {
      final gesture = await tester.startGesture(tester.getCenter(target));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.cancel();
      await tester.pumpAndSettle();
    }

    testWidgets('does nothing when quick actions are not enabled',
        (tester) async {
      final trans = AppTranslationsEn();
      await pump(tester, transaction: _tx(), enableQuickActions: false);

      await holdWithoutTap(tester, find.text('Nasi Padang'));

      expect(find.text(trans.txnActionDuplicate), findsNothing);
      expect(find.text(trans.delete), findsNothing);
    });

    testWidgets('never offers actions on a debt-linked row', (tester) async {
      final trans = AppTranslationsEn();
      await pump(tester, transaction: _tx(debtId: 5));

      await holdWithoutTap(tester, find.text('Nasi Padang'));

      expect(find.text(trans.txnActionDuplicate), findsNothing);
      expect(find.text(trans.delete), findsNothing);
    });

    testWidgets('never offers actions on debt or investment types',
        (tester) async {
      final trans = AppTranslationsEn();
      for (final type in [
        TransactionType.debtIn,
        TransactionType.debtPaymentOut,
        TransactionType.investmentOut,
        TransactionType.adjustmentIn,
      ]) {
        await pump(tester, transaction: _tx(type: type));
        await holdWithoutTap(tester, find.text('Nasi Padang'));
        expect(find.text(trans.delete), findsNothing, reason: '$type');
      }
    });
  });

  group('delete from the menu', () {
    testWidgets('confirming deletes the transaction and shows feedback',
        (tester) async {
      final trans = AppTranslationsEn();
      await pump(tester, transaction: _tx());

      await tester.longPress(find.text('Nasi Padang'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(trans.delete));
      await tester.pumpAndSettle();

      // Confirmation dialog, nothing deleted yet.
      expect(find.text(trans.txnDeleteConfirmTitle), findsOneWidget);
      expect(dao.deleted, isEmpty);

      await tester.tap(find.text(trans.delete));
      await tester.pumpAndSettle();

      expect(dao.deleted, [1]);
      expect(find.text(trans.txnDeleted), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelling the confirmation deletes nothing', (tester) async {
      final trans = AppTranslationsEn();
      await pump(tester, transaction: _tx());

      await tester.longPress(find.text('Nasi Padang'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(trans.delete));
      await tester.pumpAndSettle();
      await tester.tap(find.text(trans.cancel));
      await tester.pumpAndSettle();

      expect(dao.deleted, isEmpty);
      expect(find.text(trans.txnDeleted), findsNothing);
    });
  });

  group('new-row highlight', () {
    for (final mode in AppThemeMode.values) {
      testWidgets('fresh highlight plays and settles cleanly ($mode)',
          (tester) async {
        await pump(
          tester,
          transaction: _tx(),
          mode: mode,
          highlight:
              TransactionHighlight(id: 1, at: DateTime.now()),
        );

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Nasi Padang'), findsOneWidget);
      });
    }

    testWidgets('a stale highlight for the row is ignored', (tester) async {
      await pump(
        tester,
        transaction: _tx(),
        highlight: TransactionHighlight(
          id: 1,
          at: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
