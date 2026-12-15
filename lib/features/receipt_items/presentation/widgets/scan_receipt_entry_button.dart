import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/service_providers.dart';
import '../../../../shared/widgets/glass_button.dart';
import '../providers/receipt_providers.dart';
import '../screens/scan_receipt_screen.dart';

/// "Scan receipt" button for the new-expense screen. Shown whenever the
/// Remote Config flag is on; free users get the premium gate first.
/// [onSaved] receives the id of the transaction the scan flow saved.
class ScanReceiptEntryButton extends ConsumerStatefulWidget {
  final ValueChanged<int> onSaved;

  const ScanReceiptEntryButton({super.key, required this.onSaved});

  @override
  ConsumerState<ScanReceiptEntryButton> createState() =>
      _ScanReceiptEntryButtonState();
}

class _ScanReceiptEntryButtonState
    extends ConsumerState<ScanReceiptEntryButton> {
  Future<void> _open() async {
    FocusScope.of(context).unfocus();
    // Premium may have changed since this was built.
    ref.invalidate(premiumStatusProvider);
    if (!ref.read(premiumStatusProvider)) {
      await ref.read(scanPremiumGateProvider)(context, ref);
      if (!mounted) return;
      // Pick up a purchase or restore made inside the gate.
      ref.invalidate(premiumStatusProvider);
      ref.invalidate(receiptScanEnabledProvider);
      if (!ref.read(premiumStatusProvider)) return;
    }
    final txId = await Navigator.of(
      context,
    ).push<int>(MaterialPageRoute(builder: (_) => const ScanReceiptScreen()));
    if (txId != null && mounted) widget.onSaved(txId);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(receiptScanFlagProvider)) return const SizedBox.shrink();
    final trans = ref.watch(translationsProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassButton(
        key: const Key('entry-scan-receipt'),
        text: trans.scanReceiptAction,
        icon: Icons.document_scanner_outlined,
        size: GlassButtonSize.small,
        isPrimary: false,
        isFullWidth: true,
        onPressed: _open,
      ),
    );
  }
}
