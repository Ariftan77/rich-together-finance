import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/providers/profile_provider.dart';
import 'package:rich_together/shared/theme/app_theme_mode.dart';
import 'package:rich_together/shared/theme/theme_provider_widget.dart';
import 'package:rich_together/shared/widgets/glass_button.dart';
import 'package:rich_together/shared/widgets/sticky_action_bar.dart';

void main() {
  for (final mode in AppThemeMode.values) {
    testWidgets(
      'StickyActionBar with full-width GlassButton stays compact in Scaffold.bottomNavigationBar ($mode)',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [cardShadowProvider.overrideWithValue(false)],
            child: AppThemeProvider(
              themeMode: mode,
              child: MaterialApp(
                home: Scaffold(
                  body: const Center(child: Text('Form Body')),
                  bottomNavigationBar: StickyActionBar(
                    child: GlassButton(
                      text: 'Save Account',
                      isFullWidth: true,
                      size: GlassButtonSize.large,
                      onPressed: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final barSize = tester.getSize(find.byType(StickyActionBar));
        expect(barSize.width, 390);
        // Must hug the button, never expand to fill the screen height.
        expect(barSize.height, lessThan(120));
        expect(find.text('Form Body'), findsOneWidget);
      },
    );
  }
}
