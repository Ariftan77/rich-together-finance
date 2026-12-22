import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/services/premium_auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('waitForSessionRestore completes once the saved user is back', () async {
    SharedPreferences.setMockInitialValues({
      'auth_provider': 'apple',
      'apple_user_id': 'apple-1',
      'apple_email': 'a@example.com',
      'premium_cache_ts': DateTime.now().millisecondsSinceEpoch,
    });
    final auth = PremiumAuthService();
    expect(auth.userId, isNull);

    await auth.waitForSessionRestore();

    expect(auth.userId, 'apple-1');
  });
}
