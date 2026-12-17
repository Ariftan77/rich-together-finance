import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/models/enums.dart';
import 'package:rich_together/features/receipt_items/data/receipt_scan_service.dart';

const _identity = {'user_id': 'g-1'};

Map<String, dynamic> _aiData() => {
  'store_name': 'Indomaret',
  'date': '2026-12-10',
  'currency': 'IDR',
  'total': 28900,
  'items': [
    {
      'raw_text': 'TEH BOTOL',
      'name': 'Teh Botol',
      'quantity': 1,
      'unit_price': 28900,
      'line_total': 28900,
    },
  ],
};

Future<({ReceiptDraftResult r, Map<String, dynamic>? sent})> _scan(
  Future<Map<String, dynamic>> Function(Map<String, dynamic>) invoke, {
  List<String>? candidates,
}) async {
  Map<String, dynamic>? sent;
  final svc = ReceiptScanService(
    invoke: (b) {
      sent = b;
      return invoke(b);
    },
  );
  final r = await svc.scan(
    identity: _identity,
    jpeg: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2]),
    locale: 'id',
    categories: const [
      {'id': 1, 'name': 'Food'},
    ],
    recentTitles: const ['Lunch'],
    candidateItems: candidates ?? const ['a'],
    currencyHint: Currency.idr,
    today: DateTime(2026, 12, 15),
  );
  return (r: r, sent: sent);
}

typedef ReceiptDraftResult = ({
  dynamic draft,
  int? scansLeft,
  ScanFailure? failure,
});

void main() {
  group('scan failure mapping', () {
    final cases = <String, Matcher>{
      'bad_request': isA<BadRequest>(),
      'image_too_large': isA<BadRequest>(),
      'not_premium': isA<NotPremium>(),
      'rate_limited': isA<RateLimited>(),
      'temporarily_unavailable': isA<TemporarilyUnavailable>(),
      'unreadable': isA<Unreadable>(),
      'provider_error': isA<ProviderError>(),
    };
    cases.forEach((code, matcher) {
      test(
        'Given error $code When scan Then maps to the right failure',
        () async {
          final out = await _scan(
            (_) async => {'success': false, 'error': code},
          );
          expect(out.r.failure, matcher);
          expect(out.r.draft, isNull);
        },
      );
    });

    test(
      'Given limit_reached with resets_at When scan Then LimitReached carries it',
      () async {
        final out = await _scan(
          (_) async => {
            'success': false,
            'error': 'limit_reached',
            'resets_at': '2027-01-01T00:00:00.000+07:00',
          },
        );
        final f = out.r.failure! as LimitReached;
        expect(f.resetsAt.toUtc(), DateTime.utc(2026, 12, 31, 17));
      },
    );

    test('Given a SocketException When scan Then Offline', () async {
      final out = await _scan((_) async => throw const SocketException('down'));
      expect(out.r.failure, isA<Offline>());
    });

    test('Given an unknown error code When scan Then ProviderError', () async {
      final out = await _scan(
        (_) async => {'success': false, 'error': 'weird'},
      );
      expect(out.r.failure, isA<ProviderError>());
    });

    test('Given success but unusable data When scan Then Unreadable', () async {
      final out = await _scan(
        (_) async => {
          'success': true,
          'data': <String, dynamic>{},
          'scans_left': 3,
        },
      );
      expect(out.r.failure, isA<Unreadable>());
    });
  });

  group('scan success and request body', () {
    test(
      'Given success body When scan Then draft and scansLeft returned',
      () async {
        final out = await _scan(
          (_) async => {'success': true, 'data': _aiData(), 'scans_left': 41},
        );
        expect(out.r.failure, isNull);
        expect(out.r.scansLeft, 41);
        expect(out.r.draft, isNotNull);
        expect(out.r.draft.total, 28900);
      },
    );

    test(
      'Given a scan When invoked Then body carries identity, action, base64 image, hint',
      () async {
        final out = await _scan(
          (_) async => {'success': true, 'data': _aiData(), 'scans_left': 1},
        );
        final b = out.sent!;
        expect(b['action'], 'scan');
        expect(b['user_id'], 'g-1');
        expect(b.containsKey('temporary_user_id'), isFalse);
        expect(base64Decode(b['image'] as String), [0xFF, 0xD8, 0xFF, 1, 2]);
        expect(b['currency_hint'], 'IDR');
        expect(b['locale'], 'id');
        expect(b['recent_titles'], ['Lunch']);
      },
    );

    test('Given 300 candidates When scan Then only 200 are sent', () async {
      final many = List.generate(300, (i) => 'item$i');
      final out = await _scan(
        (_) async => {'success': true, 'data': _aiData(), 'scans_left': 1},
        candidates: many,
      );
      expect((out.sent!['candidate_items'] as List).length, 200);
    });
  });

  group('status', () {
    test('Given status body When status Then ScanStatus parsed', () async {
      Map<String, dynamic>? sent;
      final svc = ReceiptScanService(
        invoke: (b) async {
          sent = b;
          return {
            'success': true,
            'provider_label': 'Google Gemini',
            'scans_left': 10,
            'failed_left': 5,
            'available': true,
            'resets_at': '2027-01-01T00:00:00.000+07:00',
          };
        },
      );
      final r = await svc.status(identity: const {'temporary_user_id': 't-1'});
      expect(sent, {'action': 'status', 'temporary_user_id': 't-1'});
      expect(r.failure, isNull);
      expect(r.status!.providerLabel, 'Google Gemini');
      expect(r.status!.scansLeft, 10);
      expect(r.status!.failedLeft, 5);
      expect(r.status!.available, isTrue);
      expect(r.status!.resetsAt, isNotNull);
      expect(r.status!.reason, isNull);
    });

    test('Given unavailable status with reason When status Then reason parsed', () async {
      final svc = ReceiptScanService(
        invoke: (_) async => {
          'success': true,
          'provider_label': 'Google Gemini',
          'scans_left': 0,
          'failed_left': 0,
          'available': false,
          'reason': 'not_premium',
        },
      );
      final r = await svc.status(identity: _identity);
      expect(r.status!.available, isFalse);
      expect(r.status!.reason, 'not_premium');
    });

    test('Given offline When status Then Offline failure', () async {
      final svc = ReceiptScanService(
        invoke: (_) async => throw const SocketException('x'),
      );
      final r = await svc.status(identity: _identity);
      expect(r.status, isNull);
      expect(r.failure, isA<Offline>());
    });

    test('Given rate_limited When status Then RateLimited', () async {
      final svc = ReceiptScanService(
        invoke: (_) async => {'success': false, 'error': 'rate_limited'},
      );
      final r = await svc.status(identity: _identity);
      expect(r.failure, isA<RateLimited>());
    });
  });
}
