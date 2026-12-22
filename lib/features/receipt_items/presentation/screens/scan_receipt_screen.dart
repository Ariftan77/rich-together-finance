import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/database.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/models/item_keys.dart';
import '../../../../core/models/receipt_draft.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../core/providers/service_providers.dart';
import '../../../../core/services/analytics_service.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/widgets/glass_button.dart';
import '../../../../shared/widgets/glass_card.dart';
import '../../data/receipt_scan_service.dart';
import '../../domain/receipt_parsing.dart';
import '../providers/receipt_providers.dart';
import '../providers/receipt_review_controller.dart';
import '../widgets/scan_consent_sheet.dart';
import 'receipt_review_screen.dart';

enum _Phase { loading, consent, ready, scanning, failed }

/// Checks scan status and consent, takes or picks a receipt photo, sends it
/// to scan-receipt and opens the review screen. Pops with the saved
/// transaction id, or null when the user leaves (including "Enter manually").
class ScanReceiptScreen extends ConsumerStatefulWidget {
  const ScanReceiptScreen({super.key});

  @override
  ConsumerState<ScanReceiptScreen> createState() => _ScanReceiptScreenState();
}

class _ScanReceiptScreenState extends ConsumerState<ScanReceiptScreen> {
  _Phase _phase = _Phase.loading;
  ScanFailure? _failure;
  bool _imageError = false;
  bool _failedAtStatus = false;
  int? _scansLeft;
  bool _savePhoto = true;
  Uint8List? _photo;
  XFile? _lostPhoto;

  /// Bumped on cancel so a late response from an abandoned scan is ignored.
  int _generation = 0;

  bool _gateShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatus());
  }

  Future<void> _loadStatus() async {
    setState(() => _phase = _Phase.loading);
    final service = ref.read(receiptScanServiceProvider);
    final consent = ref.read(scanConsentStoreProvider);
    final ({ScanStatus? status, ScanFailure? failure}) r;
    try {
      r = await service.status(identity: await ref.read(scanIdentityProvider)());
    } catch (_) {
      if (mounted) _fail(const ProviderError(), atStatus: true);
      return;
    }
    if (!mounted) return;
    if (r.failure != null) return _fail(r.failure!, atStatus: true);

    final status = r.status!;
    if (!status.available) {
      final reason = _unavailableReason(status);
      _fail(reason, atStatus: true);
      // Server says not premium: offer purchase/restore right away, once.
      if (reason is NotPremium && !_gateShown) {
        _gateShown = true;
        await _restorePremium();
      }
      return;
    }

    if (await consent.acceptedProviderLabel() != status.providerLabel) {
      if (!mounted) return;
      // No spinner behind the sheet: it would keep animating forever.
      setState(() => _phase = _Phase.consent);
      final accepted = await showScanConsentSheet(
        context,
        providerLabel: status.providerLabel,
      );
      if (!mounted) return;
      if (!accepted) {
        Navigator.pop(context);
        return;
      }
      await consent.accept(status.providerLabel);
    }
    final savePhoto = await consent.savePhotoDefault();
    XFile? lostPhoto;
    try {
      lostPhoto = await ref.read(receiptLostPhotoProvider)();
    } catch (_) {
      // Recovery is a bonus; the user can always take a new photo.
    }
    if (!mounted) return;
    setState(() {
      // The plugin hands a lost photo over only once, so keep an earlier one.
      _lostPhoto = lostPhoto ?? _lostPhoto;
      _scansLeft = status.scansLeft;
      _savePhoto = savePhoto;
      _phase = _Phase.ready;
    });
  }

  /// Maps the status `reason`. Servers older than the `reason` field report
  /// both counters as 0 for non-premium and one counter as 0 at the limit.
  ScanFailure _unavailableReason(ScanStatus s) {
    final resetsAt = s.resetsAt ?? _nextMonthStartWib(DateTime.now());
    switch (s.reason) {
      case 'not_premium':
        return const NotPremium();
      case 'limit_reached':
        return LimitReached(resetsAt);
      case 'temporarily_unavailable':
        return const TemporarilyUnavailable();
    }
    if (s.scansLeft <= 0 && s.failedLeft <= 0) return const NotPremium();
    if (s.scansLeft <= 0 || s.failedLeft <= 0) return LimitReached(resetsAt);
    return const TemporarilyUnavailable();
  }

  static DateTime _nextMonthStartWib(DateTime now) {
    final wib = now.toUtc().add(const Duration(hours: 7));
    return DateTime.utc(wib.year, wib.month + 1, 1).subtract(const Duration(hours: 7));
  }

  void _fail(ScanFailure failure, {bool atStatus = false}) {
    if (!atStatus) AnalyticsService.trackScanFailed(_reasonOf(failure));
    setState(() {
      _failure = failure;
      _imageError = false;
      _failedAtStatus = atStatus;
      _phase = _Phase.failed;
    });
  }

  void _failImage() {
    AnalyticsService.trackScanFailed('image');
    setState(() {
      _failure = null;
      _imageError = true;
      _failedAtStatus = false;
      _phase = _Phase.failed;
    });
  }

  Future<void> _pick(ImageSource source) async {
    final XFile? file;
    try {
      file = await ref.read(receiptImagePickerProvider)(source);
    } catch (_) {
      if (mounted) _failImage();
      return;
    }
    if (file == null || !mounted) return; // user cancelled the picker
    await _prepareAndScan(file);
  }

  Future<void> _prepareAndScan(XFile file) async {
    // Cancel during compression must stop the scan too.
    final generation = _generation;
    setState(() {
      _lostPhoto = null;
      _phase = _Phase.scanning;
    });
    final Uint8List photo;
    try {
      photo = await ref.read(receiptImagePreparerProvider)(file);
    } catch (_) {
      if (mounted && generation == _generation) _failImage();
      return;
    }
    if (!mounted || generation != _generation) return;
    _photo = photo;
    await _runScan();
  }

  Future<void> _runScan() async {
    final photo = _photo;
    final profileId = ref.read(activeProfileIdProvider);
    if (photo == null || profileId == null) return;
    final generation = ++_generation;
    setState(() => _phase = _Phase.scanning);
    AnalyticsService.trackScanStarted();

    final itemDao = ref.read(itemDaoProvider);
    final List<Category> categories;
    final List<String> titles;
    final List<String> candidates;
    final Map<String, dynamic> identity;
    try {
      categories = (await ref.read(
        categoriesStreamProvider.future,
      )).where((c) => c.type == CategoryType.expense).toList();
      titles = await ref
          .read(transactionDaoProvider)
          .getMostFrequentTitlesByType(
            TransactionType.expense,
            50,
            profileId: profileId,
          );
      candidates = (await itemDao.recentItemNames(
        profileId,
      )).map((n) => n.name).toList();
      identity = await ref.read(scanIdentityProvider)();
    } catch (_) {
      if (mounted && generation == _generation) _fail(const ProviderError());
      return;
    }
    final names = {for (final c in categories) c.id: c.name};

    final r = await ref
        .read(receiptScanServiceProvider)
        .scan(
          identity: identity,
          jpeg: photo,
          locale: ref.read(localeProvider).languageCode,
          categories: [
            for (final c in categories)
              {
                'id': c.id,
                'name': c.name,
                if (c.parentId != null && names[c.parentId] != null)
                  'parent': names[c.parentId],
              },
          ],
          recentTitles: titles,
          candidateItems: candidates,
          currencyHint: ref.read(defaultCurrencyProvider),
          today: DateTime.now(),
        );
    if (!mounted || generation != _generation) return;
    if (r.failure != null) return _fail(r.failure!);

    AnalyticsService.trackScanSucceeded();
    final draft = await _withAliases(
      _withValidCategory(r.draft!, names.keys.toSet()),
      profileId,
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _scansLeft = r.scansLeft ?? _scansLeft;
      _phase = _Phase.ready;
    });

    final txId = await Navigator.of(context).push(
      ReceiptReviewScreen.route(
        ReceiptReviewState(draft: draft, photo: photo, savePhoto: _savePhoto),
      ),
    );
    if (txId != null && mounted) Navigator.pop(context, txId);
  }

  /// The AI may name a category id the profile doesn't have; drop it.
  ReceiptDraft _withValidCategory(ReceiptDraft d, Set<int> ids) => d.copyWith(
    categoryId: ids.contains(d.categoryId) ? d.categoryId : null,
    newCategoryParentId: ids.contains(d.newCategoryParentId)
        ? d.newCategoryParentId
        : null,
  );

  /// Swaps in names the user approved for these raw lines at this store.
  /// A lookup failure keeps the AI names rather than losing the scan.
  Future<ReceiptDraft> _withAliases(ReceiptDraft d, int profileId) async {
    if (d.items.isEmpty) return d;
    try {
      final itemDao = ref.read(itemDaoProvider);
      final rawKeys = d.items.map((i) => rawKeyOf(i.rawText)).toSet().toList();
      final ids = await itemDao.aliasLookup(
        profileId,
        storeKeyOf(d.storeName),
        rawKeys,
      );
      if (ids.isEmpty) return d;
      final names = await itemDao.namesByIds(
        profileId,
        ids.values.toSet().toList(),
      );
      return applyAliases(d, {
        for (final e in ids.entries) e.key: ?names[e.value],
      });
    } catch (_) {
      return d;
    }
  }

  void _cancelScan() {
    _generation++;
    setState(() => _phase = _Phase.ready);
  }

  void _retry() {
    if (_failedAtStatus) {
      _loadStatus();
    } else if (_photo != null && !_imageError) {
      _runScan();
    } else {
      setState(() => _phase = _Phase.ready);
    }
  }

  Future<void> _restorePremium() async {
    final unlocked = await ref.read(scanPremiumGateProvider)(context, ref);
    if (!unlocked || !mounted) return;
    ref.invalidate(premiumStatusProvider);
    ref.invalidate(receiptScanEnabledProvider);
    await _loadStatus();
  }

  void _setSavePhoto(bool value) {
    setState(() => _savePhoto = value);
    ref.read(scanConsentStoreProvider).setSavePhotoDefault(value);
  }

  static String _reasonOf(ScanFailure f) => switch (f) {
    Offline() => 'offline',
    NotPremium() => 'not_premium',
    LimitReached() => 'limit_reached',
    RateLimited() => 'rate_limited',
    TemporarilyUnavailable() => 'temporarily_unavailable',
    Unreadable() => 'unreadable',
    ProviderError() => 'provider_error',
    BadRequest() => 'bad_request',
  };

  /// Monthly quotas reset at midnight UTC+7, so show that calendar date.
  String _resetDate(DateTime resetsAt) {
    final wib = resetsAt.toUtc().add(const Duration(hours: 7));
    return DateFormat.yMMMd(
      ref.read(localeProvider).languageCode,
    ).format(DateTime(wib.year, wib.month, wib.day));
  }

  String _failureMessage() {
    final trans = ref.read(translationsProvider);
    if (_imageError) return trans.scanErrorImage;
    return switch (_failure!) {
      Offline() => trans.scanErrorOffline,
      NotPremium() => trans.scanErrorNotPremium,
      LimitReached(:final resetsAt) => trans.scanErrorLimitReached(
        _resetDate(resetsAt),
      ),
      RateLimited() => trans.scanErrorRateLimited,
      TemporarilyUnavailable() => trans.scanErrorUnavailable,
      Unreadable() => trans.scanErrorUnreadable,
      ProviderError() => trans.scanErrorProvider,
      BadRequest() => trans.scanErrorBadRequest,
    };
  }

  @override
  Widget build(BuildContext context) {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    return PopScope(
      canPop: _phase != _Phase.scanning,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Container(
          decoration: BoxDecoration(
            gradient: AppColors.backgroundGradient(context),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(Icons.close, color: text),
                        onPressed: _phase == _Phase.scanning
                            ? null
                            : () => Navigator.pop(context),
                      ),
                      Expanded(
                        child: Text(
                          trans.scanTitle,
                          style: TextStyle(
                            color: text,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: switch (_phase) {
                        _Phase.loading => const _Spinner(),
                        _Phase.consent => const SizedBox.shrink(),
                        _Phase.ready => _buildReady(),
                        _Phase.scanning => _buildScanning(),
                        _Phase.failed => _buildFailed(),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReady() {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    final secondary = AppColors.adaptiveText(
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.document_scanner_outlined, size: 72, color: accent),
        const SizedBox(height: 16),
        if (_scansLeft != null)
          Text(
            trans.scanScansLeft(_scansLeft!, monthlyScanLimit),
            textAlign: TextAlign.center,
            style: TextStyle(color: secondary, fontSize: 14),
          ),
        const SizedBox(height: 24),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          borderRadius: 20,
          child: SwitchListTile(
            key: const Key('scan-save-photo'),
            value: _savePhoto,
            onChanged: _setSavePhoto,
            activeThumbColor: accent,
            title: Text(
              trans.scanSavePhoto,
              style: TextStyle(color: text, fontSize: 15),
            ),
            subtitle: Text(
              trans.scanSavePhotoHint,
              style: TextStyle(color: secondary, fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 24),
        if (_lostPhoto case final lost?) ...[
          GlassButton(
            key: const Key('scan-last-photo'),
            text: trans.scanUseLastPhoto,
            icon: Icons.restore,
            isFullWidth: true,
            onPressed: () => _prepareAndScan(lost),
          ),
          const SizedBox(height: 12),
        ],
        GlassButton(
          key: const Key('scan-camera'),
          text: trans.scanCamera,
          icon: Icons.photo_camera_outlined,
          isFullWidth: true,
          onPressed: () => _pick(ImageSource.camera),
        ),
        const SizedBox(height: 12),
        GlassButton(
          key: const Key('scan-gallery'),
          text: trans.scanGallery,
          icon: Icons.photo_library_outlined,
          isFullWidth: true,
          isPrimary: false,
          onPressed: () => _pick(ImageSource.gallery),
        ),
      ],
    );
  }

  Widget _buildScanning() {
    final trans = ref.watch(translationsProvider);
    final secondary = AppColors.adaptiveText(
      context,
      darkText: AppColors.textSecondary,
      lightText: AppColors.textSecondaryLight,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_photo != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.memory(
              _photo!,
              height: 200,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.receipt_long, size: 72, color: secondary),
            ),
          ),
        const SizedBox(height: 24),
        const _Spinner(),
        const SizedBox(height: 16),
        Text(
          trans.scanReading,
          style: TextStyle(color: secondary, fontSize: 15),
        ),
        const SizedBox(height: 16),
        TextButton(
          key: const Key('scan-cancel'),
          onPressed: _cancelScan,
          child: Text(trans.cancel, style: TextStyle(color: secondary)),
        ),
      ],
    );
  }

  Widget _buildFailed() {
    final trans = ref.watch(translationsProvider);
    final text = AppColors.adaptiveText(context);
    final failure = _failure;
    final warning = AppColors.themed3(
      context,
      defaultTheme: AppColors.warning,
      dark: AppColors.warning,
      light: AppColors.warningLight,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          failure is Offline
              ? Icons.wifi_off_rounded
              : Icons.error_outline_rounded,
          size: 64,
          color: warning,
        ),
        const SizedBox(height: 16),
        Text(
          _failureMessage(),
          textAlign: TextAlign.center,
          style: TextStyle(color: text, fontSize: 15),
        ),
        const SizedBox(height: 24),
        if (failure is NotPremium) ...[
          GlassButton(
            key: const Key('scan-restore'),
            text: trans.scanRestorePurchase,
            isFullWidth: true,
            onPressed: _restorePremium,
          ),
          const SizedBox(height: 12),
        ] else if (failure is! LimitReached) ...[
          GlassButton(
            key: const Key('scan-retry'),
            text: trans.scanRetry,
            icon: Icons.refresh,
            isFullWidth: true,
            onPressed: _retry,
          ),
          const SizedBox(height: 12),
        ],
        GlassButton(
          key: const Key('scan-manual'),
          text: trans.scanEnterManually,
          icon: Icons.edit_note,
          isFullWidth: true,
          isPrimary: false,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => CircularProgressIndicator(
    color: AppColors.themed3(
      context,
      defaultTheme: AppColors.primaryGold,
      dark: AppColors.primaryGold,
      light: AppColors.primaryGoldTextLight,
    ),
  );
}
