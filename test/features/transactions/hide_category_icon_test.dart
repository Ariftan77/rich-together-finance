import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rich_together/core/database/database.dart';
import 'package:rich_together/core/localization/translations_en.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/core/providers/database_providers.dart';
import 'package:rich_together/core/providers/locale_provider.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/features/dashboard/presentation/widgets/recent_transactions_widget.dart';
import 'package:rich_together/features/transactions/presentation/widgets/transaction_list_item.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:rich_together/shared/widgets/category_icon_widget.dart';
import 'package:rich_together/shared/widgets/glass_card.dart';

final _food = Category(
  id: 7,
  profileId: 1,
  name: 'Food',
  type: CategoryType.expense,
  icon: '🍜',
  isSystem: false,
  sortOrder: 0,
  isSynced: false,
);

final _lunch = Transaction(
  id: 1,
  profileId: 1,
  accountId: 1,
  categoryId: _food.id,
  type: TransactionType.expense,
  amount: 25000,
  date: DateTime(2026, 12, 15, 12, 30),
  title: 'Nasi Padang',
  createdAt: DateTime(2026, 12, 15, 12, 30),
  isSynced: false,
);

void main() {
  final trans = AppTranslationsEn();

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('id');
  });

  Future<void> pump(
    WidgetTester tester, {
    required bool hideCategoryIcon,
    required Widget child,
    AppThemeMode themeMode = AppThemeMode.defaultTheme,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hideCategoryIconProvider.overrideWithValue(hideCategoryIcon),
          showDecimalProvider.overrideWithValue(false),
          translationsProvider.overrideWithValue(trans),
          localeProvider.overrideWithValue(const Locale('en')),
          cardShadowProvider.overrideWithValue(false),
          accountsStreamProvider.overrideWith(
            (ref) => Stream.value(const <Account>[]),
          ),
          categoriesStreamProvider.overrideWith((ref) => Stream.value([_food])),
        ],
        child: MaterialApp(
          home: AppThemeProvider(
            themeMode: themeMode,
            child: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('TransactionListItem', () {
    Widget item() => TransactionListItem(transaction: _lunch, category: _food);

    testWidgets(
      'given setting off, when rendered, then shows the category icon',
      (tester) async {
        await pump(tester, hideCategoryIcon: false, child: item());

        expect(find.byType(CategoryIconWidget), findsOneWidget);
      },
    );

    testWidgets(
      'given setting on, when rendered, then hides the icon but keeps title and category name',
      (tester) async {
        await pump(tester, hideCategoryIcon: true, child: item());

        expect(find.byType(CategoryIconWidget), findsNothing);
        expect(find.text('Nasi Padang'), findsOneWidget);
        expect(find.textContaining('Food'), findsOneWidget);
      },
    );

    testWidgets(
      'given setting on, when rendered, then the row is shorter than with the icon',
      (tester) async {
        await pump(tester, hideCategoryIcon: false, child: item());
        final withIcon = tester.getSize(find.byType(GlassCard)).height;

        await pump(tester, hideCategoryIcon: true, child: item());
        final compact = tester.getSize(find.byType(GlassCard)).height;

        // Icon (44px) no longer sets the height and vertical padding drops 16→10,
        // so the saving must be well beyond the few px the icon alone gave.
        expect(compact, lessThan(withIcon - 15));
      },
    );

    for (final mode in AppThemeMode.values) {
      testWidgets(
        'given setting on in ${mode.name} theme, when rendered, then lays out without overflow',
        (tester) async {
          await pump(
            tester,
            hideCategoryIcon: true,
            themeMode: mode,
            child: item(),
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(CategoryIconWidget), findsNothing);
        },
      );
    }
  });

  group('RecentTransactionsWidget', () {
    Widget recent() => RecentTransactionsWidget(transactions: [_lunch]);

    testWidgets(
      'given setting off, when rendered, then shows the category icon',
      (tester) async {
        await pump(tester, hideCategoryIcon: false, child: recent());

        expect(find.byType(CategoryIconWidget), findsOneWidget);
      },
    );

    testWidgets(
      'given setting on, when rendered, then hides the icon but keeps the title',
      (tester) async {
        await pump(tester, hideCategoryIcon: true, child: recent());

        expect(find.byType(CategoryIconWidget), findsNothing);
        expect(find.text('Nasi Padang'), findsOneWidget);
      },
    );
  });
}
