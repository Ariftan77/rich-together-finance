import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:rich_together/features/accounts/presentation/providers/balance_provider.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/items_screen.dart';
import 'package:rich_together/features/reports/presentation/providers/report_details_providers.dart';
import 'package:rich_together/features/transactions/presentation/providers/search_provider.dart';
import 'package:rich_together/features/transactions/presentation/screens/transactions_history_screen.dart';

import '../receipt_items/presentation/item_test_helpers.dart';

/// Loads the SDK's Roboto so text has real glyph widths (the default test
/// font draws every glyph 1em wide, which says nothing about truncation).
Future<void> _loadRoboto() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final f in [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]) {
    final file = File('$dir/$f');
    if (file.existsSync()) {
      loader.addFont(
        Future.value(ByteData.view(file.readAsBytesSync().buffer)),
      );
    }
  }
  await loader.load();
}

// Mirrors the app's displaySmall (Inter 24 bold) with a real font.
final _theme = ThemeData(
  fontFamily: 'Roboto',
  textTheme: const TextTheme(
    displaySmall: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
  ),
);

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting();
    await _loadRoboto();
  });

  late AppDatabase db;
  late FakeItemDao dao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = FakeItemDao(
      db,
      names: [itemName(1, 'Telur Ayam')],
      history: {
        1: [point(DateTime(2026, 12, 1), 28900)],
      },
    );
  });

  tearDown(() => db.close());

  Future<void> pumpHistory(
    WidgetTester tester,
    AppTranslations trans,
    String lang,
  ) async {
    tester.view.physicalSize = const Size(360, 690);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItemApp(
      tester,
      dao: dao,
      trans: trans,
      locale: lang,
      themeData: _theme,
      settle: false,
      child: const TransactionsHistoryScreen(),
      overrides: [
        receiptScanFlagProvider.overrideWith((ref) => true),
        premiumStatusProvider.overrideWithValue(false),
        itemsPremiumGateProvider.overrideWithValue((_, _) async => false),
        convertedFilteredTransactionsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        latestTransactionDateProvider.overrideWith((ref) => Stream.value(null)),
        reportMonthlySummaryProvider.overrideWith(
          (ref, month) async =>
              ReportMonthlySummary(income: 0, expense: 0, daysInMonth: 31),
        ),
        accountsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        categoriesStreamProvider.overrideWith((ref) => Stream.value(const [])),
        accountBalanceProvider.overrideWith((ref) => const {}),
      ],
    );
    // The screen has a looping empty-state animation, so pump frames
    // instead of settling.
    await _frames(tester);
  }

  void expectTitleInFull(WidgetTester tester, String title) {
    expect(tester.takeException(), isNull);
    final paragraph = tester.renderObject<RenderParagraph>(find.text(title));
    expect(paragraph.didExceedMaxLines, isFalse);
    // One line, as wide as the text wants: nothing wrapped or clipped.
    expect(
      paragraph.size.width,
      greaterThanOrEqualTo(
        paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5,
      ),
    );
    expect(
      paragraph.size.height,
      lessThan(paragraph.text.style!.fontSize! * 2),
    );
  }

  for (final (lang, trans) in [
    ('en', AppTranslationsEn()),
    ('id', AppTranslationsId()),
  ]) {
    testWidgets(
      'history title renders in full and Items opens ItemsScreen ($lang, 360dp)',
      (tester) async {
        await pumpHistory(tester, trans, lang);

        expectTitleInFull(tester, trans.navTransactions);
        final entry = find.byKey(const Key('items-entry'));
        expect(entry, findsOneWidget);
        expect(
          find.descendant(of: entry, matching: find.text(trans.itemsTitle)),
          findsOneWidget,
        );

        // Not premium, but items exist: opens without the gate.
        await tester.tap(entry);
        await _frames(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(ItemsScreen), findsOneWidget);
      },
    );
  }
}
