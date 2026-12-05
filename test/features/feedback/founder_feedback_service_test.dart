import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/features/feedback/services/founder_feedback_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<int> Function() txCount(int n) => () async => n;

  Future<List<FounderFeedbackTrigger?>> openApp(int times, int tx) async {
    final results = <FounderFeedbackTrigger?>[];
    for (var i = 0; i < times; i++) {
      results.add(await FounderFeedbackService.promptToShow(txCount(tx)));
    }
    return results;
  }

  test('new user: prompt only on 3rd open while under 100 transactions', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await openApp(5, 20),
        [null, null, FounderFeedbackTrigger.thirdOpen, null, null]);
  });

  test('new user reaching 100 later gets the tx100 prompt once', () async {
    SharedPreferences.setMockInitialValues({});
    await openApp(4, 20);
    expect(await openApp(3, 100), [FounderFeedbackTrigger.tx100, null, null]);
  });

  test('100+ transactions before 3rd open (restored backup): asked only once', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await openApp(6, 500),
        [null, null, FounderFeedbackTrigger.thirdOpen, null, null, null]);
  });

  test('existing user who saw the old modal gets tx100 prompt after update', () async {
    SharedPreferences.setMockInitialValues({
      'app_open_count': 40,
      'founder_modal_shown': true,
    });
    expect(await openApp(3, 250), [FounderFeedbackTrigger.tx100, null, null]);
  });

  test('existing user under 100 transactions sees nothing', () async {
    SharedPreferences.setMockInitialValues({
      'app_open_count': 40,
      'founder_modal_shown': true,
    });
    expect(await openApp(3, 99), [null, null, null]);
  });

  test('count failure shows nothing and does not mark tx100 as shown', () async {
    SharedPreferences.setMockInitialValues({
      'app_open_count': 40,
      'founder_modal_shown': true,
    });
    expect(
      await FounderFeedbackService.promptToShow(() async => throw Exception('db')),
      isNull,
    );
    expect(await openApp(1, 100), [FounderFeedbackTrigger.tx100]);
  });
}
