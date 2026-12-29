import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:rich_together/core/database/daos/item_dao.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/accounts/presentation/providers/balance_provider.dart';
import 'package:rich_together/features/receipt_items/data/receipt_scan_service.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:rich_together/features/receipt_items/presentation/screens/scan_receipt_screen.dart';
import 'package:rich_together/features/receipt_items/presentation/widgets/scan_receipt_entry_button.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _consentKey = 'receipt_scan_consent_provider';
const _label = 'Google Gemini';
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1]);

Map<String, dynamic> _statusOk({int left = 42}) => {
  'success': true,
  'provider_label': _label,
  'scans_left': left,
  'failed_left': 20,
  'available': true,
  'resets_at': '2026-12-31T17:00:00.000Z',
};

Map<String, dynamic> _scanOk() => {
  'success': true,
  'scans_left': 41,
  'data': {
    'store_name': 'Superindo',
    'date': '2026-12-15',
    'currency': 'IDR',
    'total': 28900,
    'title_suggestion': 'Belanja Superindo',
    'items': [
      {
        'raw_text': 'TLR AYM NGR 10S',
        'name': 'Telur',
        'quantity': 1,
        'unit_price': 28900,
        'line_total': 28900,
      },
    ],
  },
};

/// Stands in for the DB reads the scan screen makes (real Drift queries
/// don't complete under the widget tester's fake clock).
class _FakeItemDao extends ItemDao {
  _FakeItemDao(super.db);

  final aliasRequests = <(String, List<String>)>[];

  @override
  Future<List<ItemName>> recentItemNames(
    int profileId, {
    int limit = 200,
  }) async => const [];

  @override
  Future<Map<String, int>> aliasLookup(
    int profileId,
    String storeKey,
    List<String> rawKeys,
  ) async {
    aliasRequests.add((storeKey, rawKeys));
    return {'tlr aym ngr 10s': 7};
  }

  @override
  Future<Map<int, String>> namesByIds(int profileId, List<int> ids) async => {
    7: 'Telur Ayam Negeri 10S',
  };
}

class _FakeTransactionDao extends TransactionDao {
  _FakeTransactionDao(super.db);

  @override
  Future<List<String>> getMostFrequentTitlesByType(
    TransactionType type,
    int limit, {
    int? profileId,
  }) async => const ['Belanja'];
}

void main() {
  setUpAll(() => initializeDateFormatting());

  late AppDatabase db;
  late _FakeItemDao itemDao;
  late List<Map<String, dynamic>> calls;
  late Map<String, List<Map<String, dynamic>>> responses;
  late bool premium;
  late bool flagOn;
  late int gateCalls;
  // What the fake premium gate does: true = user buys premium.
  late bool gateBuys;
  late Future<Uint8List> Function(XFile) prepare;
  XFile? lostPhoto;
  final trans = AppTranslationsEn();

  // Never opened: the fake DAOs override every query the screens make.
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    itemDao = _FakeItemDao(db);
    calls = [];
    responses = {
      'status': [_statusOk()],
      'scan': [_scanOk()],
    };
    premium = true;
    flagOn = true;
    gateCalls = 0;
    gateBuys = false;
    prepare = (_) async => _jpeg;
    lostPhoto = null;
  });
  tearDown(() => db.close());

  int callCount(String action) =>
      calls.where((c) => c['action'] == action).length;

  Future<Map<String, dynamic>> invoke(Map<String, dynamic> body) async {
    calls.add(body);
    final queue = responses[body['action']]!;
    return queue.length > 1 ? queue.removeAt(0) : queue.first;
  }

  Future<void> pump(WidgetTester tester, {bool openScan = true}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationsProvider.overrideWithValue(trans),
          localeProvider.overrideWithValue(const Locale('en')),
          activeProfileIdProvider.overrideWithValue(1),
          cardShadowProvider.overrideWithValue(false),
          showDecimalProvider.overrideWithValue(false),
          defaultCurrencyProvider.overrideWithValue(Currency.idr),
          accountsStreamProvider.overrideWith(
            (ref) => Stream.value(const <Account>[]),
          ),
          categoriesStreamProvider.overrideWith(
            (ref) => Stream.value(const <Category>[]),
          ),
          accountBalanceStreamProvider.overrideWith(
            (ref) => Stream.value(const <int, double>{}),
          ),
          itemDaoProvider.overrideWithValue(itemDao),
          transactionDaoProvider.overrideWithValue(_FakeTransactionDao(db)),
          receiptScanServiceProvider.overrideWithValue(
            ReceiptScanService(invoke: invoke),
          ),
          receiptCameraCaptureProvider.overrideWithValue(
            (_) async => XFile('receipt.jpg'),
          ),
          receiptImagePickerProvider.overrideWithValue(
            (_) async => XFile('receipt.jpg'),
          ),
          receiptImagePreparerProvider.overrideWithValue((f) => prepare(f)),
          receiptLostPhotoProvider.overrideWithValue(() async => lostPhoto),
          premiumStatusProvider.overrideWith((ref) => premium),
          receiptScanFlagProvider.overrideWith((ref) => flagOn),
          scanPremiumGateProvider.overrideWithValue((context, ref) async {
            gateCalls++;
            if (gateBuys) premium = true;
            return gateBuys;
          }),
          scanIdentityProvider.overrideWithValue(
            () async => {'user_id': 'u-1'},
          ),
        ],
        child: MaterialApp(
          home: AppThemeProvider(
            themeMode: AppThemeMode.defaultTheme,
            child: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      key: const Key('open-scan'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<int>(
                          builder: (_) => const ScanReceiptScreen(),
                        ),
                      ),
                      child: const Text('open'),
                    ),
                    ScanReceiptEntryButton(onSaved: (_) {}),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!openScan) return;
    await tester.tap(find.byKey(const Key('open-scan')));
    await tester.pumpAndSettle();
  }

  group('consent sheet', () {
    testWidgets('shown first time and stores the label on accept', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester);

      expect(find.text(trans.scanConsentSentTo(_label)), findsOneWidget);
      await tester.tap(find.byKey(const Key('scan-consent-accept')));
      await tester.pumpAndSettle();

      expect(find.text(trans.scanConsentSentTo(_label)), findsNothing);
      expect(find.text(trans.scanScansLeft(42, 60)), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(_consentKey), _label);
    });

    testWidgets('shown again when provider label changes', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: 'DeepSeek'});
      await pump(tester);

      expect(find.text(trans.scanConsentSentTo(_label)), findsOneWidget);
    });

    testWidgets('not shown when label is the same', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      await pump(tester);

      expect(find.text(trans.scanConsentSentTo(_label)), findsNothing);
      expect(find.text(trans.scanScansLeft(42, 60)), findsOneWidget);
    });

    testWidgets('declining closes the scan screen without scanning', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester);

      await tester.tap(find.byKey(const Key('scan-consent-decline')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('open-scan')), findsOneWidget);
      expect(callCount('scan'), 0);
    });
  });

  group('limit reached', () {
    String resetText() => DateFormat.yMMMd('en').format(DateTime(2027, 1, 1));

    testWidgets('LimitReached shows reset date and no scan call made after', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      responses['scan'] = [
        {
          'success': false,
          'error': 'limit_reached',
          'resets_at': '2026-12-31T17:00:00.000Z',
        },
      ];
      await pump(tester);

      await tester.tap(find.byKey(const Key('scan-gallery')));
      await tester.pumpAndSettle();

      expect(find.text(trans.scanErrorLimitReached(resetText())), findsOneWidget);
      expect(find.byKey(const Key('scan-retry')), findsNothing);
      expect(find.byKey(const Key('scan-gallery')), findsNothing);
      expect(find.byKey(const Key('scan-camera')), findsNothing);
      expect(callCount('scan'), 1);
    });

    testWidgets(
      'status with no scans left shows reset date and makes no scan call',
      (tester) async {
        SharedPreferences.setMockInitialValues({_consentKey: _label});
        responses['status'] = [
          {..._statusOk(left: 0), 'available': false},
        ];
        await pump(tester);

        expect(
          find.text(trans.scanErrorLimitReached(resetText())),
          findsOneWidget,
        );
        expect(find.byKey(const Key('scan-gallery')), findsNothing);
        expect(callCount('scan'), 0);
      },
    );
  });

  testWidgets('scan applies remembered aliases and opens review', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({_consentKey: _label});
    await pump(tester);

    await tester.tap(find.byKey(const Key('scan-gallery')));
    await tester.pumpAndSettle();

    expect(callCount('scan'), 1);
    expect(calls.last['image'], isNotEmpty);
    expect(calls.last['currency_hint'], 'IDR');
    expect(calls.last['user_id'], 'u-1');
    expect(itemDao.aliasRequests.single.$1, 'superindo');
    expect(find.text(trans.reviewTitle), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Telur Ayam Negeri 10S'),
      200,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('Telur Ayam Negeri 10S'), findsOneWidget);
  });

  testWidgets(
    'offline failure offers retry with the same photo and manual entry',
    (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      responses['scan'] = [
        {'success': false, 'error': 'provider_error'},
        _scanOk(),
      ];
      await pump(tester);

      await tester.tap(find.byKey(const Key('scan-gallery')));
      await tester.pumpAndSettle();
      expect(find.text(trans.scanErrorProvider), findsOneWidget);
      expect(find.byKey(const Key('scan-manual')), findsOneWidget);

      await tester.tap(find.byKey(const Key('scan-retry')));
      await tester.pumpAndSettle();

      expect(callCount('scan'), 2);
      expect(
        calls[calls.length - 1]['image'],
        calls[calls.length - 2]['image'],
      );
      expect(find.text(trans.reviewTitle), findsOneWidget);
    },
  );

  testWidgets('enter manually closes the scan screen', (tester) async {
    SharedPreferences.setMockInitialValues({_consentKey: _label});
    responses['scan'] = [
      {'success': false, 'error': 'unreadable'},
    ];
    await pump(tester);

    await tester.tap(find.byKey(const Key('scan-gallery')));
    await tester.pumpAndSettle();
    expect(find.text(trans.scanErrorUnreadable), findsOneWidget);

    await tester.tap(find.byKey(const Key('scan-manual')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('open-scan')), findsOneWidget);
  });

  group('status reason', () {
    testWidgets('not_premium opens the premium gate, not the limit message', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      responses['status'] = [
        {..._statusOk(left: 0), 'failed_left': 5, 'available': false, 'reason': 'not_premium'},
      ];
      await pump(tester);

      expect(gateCalls, 1);
      expect(find.text(trans.scanErrorNotPremium), findsOneWidget);
      expect(find.byKey(const Key('scan-restore')), findsOneWidget);
      expect(find.textContaining('2027'), findsNothing);
    });

    testWidgets('limit_reached shows the reset date even with both counters at 0',
        (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      responses['status'] = [
        {..._statusOk(left: 0), 'failed_left': 0, 'available': false, 'reason': 'limit_reached'},
      ];
      await pump(tester);

      expect(gateCalls, 0);
      expect(
        find.text(trans.scanErrorLimitReached(DateFormat.yMMMd('en').format(DateTime(2027, 1, 1)))),
        findsOneWidget,
      );
    });

    testWidgets('temporarily_unavailable shows the unavailable message', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      responses['status'] = [
        {..._statusOk(), 'available': false, 'reason': 'temporarily_unavailable'},
      ];
      await pump(tester);

      expect(find.text(trans.scanErrorUnavailable), findsOneWidget);
    });
  });

  testWidgets('cancel while the photo is being prepared never calls scan', (tester) async {
    SharedPreferences.setMockInitialValues({_consentKey: _label});
    final pending = Completer<Uint8List>();
    prepare = (_) => pending.future;
    await pump(tester);

    await tester.tap(find.byKey(const Key('scan-gallery')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const Key('scan-cancel')));
    await tester.pump();
    pending.complete(_jpeg);
    await tester.pumpAndSettle();

    expect(callCount('scan'), 0);
    expect(find.byKey(const Key('scan-gallery')), findsOneWidget);
  });

  group('photo lost when Android closed the app', () {
    testWidgets('is offered again and scanned only when tapped', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      lostPhoto = XFile('lost.jpg');
      final prepared = <String>[];
      prepare = (f) async {
        prepared.add(f.path);
        return _jpeg;
      };
      await pump(tester);
      expect(callCount('scan'), 0);

      await tester.tap(find.byKey(const Key('scan-last-photo')));
      await tester.pumpAndSettle();

      expect(prepared, ['lost.jpg']);
      expect(callCount('scan'), 1);
      expect(find.text(trans.reviewTitle), findsOneWidget);
    });

    testWidgets('no button when there is none', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      await pump(tester);
      expect(find.byKey(const Key('scan-last-photo')), findsNothing);
    });
  });

  group('leaving the review', () {
    Future<void> openReview(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      await pump(tester);
      await tester.tap(find.byKey(const Key('scan-gallery')));
      await tester.pumpAndSettle();
    }

    testWidgets('system back asks first; keep editing stays', (tester) async {
      await openReview(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(trans.reviewDiscardTitle), findsOneWidget);

      await tester.tap(find.byKey(const Key('receipt-discard-keep')));
      await tester.pumpAndSettle();
      expect(find.text(trans.reviewTitle), findsOneWidget);
    });

    testWidgets('discard returns to the scan screen', (tester) async {
      await openReview(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('receipt-discard-confirm')));
      await tester.pumpAndSettle();
      expect(find.text(trans.reviewTitle), findsNothing);
      expect(find.byKey(const Key('scan-gallery')), findsOneWidget);
    });
  });

  group('entry button', () {
    testWidgets('hidden for everyone when the flag is off', (tester) async {
      flagOn = false;
      await pump(tester, openScan: false);
      expect(find.text(trans.scanReceiptAction), findsNothing);
    });

    testWidgets('free user sees it and tapping opens the premium gate', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      premium = false;
      await pump(tester, openScan: false);

      expect(find.text(trans.scanReceiptAction), findsOneWidget);
      await tester.tap(find.text(trans.scanReceiptAction));
      await tester.pumpAndSettle();

      expect(gateCalls, 1);
      expect(callCount('status'), 0);
      expect(find.byType(ScanReceiptScreen), findsNothing);
    });

    testWidgets('free user who buys in the gate continues to the scan screen', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      premium = false;
      gateBuys = true;
      await pump(tester, openScan: false);

      await tester.tap(find.text(trans.scanReceiptAction));
      await tester.pumpAndSettle();

      expect(gateCalls, 1);
      expect(find.byType(ScanReceiptScreen), findsOneWidget);
      expect(callCount('status'), 1);
    });

    testWidgets('premium user goes straight to the scan screen', (tester) async {
      SharedPreferences.setMockInitialValues({_consentKey: _label});
      await pump(tester, openScan: false);

      await tester.tap(find.text(trans.scanReceiptAction));
      await tester.pumpAndSettle();

      expect(gateCalls, 0);
      expect(find.byType(ScanReceiptScreen), findsOneWidget);
    });
  });
}
