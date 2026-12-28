import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Marks a just-saved transaction so its row in the list can briefly glow.
///
/// [at] lets the row ignore a stale highlight (e.g. the saved row was in a
/// month that was not on screen and only gets built much later).
class TransactionHighlight {
  final int id;
  final DateTime at;

  const TransactionHighlight({required this.id, required this.at});

  bool get isFresh =>
      DateTime.now().difference(at) < const Duration(seconds: 4);
}

final transactionHighlightProvider =
    StateProvider<TransactionHighlight?>((ref) => null);
