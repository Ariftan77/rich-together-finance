import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/enums.dart';
import '../../../core/models/receipt_draft.dart';
import '../domain/receipt_parsing.dart';

sealed class ScanFailure {
  const ScanFailure();
}

class Offline extends ScanFailure {
  const Offline();
}

class NotPremium extends ScanFailure {
  const NotPremium();
}

class LimitReached extends ScanFailure {
  final DateTime resetsAt;
  const LimitReached(this.resetsAt);
}

class RateLimited extends ScanFailure {
  const RateLimited();
}

class TemporarilyUnavailable extends ScanFailure {
  const TemporarilyUnavailable();
}

class Unreadable extends ScanFailure {
  const Unreadable();
}

class ProviderError extends ScanFailure {
  const ProviderError();
}

class BadRequest extends ScanFailure {
  const BadRequest();
}

class ScanStatus {
  final String providerLabel;
  final int scansLeft;
  final int failedLeft;
  final bool available;
  final DateTime? resetsAt;

  /// Why scanning is unavailable: `not_premium`, `limit_reached` or
  /// `temporarily_unavailable`; null when available (or from an older server).
  final String? reason;

  const ScanStatus({
    required this.providerLabel,
    required this.scansLeft,
    required this.failedLeft,
    required this.available,
    this.resetsAt,
    this.reason,
  });
}

/// Client for the `scan-receipt` Edge Function. [invoke] returns the decoded
/// response body (success or `{success:false, error}`) and throws a
/// [SocketException] / [TimeoutException] when the server is unreachable.
class ReceiptScanService {
  static const maxCandidateItems = 200;

  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body) invoke;

  const ReceiptScanService({required this.invoke});

  /// Production transport over the Supabase Functions client.
  static Future<Map<String, dynamic>> supabaseInvoke(
    Map<String, dynamic> body,
  ) async {
    try {
      final res = await Supabase.instance.client.functions
          .invoke('scan-receipt', body: body)
          .timeout(const Duration(seconds: 60));
      final data = res.data;
      return data is Map<String, dynamic>
          ? data
          : {'success': false, 'error': 'provider_error'};
    } on FunctionException catch (e) {
      return _bodyFromException(e);
    } catch (e) {
      // Everything else invoke() can throw is a transport failure.
      throw SocketException(e.toString());
    }
  }

  static Map<String, dynamic> _bodyFromException(FunctionException e) {
    var details = e.details;
    if (details is String) {
      try {
        details = jsonDecode(details);
      } catch (_) {}
    }
    if (details is Map && details['error'] is String) {
      return Map<String, dynamic>.from(details);
    }
    final code = switch (e.status) {
      400 || 405 || 413 => 'bad_request',
      403 => 'not_premium',
      429 => 'rate_limited',
      422 => 'unreadable',
      503 => 'temporarily_unavailable',
      _ => 'provider_error',
    };
    return {'success': false, 'error': code};
  }

  Future<({ScanStatus? status, ScanFailure? failure})> status({
    required Map<String, dynamic> identity,
  }) async {
    final body = await _call({'action': 'status', ...identity});
    if (body.failure != null) return (status: null, failure: body.failure);
    final j = body.json!;
    return (
      status: ScanStatus(
        providerLabel: (j['provider_label'] as String?) ?? '',
        scansLeft: (j['scans_left'] as num?)?.toInt() ?? 0,
        failedLeft: (j['failed_left'] as num?)?.toInt() ?? 0,
        available: j['available'] == true,
        resetsAt: _parseDate(j['resets_at']),
        reason: j['reason'] is String ? j['reason'] as String : null,
      ),
      failure: null,
    );
  }

  Future<({ReceiptDraft? draft, int? scansLeft, ScanFailure? failure})> scan({
    required Map<String, dynamic> identity,
    required Uint8List jpeg,
    required String locale,
    required List<Map<String, dynamic>> categories,
    required List<String> recentTitles,
    required List<String> candidateItems,
    required Currency currencyHint,
    required DateTime today,
  }) async {
    final body = await _call({
      'action': 'scan',
      ...identity,
      'image': base64Encode(jpeg),
      'locale': locale,
      'categories': categories,
      'recent_titles': recentTitles,
      'candidate_items': candidateItems.take(maxCandidateItems).toList(),
      'currency_hint': currencyHint.code,
    });
    if (body.failure != null) {
      return (draft: null, scansLeft: null, failure: body.failure);
    }
    final j = body.json!;
    final data = j['data'];
    final draft = data is Map<String, dynamic>
        ? draftFromAiJson(data, fallbackCurrency: currencyHint, today: today)
        : null;
    if (draft == null) {
      return (draft: null, scansLeft: null, failure: const Unreadable());
    }
    return (
      draft: draft,
      scansLeft: (j['scans_left'] as num?)?.toInt(),
      failure: null,
    );
  }

  Future<({Map<String, dynamic>? json, ScanFailure? failure})> _call(
    Map<String, dynamic> req,
  ) async {
    final Map<String, dynamic> res;
    try {
      res = await invoke(req);
    } on SocketException {
      return (json: null, failure: const Offline());
    } on TimeoutException {
      return (json: null, failure: const Offline());
    } catch (_) {
      return (json: null, failure: const ProviderError());
    }
    if (res['success'] == true) return (json: res, failure: null);
    return (json: null, failure: _failureFor(res));
  }

  ScanFailure _failureFor(Map<String, dynamic> res) {
    switch (res['error']) {
      case 'bad_request':
      case 'image_too_large':
        return const BadRequest();
      case 'not_premium':
        return const NotPremium();
      case 'limit_reached':
        return LimitReached(
          _parseDate(res['resets_at']) ?? _nextMonthStartUtc7(DateTime.now()),
        );
      case 'rate_limited':
        return const RateLimited();
      case 'temporarily_unavailable':
        return const TemporarilyUnavailable();
      case 'unreadable':
        return const Unreadable();
      default:
        return const ProviderError();
    }
  }

  DateTime? _parseDate(Object? v) => v is String ? DateTime.tryParse(v) : null;

  /// Fallback when the server omits `resets_at`: first instant of next month in UTC+7.
  DateTime _nextMonthStartUtc7(DateTime now) {
    final local = now.toUtc().add(const Duration(hours: 7));
    return DateTime.utc(
      local.year,
      local.month + 1,
      1,
    ).subtract(const Duration(hours: 7));
  }
}

const _maxLongSide = 1600;
const _jpegQuality = 80;
const _maxJpegBytes = 1536 * 1024;

/// Re-encodes a picked photo as JPEG 80 with the long side at most 1600 px
/// (EXIF rotation applied, metadata dropped) and under the server's 1.5 MB cap.
Future<Uint8List> prepareImage(XFile f) async {
  var quality = _jpegQuality;
  var bytes = await _compress(f.path, null, quality);
  for (var pass = 0; pass < 3; pass++) {
    final (w, h) = await _dimensions(bytes);
    final tooBig = w > _maxLongSide || h > _maxLongSide;
    if (!tooBig && bytes.length <= _maxJpegBytes) break;
    if (bytes.length > _maxJpegBytes && !tooBig) quality -= 15;
    bytes = await _compress(f.path, tooBig ? _targetDims(w, h) : null, quality);
  }
  return bytes;
}

(int, int) _targetDims(int w, int h) {
  final r = _maxLongSide / (w > h ? w : h);
  return (
    (w * r).floor().clamp(1, _maxLongSide),
    (h * r).floor().clamp(1, _maxLongSide),
  );
}

Future<Uint8List> _compress(String path, (int, int)? dims, int quality) async {
  // The plugin scales so neither side drops below minWidth/minHeight, so for a
  // guaranteed cap we pass the exact target size once the source size is known.
  final result = await FlutterImageCompress.compressWithFile(
    path,
    minWidth: dims?.$1 ?? _maxLongSide,
    minHeight: dims?.$2 ?? _maxLongSide,
    quality: quality,
    format: CompressFormat.jpeg,
  );
  if (result == null) throw StateError('image compression returned no data');
  return result;
}

Future<(int, int)> _dimensions(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final d = await ui.ImageDescriptor.encoded(buffer);
    final dims = (d.width, d.height);
    d.dispose();
    return dims;
  } finally {
    buffer.dispose();
  }
}
