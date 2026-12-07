import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/providers/text_size_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('effectiveTextScaler', () {
    test('Standard leaves the phone setting untouched', () {
      const phone = TextScaler.linear(1.6);
      expect(effectiveTextScaler(phone, AppTextSize.standard), same(phone));
      expect(
        effectiveTextScaler(TextScaler.noScaling, AppTextSize.standard),
        same(TextScaler.noScaling),
      );
    });

    test('Large / Extra large raise a small phone setting to their minimum', () {
      expect(
        effectiveTextScaler(TextScaler.noScaling, AppTextSize.large).scale(10),
        closeTo(11.5, 0.001),
      );
      expect(
        effectiveTextScaler(TextScaler.noScaling, AppTextSize.extraLarge)
            .scale(10),
        closeTo(13, 0.001),
      );
    });

    test('a larger phone setting wins — never shrinks, never stacks', () {
      const phone = TextScaler.linear(1.5);
      expect(effectiveTextScaler(phone, AppTextSize.large), same(phone));
      expect(effectiveTextScaler(phone, AppTextSize.extraLarge), same(phone));
    });
  });

  group('persistence', () {
    test('defaults to Standard when nothing is saved', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await loadAppTextSize(), AppTextSize.standard);
    });

    test('unknown saved value falls back to Standard', () async {
      SharedPreferences.setMockInitialValues({'app_text_size': 'gigantic'});
      expect(await loadAppTextSize(), AppTextSize.standard);
    });

    test('a chosen size is saved and read back', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AppTextSizeNotifier(AppTextSize.standard);
      await notifier.set(AppTextSize.extraLarge);
      expect(notifier.state, AppTextSize.extraLarge);
      expect(await loadAppTextSize(), AppTextSize.extraLarge);
    });
  });
}
