import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/models/receipt_draft.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/profile_provider.dart';
import 'receipt_providers.dart';

/// Everything the review screen edits before the receipt is saved.
class ReceiptReviewState {
  final ReceiptDraft draft;
  final int? accountId;
  final Uint8List? photo;
  final bool savePhoto;

  const ReceiptReviewState({
    required this.draft,
    this.accountId,
    this.photo,
    this.savePhoto = false,
  });

  ReceiptReviewState copyWith({
    ReceiptDraft? draft,
    Object? accountId = _unset,
  }) => ReceiptReviewState(
    draft: draft ?? this.draft,
    accountId: identical(accountId, _unset)
        ? this.accountId
        : accountId as int?,
    photo: photo,
    savePhoto: savePhoto,
  );
}

const Object _unset = Object();

/// Wallets the receipt may be saved into: same currency as the receipt.
List<Account> walletsForCurrency(Currency currency, List<Account> accounts) =>
    accounts.where((a) => a.currency == currency).toList();

/// Save needs a wallet in the receipt's currency and a positive total.
bool canSave(ReceiptReviewState state, List<Account> accounts) {
  final id = state.accountId;
  if (id == null || state.draft.total <= 0) return false;
  // Like manual entry, an expense needs a category (existing or new).
  final hasCategory = state.draft.categoryId != null ||
      (state.draft.newCategoryName?.trim().isNotEmpty ?? false);
  if (!hasCategory) return false;
  final account = accounts.where((a) => a.id == id).firstOrNull;
  return account != null && account.currency == state.draft.currency;
}

/// The scanned draft the review screen starts from. Overridden in the
/// ProviderScope that hosts [ReceiptReviewScreen].
final receiptReviewSeedProvider = Provider<ReceiptReviewState>(
  (ref) =>
      throw UnimplementedError('receiptReviewSeedProvider must be overridden'),
);

final receiptReviewControllerProvider =
    NotifierProvider.autoDispose<ReceiptReviewController, ReceiptReviewState>(
      ReceiptReviewController.new,
      dependencies: [receiptReviewSeedProvider],
    );

class ReceiptReviewController extends AutoDisposeNotifier<ReceiptReviewState> {
  @override
  ReceiptReviewState build() => ref.watch(receiptReviewSeedProvider);

  void setAccount(int? accountId) =>
      state = state.copyWith(accountId: accountId);

  /// A wallet in the old currency no longer fits, so the choice is cleared.
  void setCurrency(Currency currency) {
    if (currency == state.draft.currency) return;
    state = state.copyWith(
      draft: state.draft.copyWith(currency: currency),
      accountId: null,
    );
  }

  void setTitle(String title) => state = state.copyWith(
    draft: state.draft.copyWith(
      title: clampText(title.trim(), kReceiptTitleMaxLength),
      titleIsExisting: false,
    ),
  );

  /// Picks an existing category; drops any AI-suggested new one.
  void setCategory(int categoryId) => state = state.copyWith(
    draft: state.draft.copyWith(
      categoryId: categoryId,
      newCategoryName: null,
      newCategoryParentId: null,
    ),
  );

  /// Category created on save, not before.
  void setNewCategory(String name) {
    final trimmed = clampText(name.trim(), kCategoryNameMaxLength);
    if (trimmed.isEmpty) return;
    state = state.copyWith(
      draft: state.draft.copyWith(
        categoryId: null,
        newCategoryName: trimmed,
        newCategoryParentId: null,
      ),
    );
  }

  void setDate(DateTime date) =>
      state = state.copyWith(draft: state.draft.copyWith(date: date));

  void setTotal(double total) =>
      state = state.copyWith(draft: state.draft.copyWith(total: total));

  void updateItem(int index, DraftItem item) {
    final items = [...state.draft.items];
    if (index < 0 || index >= items.length) return;
    items[index] = item.copyWith(name: clampText(item.name, kItemNameMaxLength));
    state = state.copyWith(draft: state.draft.copyWith(items: items));
  }

  void removeItem(int index) {
    final items = [...state.draft.items];
    if (index < 0 || index >= items.length) return;
    items.removeAt(index);
    state = state.copyWith(draft: state.draft.copyWith(items: items));
  }

  /// Writes the photo (if kept) then the receipt in one DB transaction.
  /// Returns the new transaction id, or null when no wallet/profile is set.
  /// If the DB write fails the photo file is removed and the error rethrown.
  Future<int?> save() async {
    final profileId = ref.read(activeProfileIdProvider);
    final accountId = state.accountId;
    if (profileId == null || accountId == null) return null;

    final photoStore = ref.read(receiptPhotoStoreProvider);
    final itemDao = ref.read(itemDaoProvider);
    final draft = state.draft;
    final photo = state.photo;

    String? photoPath;
    if (state.savePhoto && photo != null) {
      photoPath = await photoStore.save(photo);
    }
    try {
      return await itemDao.saveScannedReceipt(
        profileId: profileId,
        accountId: accountId,
        draft: draft,
        receiptPhotoPath: photoPath,
      );
    } catch (_) {
      try {
        await photoStore.delete(photoPath);
      } catch (_) {
        // The DB error is the one worth surfacing.
      }
      rethrow;
    }
  }
}
