import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/database/daos/transaction_dao.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/debts/presentation/widgets/debt_purchase_section.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';

const _foodId = 7;

/// Stands in for the title lookups so the widget test never touches SQLite
/// (real Drift queries don't complete under the widget tester's fake clock).
class _FakeTransactionDao extends TransactionDao {
  _FakeTransactionDao(super.db);

  @override
  Future<List<String>> getMostFrequentTitlesByType(
    TransactionType type,
    int limit, {
    int? profileId,
  }) async => ['Nasi Padang'];

  @override
  Future<int?> getMostUsedCategoryForTitle(
    String title,
    TransactionType type, {
    int? profileId,
  }) async => title == 'Nasi Padang' && type == TransactionType.expense
      ? _foodId
      : null;
}

void main() {
  late AppDatabase db;
  final trans = AppTranslationsEn();

  // Never opened: the fake DAO overrides every query the widget makes.
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(
    WidgetTester tester, {
    required TextEditingController controller,
    required ValueChanged<int?> onCategoryChanged,
    bool initiallyExpanded = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transactionDaoProvider.overrideWithValue(_FakeTransactionDao(db)),
          categoriesStreamProvider.overrideWith(
            (ref) => Stream.value(const <Category>[]),
          ),
          activeProfileIdProvider.overrideWithValue(1),
          translationsProvider.overrideWithValue(trans),
          cardShadowProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          home: AppThemeProvider(
            themeMode: AppThemeMode.defaultTheme,
            child: Scaffold(
              body: Column(
                children: [
                  DebtPurchaseSection(
                    titleController: controller,
                    categoryId: null,
                    onCategoryChanged: onCategoryChanged,
                    initiallyExpanded: initiallyExpanded,
                  ),
                  const TextField(key: Key('other-field')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('collapsed by default shows only header', (tester) async {
    await pump(
      tester,
      controller: TextEditingController(),
      onCategoryChanged: (_) {},
    );

    expect(find.text(trans.debtPurchaseSection), findsOneWidget);
    expect(find.text(trans.debtPurchaseTitleHint), findsNothing);
  });

  testWidgets('tap header expands title field', (tester) async {
    await pump(
      tester,
      controller: TextEditingController(),
      onCategoryChanged: (_) {},
    );

    await tester.tap(find.text(trans.debtPurchaseSection));
    await tester.pumpAndSettle();

    expect(find.text(trans.debtPurchaseTitleHint), findsOneWidget);
    expect(find.text(trans.debtPurchaseHelper), findsOneWidget);
  });

  testWidgets('initiallyExpanded true shows field', (tester) async {
    await pump(
      tester,
      controller: TextEditingController(text: 'Nasi Padang'),
      onCategoryChanged: (_) {},
      initiallyExpanded: true,
    );

    expect(find.text(trans.debtPurchaseHelper), findsOneWidget);
  });

  testWidgets('leaving title field auto-selects most used category', (
    tester,
  ) async {
    int? picked;
    await pump(
      tester,
      controller: TextEditingController(),
      onCategoryChanged: (id) => picked = id,
      initiallyExpanded: true,
    );

    await tester.enterText(
      find.widgetWithText(TextField, trans.debtPurchaseTitleHint),
      'Nasi Padang',
    );
    await tester.tap(find.byKey(const Key('other-field')));
    await tester.pumpAndSettle();

    expect(picked, _foodId);
  });

  testWidgets('tapping a frequent title chip fills title and category', (
    tester,
  ) async {
    int? picked;
    final controller = TextEditingController();
    await pump(
      tester,
      controller: controller,
      onCategoryChanged: (id) => picked = id,
      initiallyExpanded: true,
    );

    await tester.tap(find.byKey(const ValueKey('purchase-title-chip-Nasi Padang')));
    await tester.pumpAndSettle();

    expect(controller.text, 'Nasi Padang');
    expect(picked, _foodId);
  });
}
