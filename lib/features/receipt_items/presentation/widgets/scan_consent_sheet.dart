import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/locale_provider.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/widgets/glass_button.dart';

/// Successful scans allowed per calendar month (UTC+7), mirrored from the server.
const int monthlyScanLimit = 60;

/// Asks the user to agree to sending receipt photos to [providerLabel].
/// Resolves true only when the user accepts.
Future<bool> showScanConsentSheet(
  BuildContext context, {
  required String providerLabel,
}) async {
  final accepted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => ScanConsentSheet(providerLabel: providerLabel),
  );
  return accepted ?? false;
}

class ScanConsentSheet extends ConsumerWidget {
  final String providerLabel;

  const ScanConsentSheet({super.key, required this.providerLabel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    final subtle = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    final accent = AppColors.themed3(
      context,
      defaultTheme: AppColors.primaryGold,
      dark: AppColors.primaryGold,
      light: AppColors.primaryGoldTextLight,
    );
    final points = [
      (Icons.cloud_upload_outlined, trans.scanConsentSentTo(providerLabel)),
      (Icons.delete_sweep_outlined, trans.scanConsentNotKept),
      (Icons.phone_iphone, trans.scanConsentLocalOnly),
      (Icons.photo_outlined, trans.scanConsentPhotoNote),
      (Icons.event_repeat, trans.scanConsentMonthlyLimit(monthlyScanLimit)),
    ];

    return Container(
      decoration: BoxDecoration(
        color: AppColors.themed3(
          context,
          defaultTheme: AppColors.bgDarkEnd,
          dark: AppColors.surfaceDark,
          light: AppColors.surfaceLight,
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        24,
        20,
        24,
        24 + MediaQuery.of(context).viewPadding.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.document_scanner_outlined, color: accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    trans.scanConsentTitle,
                    style: TextStyle(
                      color: text,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (final (icon, line) in points)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(color: subtle, fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            GlassButton(
              key: const Key('scan-consent-accept'),
              text: trans.scanConsentAccept,
              isFullWidth: true,
              onPressed: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                key: const Key('scan-consent-decline'),
                onPressed: () => Navigator.pop(context, false),
                child: Text(
                  trans.scanConsentDecline,
                  style: TextStyle(color: subtle),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
