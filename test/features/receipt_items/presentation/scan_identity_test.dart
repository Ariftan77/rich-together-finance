import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/features/receipt_items/presentation/providers/receipt_providers.dart';

void main() {
  test('Given a session still restoring Then the signed-in id is sent', () async {
    String? id;
    final result = await resolveScanIdentity(
      waitForSession: () async {
        await Future<void>.delayed(Duration.zero);
        id = 'g-1';
      },
      userId: () => id,
      temporaryId: () async => 'temp',
    );
    expect(result, {'user_id': 'g-1'});
  });

  test('Given a known user Then the restore is not awaited', () async {
    var waited = false;
    final result = await resolveScanIdentity(
      waitForSession: () async => waited = true,
      userId: () => 'g-1',
      temporaryId: () async => 'temp',
    );
    expect(result, {'user_id': 'g-1'});
    expect(waited, isFalse);
  });

  test('Given nobody signed in Then the temporary id is sent', () async {
    final result = await resolveScanIdentity(
      waitForSession: () async {},
      userId: () => null,
      temporaryId: () async => 'temp',
    );
    expect(result, {'temporary_user_id': 'temp'});
  });
}
