import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/app_translations.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/localization/translations_id.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:rich_together/features/receipt_items/data/receipt_scan_service.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/item_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/item_detail_screen.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/items_screen.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/receipt_review_screen.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/scan_receipt_screen.dart';
import 'package:rich_together/features/transactions/presentation/screens/transaction_entry_screen.dart';
import 'package:rich_together/features/transactions/presentation/screens/transactions_history_screen.dart';
import 'package:rich_together/firebase_options.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Drives the real scan → review → save → history → Items → price chart flow
/// on a device/simulator against a seeded database. Only the network call
/// (scan-receipt), the photo picker/compressor and the premium/flag checks
/// are faked. As in debt_purchase_flow_test, semantics are off because these
/// flows don't assert on them.
void qaTest(String description, WidgetTesterCallback body) =>
    testWidgets(description, body, semanticsEnabled: false);

const _providerLabel = 'Google Gemini';
const _consentKey = 'receipt_scan_consent_provider';
const _telurRaw = 'TLR AYM NGR 10S';
const _telurName = 'Telur Ayam';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Uint8List photo;

  setUpAll(() async {
    await initializeDateFormatting();
    // Screens log analytics, as in the real app. Start Firebase the way
    // main.dart does, but never send events from QA runs.
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);
    photo = await _receiptPhoto();
  });

  late AppDatabase db;
  late TransactionDao txDao;
  late int profileId;
  late int walletId;
  late int foodId;
  late List<Map<String, dynamic>> scanQueue;
  late List<Map<String, dynamic>> calls;
  const walletStart = 1000000.0;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    txDao = TransactionDao(db);
    // Use the default profile the database creates on first open, as a real
    // install would (a second active profile breaks the active lookup).
    profileId = (await (db.select(
      db.profiles,
    )..where((p) => p.isActive.equals(true))).getSingle()).id;
    walletId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            profileId: profileId,
            name: 'Wallet QA',
            type: AccountType.cash,
            currency: Currency.idr,
            initialBalance: const Value(walletStart),
            isActive: const Value(true),
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
        );
    foodId = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            profileId: Value(profileId),
            name: 'Groceries QA',
            type: CategoryType.expense,
            icon: '🛒',
          ),
        );
    scanQueue = [];
    calls = [];
    // Consent is stored in the app's real SharedPreferences: start clean.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_consentKey);
  });

  tearDown(() async => db.close());

  // ---------------------------------------------------------------------------
  // Fakes
  // ---------------------------------------------------------------------------

  /// The first receipt is dated two days ago (same month, so the history
  /// screen's current-month view shows it); the second is today.
  DateTime firstReceiptDate() {
    final now = DateTime.now();
    return now.day > 2 ? now.subtract(const Duration(days: 2)) : now;
  }

  Map<String, dynamic> scanBody(DateTime date, double telurPrice) => {
    'success': true,
    'scans_left': 41,
    'data': {
      'store_name': 'Superindo',
      'date': DateFormat('yyyy-MM-dd').format(date),
      'currency': 'IDR',
      'total': telurPrice + 36500 + 34000,
      'title_suggestion': 'Belanja Superindo',
      'category': {'existing_id': foodId},
      'items': [
        {
          'raw_text': _telurRaw,
          'name': _telurName,
          'quantity': 1,
          'unit_price': telurPrice,
          'line_total': telurPrice,
        },
        {
          'raw_text': 'MNYK GRG 2L',
          'name': 'Minyak Goreng 2L',
          'quantity': 1,
          'unit_price': 36500,
          'line_total': 36500,
        },
        {
          'raw_text': 'GULA PSR 1KG',
          'name': 'Gula Pasir 1kg',
          'quantity': 2,
          'unit_price': 17000,
          'line_total': 34000,
        },
      ],
    },
  };

  Future<Map<String, dynamic>> invoke(Map<String, dynamic> body) async {
    calls.add(body);
    if (body['action'] == 'status') {
      return {
        'success': true,
        'provider_label': _providerLabel,
        'scans_left': 42,
        'failed_left': 20,
        'available': true,
        'resets_at': '2026-12-31T17:00:00.000Z',
      };
    }
    return scanQueue.removeAt(0);
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<void> settle(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> host(
    WidgetTester tester, {
    AppTranslations? trans,
    String lang = 'en',
    AppThemeMode theme = AppThemeMode.defaultTheme,
    required Widget Function(BuildContext) home,
  }) async {
    await tester.pumpWidget(
      // A fresh key each time, so a new host never inherits the previous
      // host's navigation stack.
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(db),
          translationsProvider.overrideWithValue(trans ?? AppTranslationsEn()),
          localeProvider.overrideWithValue(Locale(lang)),
          receiptScanServiceProvider.overrideWithValue(
            ReceiptScanService(invoke: invoke),
          ),
          receiptImagePickerProvider.overrideWithValue(
            (_) async => XFile.fromData(photo, name: 'receipt.png'),
          ),
          receiptImagePreparerProvider.overrideWithValue((_) async => photo),
          scanIdentityProvider.overrideWithValue(
            () async => {'user_id': 'qa-user'},
          ),
          premiumStatusProvider.overrideWith((ref) => true),
          receiptScanFlagProvider.overrideWith((ref) => true),
          scanPremiumGateProvider.overrideWithValue(
            (_, _) async => fail('premium gate must not open for premium'),
          ),
          itemsPremiumGateProvider.overrideWithValue(
            (_, _) async => fail('premium gate must not open for premium'),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) =>
              AppThemeProvider(themeMode: theme, child: child!),
          home: Builder(builder: home),
        ),
      ),
    );
    await settle(tester);
  }

  /// Hosts [screen] behind an "open-screen" button and opens it.
  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    AppTranslations? trans,
    String lang = 'en',
    AppThemeMode theme = AppThemeMode.defaultTheme,
  }) async {
    await host(
      tester,
      trans: trans,
      lang: lang,
      theme: theme,
      home: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => screen)),
            child: const Text('open-screen'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-screen'));
    await settle(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester, 4);
    await tester.tap(finder);
    await settle(tester);
  }

  /// New expense screen → "Scan receipt". The screen opens its amount
  /// calculator on arrival, which is dismissed first, as a user would.
  Future<void> openScanFromNewExpense(WidgetTester tester) async {
    await open(tester, const TransactionEntryScreen());
    final cancel = find.text('Cancel');
    if (cancel.evaluate().isNotEmpty) await tapVisible(tester, cancel.last);
    await tapVisible(tester, find.byKey(const Key('entry-scan-receipt')));
  }

  /// From the scan screen: accept consent if asked, pick the "photo" and
  /// land on the review screen.
  Future<void> scanToReview(WidgetTester tester) async {
    final accept = find.byKey(const Key('scan-consent-accept'));
    if (accept.evaluate().isNotEmpty) {
      await tapVisible(tester, accept);
    }
    await tapVisible(tester, find.byKey(const Key('scan-gallery')));
    expect(find.byType(ReceiptReviewScreen), findsOneWidget);
  }

  /// On the review screen: choose "Wallet QA" and save.
  Future<void> chooseWalletAndSave(
    WidgetTester tester,
    AppTranslations t,
  ) async {
    await tapVisible(tester, find.byKey(const Key('receipt-wallet')));
    await tester.tap(find.text('Wallet QA').last);
    await settle(tester);
    await tapVisible(
      tester,
      find.descendant(
        of: find.byKey(const Key('receipt-save')),
        matching: find.text(t.reviewSave),
      ),
    );
    await settle(tester);
  }

  Future<List<Transaction>> expenses() =>
      (db.select(db.transactions)
            ..where((t) => t.accountId.equals(walletId))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();

  Future<int> itemIdOf(String name) async => (await (db.select(
    db.itemNames,
  )..where((n) => n.name.equals(name))).getSingle()).id;

  int chartSpots(WidgetTester tester) => tester
      .widget<LineChart>(find.byType(LineChart))
      .data
      .lineBarsData
      .first
      .spots
      .length;

  Future<void> screenshot(WidgetTester tester, Type screen, String name) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(screen),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('${Directory.systemTemp.path}/receipt_ui');
    await dir.create(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    // ignore: avoid_print
    print('SCREENSHOT ${dir.path}/$name.png');
  }

  // The host platform turns on accessibility once the first frame is up, which
  // trips flutter_test's end-of-test SemanticsHandle check exactly once. Let a
  // no-assertion test absorb it so real cases report cleanly.
  testWidgets('0. warm-up (absorbs platform semantics handle)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  // ---------------------------------------------------------------------------
  // End-to-end flow
  // ---------------------------------------------------------------------------

  qaTest('1. scan → review → save → history shows Items (3) → Items search '
      '→ chart 1 point → second scan → chart 2 points with a rise', (
    tester,
  ) async {
    final t = AppTranslationsEn();
    final d1 = firstReceiptDate();
    scanQueue = [scanBody(d1, 28900), scanBody(DateTime.now(), 31500)];

    // --- First scan from the new-expense screen ---------------------------
    await openScanFromNewExpense(tester);
    expect(find.byType(ScanReceiptScreen), findsOneWidget);
    expect(
      find.text(t.scanConsentSentTo(_providerLabel)),
      findsOneWidget,
      reason: 'first scan asks for consent',
    );
    await scanToReview(tester);
    expect(find.text(t.reviewItemsHeader(3).toUpperCase()), findsOneWidget);
    expect(find.text('Groceries QA'), findsOneWidget);
    await chooseWalletAndSave(tester, t);

    // Save pops review, scan and the entry screen back to the host.
    expect(find.byType(ReceiptReviewScreen), findsNothing);
    expect(find.byType(TransactionEntryScreen), findsNothing);
    final first = (await expenses()).single;
    expect(first.type, TransactionType.expense);
    expect(first.amount, 99400);
    expect(first.categoryId, foodId);
    expect(first.title, 'Belanja Superindo');
    expect(await txDao.calculateAccountBalance(walletId), walletStart - 99400);
    final scanCall = calls.singleWhere((c) => c['action'] == 'scan');
    expect(scanCall['user_id'], 'qa-user');
    expect(scanCall['currency_hint'], 'IDR');

    // --- History: the transaction is listed and shows its 3 items ---------
    await host(tester, home: (_) => const TransactionsHistoryScreen());
    final row = find.text('Belanja Superindo');
    expect(row, findsWidgets);
    await tapVisible(tester, row.first);
    expect(find.byType(TransactionEntryScreen), findsOneWidget);
    await tester.ensureVisible(find.text(t.reviewItemsHeader(3)));
    await settle(tester, 4);
    expect(find.text(t.reviewItemsHeader(3)), findsOneWidget);
    expect(find.text(_telurName), findsOneWidget);
    // Leave without saving (the screen's close button has no back tooltip).
    Navigator.of(tester.element(find.byType(TransactionEntryScreen))).pop();
    await settle(tester);

    // --- Items → search "telur" → detail chart with one point -------------
    await tapVisible(tester, find.byKey(const Key('items-entry')));
    expect(find.byType(ItemsScreen), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('items-search')),
        matching: find.byType(TextField),
      ),
      'telur',
    );
    await settle(tester);
    final telurId = await itemIdOf(_telurName);
    expect(find.byKey(Key('item-row-$telurId')), findsOneWidget);
    expect(find.text('Minyak Goreng 2L'), findsNothing);
    await tapVisible(tester, find.byKey(Key('item-row-$telurId')));
    expect(find.byType(ItemDetailScreen), findsOneWidget);
    expect(chartSpots(tester), 1);

    // --- Second receipt, Telur now costs more -----------------------------
    await openScanFromNewExpense(tester);
    await scanToReview(tester);
    expect(
      find.text(t.scanConsentSentTo(_providerLabel)),
      findsNothing,
      reason: 'consent is remembered',
    );
    // The alias saved by the first receipt maps the raw line to the same item.
    expect(find.text(_telurName), findsOneWidget);
    await chooseWalletAndSave(tester, t);
    expect((await expenses()), hasLength(2));
    expect(
      await txDao.calculateAccountBalance(walletId),
      walletStart - 99400 - 102000,
    );
    expect(await itemIdOf(_telurName), telurId, reason: 'no duplicate item');

    await open(tester, ItemDetailScreen(itemId: telurId));
    expect(chartSpots(tester), 2);
    expect(find.text('+9%'), findsOneWidget); // 28.900 → 31.500
    expect(tester.takeException(), isNull);
  });

  // ---------------------------------------------------------------------------
  // Themes × languages: review screen and item detail render without
  // overflow; screenshots for review
  // ---------------------------------------------------------------------------

  for (final theme in AppThemeMode.values) {
    for (final lang in ['en', 'id']) {
      qaTest('2. review + item detail render in ${theme.name} / $lang', (
        tester,
      ) async {
        final AppTranslations t = lang == 'id'
            ? AppTranslationsId()
            : AppTranslationsEn();
        scanQueue = [
          scanBody(firstReceiptDate(), 28900),
          scanBody(DateTime.now(), 31500),
        ];
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_consentKey, _providerLabel);

        for (var i = 0; i < 2; i++) {
          await open(
            tester,
            const ScanReceiptScreen(),
            trans: t,
            lang: lang,
            theme: theme,
          );
          await scanToReview(tester);
          expect(tester.takeException(), isNull);
          if (i == 0) {
            await screenshot(
              tester,
              ReceiptReviewScreen,
              'review_${theme.name}_$lang',
            );
          }
          await chooseWalletAndSave(tester, t);
        }
        expect(await expenses(), hasLength(2));

        await open(
          tester,
          ItemDetailScreen(itemId: await itemIdOf(_telurName)),
          trans: t,
          lang: lang,
          theme: theme,
        );
        expect(tester.takeException(), isNull);
        expect(chartSpots(tester), 2);
        expect(find.text('+9%'), findsOneWidget);
        await screenshot(
          tester,
          ItemDetailScreen,
          'item_detail_${theme.name}_$lang',
        );
      });
    }
  }
}

/// A small receipt-looking PNG so the review/scan screens show a real image.
Future<Uint8List> _receiptPhoto() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 120, 200),
    Paint()..color = const Color(0xFFF5F1E8),
  );
  final ink = Paint()..color = const Color(0xFF555555);
  for (var y = 20.0; y < 190; y += 18) {
    canvas.drawRect(Rect.fromLTWH(12, y, y % 36 == 2 ? 70 : 96, 6), ink);
  }
  final image = await recorder.endRecording().toImage(120, 200);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
