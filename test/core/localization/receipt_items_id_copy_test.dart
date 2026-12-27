import 'package:flutter_test/flutter_test.dart';
import 'package:rich_together/core/localization/translations_id.dart';

void main() {
  test('Given receipt-scan ID copy Then it addresses the user as Anda, not kamu', () {
    final id = AppTranslationsId();
    final strings = [
      id.itemsPremiumDesc,
      id.itemsPremiumTitle,
      id.scanPremiumDesc,
      id.scanConsentSentTo('Google Gemini'),
      id.scanConsentLocalOnly,
      id.scanConsentPhotoNote,
      id.reviewNoWalletForCurrency('IDR'),
      id.itemsTypeLocked,
      id.itemsWalletCurrencyLocked('IDR'),
      id.privacyAiScanContent,
      id.termsAiScanContent,
    ];
    for (final s in strings) {
      expect(s.toLowerCase(), isNot(matches(RegExp(r'\bkamu\b'))), reason: s);
    }
    expect(id.itemsPremiumDesc, contains('Anda'));
  });
}
