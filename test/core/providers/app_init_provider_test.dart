import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/providers/app_init_provider.dart';
import 'package:rich_together/core/providers/currency_exchange_providers.dart';
import 'package:rich_together/core/providers/service_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('startup re-reads the receipt scan flag cached before Remote Config loaded', () async {
    SharedPreferences.setMockInitialValues({});
    var flag = false;
    final container = ProviderContainer(
      overrides: [
        receiptScanFlagProvider.overrideWith((ref) => flag),
        // Ends startup right after phase 1.
        currencyExchangeServiceProvider.overrideWith((ref) => throw StateError('stop')),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(receiptScanFlagProvider), isFalse);
    flag = true;
    await expectLater(container.read(appInitProvider.future), throwsA(anything));

    expect(container.read(receiptScanFlagProvider), isTrue);
  });
}
