import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:rich_together/features/accounts/presentation/providers/balance_provider.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/reports/presentation/providers/report_details_providers.dart';
import 'package:rich_together/features/transactions/presentation/providers/search_provider.dart';
import 'package:rich_together/features/transactions/presentation/screens/transactions_history_screen.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';

import '../receipt_items/presentation/item_test_helpers.dart';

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

final _theme = ThemeData(
  fontFamily: 'Roboto',
  textTheme: const TextTheme(
    displaySmall: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
  ),
);

Future<void> _frames(WidgetTester tester, {int count = 8}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 100));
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
    dao = FakeItemDao(db, names: const [], history: const {});
  });

  tearDown(() => db.close());

  Future<void> pumpHistory(
    WidgetTester tester,
    AppTranslations trans,
    String lang,
    AppThemeMode mode,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpItemApp(
      tester,
      dao: dao,
      trans: trans,
      locale: lang,
      theme: mode,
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
    await _frames(tester);
  }

  for (final entry in {
    'en': AppTranslationsEn() as AppTranslations,
    'id': AppTranslationsId() as AppTranslations,
  }.entries) {
    for (final mode in AppThemeMode.values) {
      testWidgets(
        'changing month animates the label and list without errors '
        '(${entry.key}, $mode)',
        (tester) async {
          await pumpHistory(tester, entry.value, entry.key, mode);

          final now = DateTime.now();
          final thisMonth = DateFormat('MMMM yyyy').format(now);
          final prevMonth =
              DateFormat('MMMM yyyy').format(DateTime(now.year, now.month - 1, 1));
          expect(find.text(thisMonth), findsOneWidget);

          await tester.tap(find.byIcon(Icons.chevron_left));
          await _frames(tester);

          expect(tester.takeException(), isNull);
          expect(find.text(prevMonth), findsOneWidget);
          expect(find.text(thisMonth), findsNothing);

          // And back again, the other direction.
          await tester.tap(find.byIcon(Icons.chevron_right));
          await _frames(tester);

          expect(tester.takeException(), isNull);
          expect(find.text(thisMonth), findsOneWidget);
        },
      );
    }
  }

  testWidgets('the filter panel expands and collapses smoothly',
      (tester) async {
    final trans = AppTranslationsEn();
    await pumpHistory(tester, trans, 'en', AppThemeMode.defaultTheme);

    expect(find.text(trans.filterAll), findsNothing);

    await tester.tap(find.text('Filter'));
    await _frames(tester);
    expect(find.text(trans.filterAll), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Filter'));
    await _frames(tester);
    expect(find.text(trans.filterAll), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
