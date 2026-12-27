import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:rich_together/features/receipt_items/data/receipt_scan_service.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/receipt_review_screen.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/scan_receipt_screen.dart';
import 'package:rich_together/features/transactions/presentation/screens/transaction_entry_screen.dart';
import 'package:rich_together/firebase_options.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Receipt-scan edge cases on a device/simulator. The image compressor, photo
/// files and database are real; the AI reply, picker and premium are faked.
void qaTest(String description, WidgetTesterCallback body) =>
    testWidgets(description, body, semanticsEnabled: false);

const _label = 'QA Provider';
final _t = AppTranslationsEn();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late int profileId;
  late int foodId;
  late File picked;
  late List<Object> replies; // Map = server reply, Exception = thrown
  late List<Map<String, dynamic>> scans;
  late Directory tmp;

  setUpAll(() async {
    await initializeDateFormatting();
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);
    tmp = await Directory.systemTemp.createTemp('receipt_edge_');
  });
  tearDownAll(() => tmp.delete(recursive: true));

  Future<File> image(String name, int w, int h) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFF5F1E8), BlendMode.src);
    final ink = Paint()..color = const Color(0xFF444444);
    for (var y = 20.0; y < h; y += 40) {
      canvas.drawRect(Rect.fromLTWH(20, y, w * 0.7, 12), ink);
    }
    final img = await recorder.endRecording().toImage(w, h);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('${tmp.path}/$name');
    await f.writeAsBytes(data!.buffer.asUint8List());
    return f;
  }

  Future<int> wallet(String name, Currency currency) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          profileId: profileId,
          name: name,
          type: AccountType.cash,
          currency: currency,
          initialBalance: const Value(1000000),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    profileId = (await (db.select(
      db.profiles,
    )..where((p) => p.isActive.equals(true))).getSingle()).id;
    await wallet('Wallet QA', Currency.idr);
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
    picked = await image('small.png', 400, 700);
    replies = [];
    scans = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('receipt_scan_consent_provider', _label);
    await prefs.setBool('receipt_scan_save_photo_default', false);
  });
  tearDown(() => db.close());

  String iso(DateTime d) => d.toIso8601String().substring(0, 10);

  Map<String, dynamic> item(String name, num qty, num unit, num line) => {
    'raw_text': name.toUpperCase(),
    'name': name,
    'quantity': qty,
    'unit_price': unit,
    'line_total': line,
  };

  Map<String, dynamic> reply({
    String? date,
    String currency = 'IDR',
    num? total = 33000,
    bool category = true,
    List<Map<String, dynamic>>? items,
  }) => {
    'success': true,
    'scans_left': 41,
    'data': {
      'store_name': 'Superindo',
      'date': date ?? iso(DateTime.now()),
      'currency': currency,
      'total': total,
      'title_suggestion': 'Belanja QA',
      if (category) 'category': {'existing_id': foodId},
      'items': items ?? [item('Susu UHT', 2, 18500, 33000)],
    },
  };

  Future<Map<String, dynamic>> invoke(Map<String, dynamic> body) async {
    if (body['action'] == 'status') {
      return {
        'success': true,
        'provider_label': _label,
        'scans_left': 42,
        'failed_left': 20,
        'available': true,
      };
    }
    scans.add(body);
    final next = replies.removeAt(0);
    if (next is Exception) throw next;
    return next as Map<String, dynamic>;
  }

  Future<void> settle(WidgetTester tester, [int frames = 10]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
    await settle(tester, 5);
  }

  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(db),
          translationsProvider.overrideWithValue(_t),
          localeProvider.overrideWithValue(const Locale('en')),
          receiptScanServiceProvider.overrideWithValue(
            ReceiptScanService(invoke: invoke),
          ),
          receiptImagePickerProvider.overrideWithValue(
            (_) async => XFile(picked.path),
          ),
          scanIdentityProvider.overrideWithValue(
            () async => {'user_id': 'qa-user'},
          ),
          premiumStatusProvider.overrideWith((ref) => true),
          receiptScanFlagProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          builder: (context, child) => AppThemeProvider(
            themeMode: AppThemeMode.defaultTheme,
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => screen)),
                  child: const Text('open-screen'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('open-screen'));
    await settle(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester, 4);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> pick(WidgetTester tester) async {
    await open(tester, const ScanReceiptScreen());
    await until(tester, find.byKey(const Key('scan-gallery')));
    await tapVisible(tester, find.byKey(const Key('scan-gallery')));
  }

  Future<void> toReview(WidgetTester tester) async {
    await pick(tester);
    await until(tester, find.byType(ReceiptReviewScreen));
  }

  Future<void> chooseWallet(WidgetTester tester) async {
    await tapVisible(tester, find.byKey(const Key('receipt-wallet')));
    await tester.tap(find.text('Wallet QA').last);
    await settle(tester);
  }

  bool saveBlocked(WidgetTester tester) => tester
      .widget<IgnorePointer>(find.byKey(const Key('receipt-save')))
      .ignoring;

  Future<void> save(WidgetTester tester) async {
    expect(saveBlocked(tester), isFalse);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('receipt-save')),
        matching: find.text(_t.reviewSave),
      ),
    );
    await settle(tester, 20);
    expect(find.byType(ReceiptReviewScreen), findsNothing);
  }

  testWidgets('0. warm-up (absorbs platform semantics handle)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  // -------------------------------------------------------------------------
  // Real image compression
  // -------------------------------------------------------------------------

  for (final (name, w, h) in [
    ('a 12 MP landscape photo', 4032, 3024),
    ('a very long receipt', 1000, 6000),
    ('a small photo', 400, 700),
  ]) {
    qaTest('image: $name is sent as a JPEG the server accepts', (tester) async {
      picked = await image('photo.png', w, h);
      replies = [reply()];
      await toReview(tester);

      final b64 = scans.single['image'] as String;
      final jpeg = base64Decode(b64);
      expect(b64.startsWith('/9j/'), isTrue);
      expect(jpeg.length, lessThanOrEqualTo(1536 * 1024));
      final decoded = await decodeImageFromList(Uint8List.fromList(jpeg));
      debugPrint(
        'IMAGE $name ${w}x$h -> ${decoded.width}x${decoded.height}, ${jpeg.length} bytes',
      );
      expect(decoded.width, lessThanOrEqualTo(1600));
      expect(decoded.height, lessThanOrEqualTo(1600));
      expect(decoded.width / decoded.height, closeTo(w / h, 0.02));
    });
  }

  qaTest('image: a damaged file shows a message and spends no scan', (
    tester,
  ) async {
    picked = File('${tmp.path}/broken.jpg');
    await picked.writeAsString('this is not an image');
    await pick(tester);
    await until(tester, find.text(_t.scanErrorImage));
    expect(scans, isEmpty);
  });

  // -------------------------------------------------------------------------
  // Failures
  // -------------------------------------------------------------------------

  qaTest('offline, then retry succeeds with the same photo', (tester) async {
    replies = [const SocketException('offline'), reply()];
    await pick(tester);
    await until(tester, find.text(_t.scanErrorOffline));
    await tapVisible(tester, find.byKey(const Key('scan-retry')));
    await until(tester, find.byType(ReceiptReviewScreen));
    expect(scans, hasLength(2));
    expect(scans[0]['image'], scans[1]['image']);
  });

  for (final (code, message) in [
    ('unreadable', _t.scanErrorUnreadable),
    ('provider_error', _t.scanErrorProvider),
    ('rate_limited', _t.scanErrorRateLimited),
    ('temporarily_unavailable', _t.scanErrorUnavailable),
    ('not_premium', _t.scanErrorNotPremium),
    ('image_too_large', _t.scanErrorBadRequest),
  ]) {
    qaTest('server error $code shows its message and saves nothing', (
      tester,
    ) async {
      replies = [
        {'success': false, 'error': code},
      ];
      await pick(tester);
      await until(tester, find.text(message));
      expect(await db.select(db.transactions).get(), isEmpty);
    });
  }

  // -------------------------------------------------------------------------
  // Review and save
  // -------------------------------------------------------------------------

  qaTest('a discounted item saves the price actually paid', (tester) async {
    replies = [reply()];
    await toReview(tester);
    await chooseWallet(tester);
    await save(tester);
    final line = (await db.select(db.transactionItems).get()).single;
    expect(line.unitPrice, 16500);
    expect(line.lineTotal, 33000);
    expect((await db.select(db.transactions).get()).single.amount, 33000);
  });

  qaTest('a misread year warns, and the date can be corrected', (tester) async {
    replies = [reply(date: '2062-12-15')];
    await toReview(tester);
    expect(find.byKey(const Key('receipt-date-unusual')), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('receipt-date')));
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(find.byKey(const Key('receipt-date-unusual')), findsNothing);
    await chooseWallet(tester);
    await save(tester);
    final tx = (await db.select(db.transactions).get()).single;
    expect(iso(tx.date), iso(DateTime.now()));
  });

  qaTest('a receipt in another currency cannot be saved to an IDR wallet', (
    tester,
  ) async {
    replies = [
      reply(currency: 'SGD', total: 6.9, items: [item('Kopi', 2, 3.45, 6.9)]),
    ];
    await toReview(tester);
    expect(find.byKey(const Key('receipt-create-wallet')), findsOneWidget);
    expect(saveBlocked(tester), isTrue);
  });

  qaTest('a receipt with no category cannot be saved', (tester) async {
    replies = [reply(category: false)];
    await toReview(tester);
    await chooseWallet(tester);
    expect(saveBlocked(tester), isTrue);
  });

  qaTest('items that do not add up show a warning but can be saved', (
    tester,
  ) async {
    replies = [reply(total: 40000)];
    await toReview(tester);
    expect(find.byKey(const Key('receipt-mismatch')), findsOneWidget);
    await chooseWallet(tester);
    await save(tester);
    expect((await db.select(db.transactions).get()).single.amount, 40000);
  });

  qaTest('a 60-line receipt renders and saves every line', (tester) async {
    replies = [
      reply(
        total: 60000,
        items: [for (var i = 1; i <= 60; i++) item('Barang $i', 1, 1000, 1000)],
      ),
    ];
    await toReview(tester);
    expect(find.byKey(const Key('receipt-mismatch')), findsNothing);
    await chooseWallet(tester);
    await save(tester);
    expect(await db.select(db.transactionItems).get(), hasLength(60));
    expect(tester.takeException(), isNull);
  });

  qaTest('going back asks first, and discarding saves nothing', (tester) async {
    replies = [reply()];
    await toReview(tester);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await settle(tester);
    await tester.tap(find.byKey(const Key('receipt-discard-keep')));
    await settle(tester);
    expect(find.byType(ReceiptReviewScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await settle(tester);
    await tester.tap(find.byKey(const Key('receipt-discard-confirm')));
    await settle(tester);
    expect(find.byType(ReceiptReviewScreen), findsNothing);
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  qaTest('a kept photo is stored, shown, and removed with its transaction', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('receipt_scan_save_photo_default', true);
    replies = [reply()];
    await toReview(tester);
    await chooseWallet(tester);
    await save(tester);

    final tx = (await db.select(db.transactions).get()).single;
    final docs = await getApplicationDocumentsDirectory();
    final file = File('${docs.path}/${tx.receiptPhotoPath}');
    expect(await file.exists(), isTrue);

    await open(tester, TransactionEntryScreen(transactionId: tx.id));
    await until(tester, find.byKey(const Key('receipt-photo-thumb')));
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester, 20);

    expect(await db.select(db.transactions).get(), isEmpty);
    expect(await db.select(db.transactionItems).get(), isEmpty);
    expect(await file.exists(), isFalse);
  });
}
