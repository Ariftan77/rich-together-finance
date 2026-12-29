import 'dart:math' as math;
import 'dart:ui' show FontFeature;
import '../../../../shared/utils/color_utils.dart';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/database/database.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../core/providers/profile_provider.dart';
import '../../../../core/models/enums.dart';
import '../../../../core/services/analytics_service.dart';
import '../../../../shared/theme/app_page_transitions.dart';
import '../../../../shared/theme/colors.dart';
import '../../../../shared/theme/app_theme_mode.dart';
import '../../../../shared/theme/theme_provider_widget.dart';
import '../../../../shared/widgets/glass_segmented_control.dart';
import '../../../../shared/widgets/pressable_scale.dart';
import '../../../../shared/widgets/sticky_action_bar.dart';

import '../../../../shared/utils/formatters.dart';

import '../../../../shared/widgets/calculator_bottom_sheet.dart';
import '../widgets/category_selector.dart';
import '../providers/highlight_provider.dart';
import '../widgets/add_category_dialog.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../core/services/recurring_service.dart';
import '../widgets/account_selector.dart';
import '../widgets/add_account_dialog.dart';
import '../../../../shared/widgets/category_icon_widget.dart';
import '../../../receipt_items/presentation/providers/item_providers.dart';
import '../../../receipt_items/presentation/providers/receipt_providers.dart';
import '../../../receipt_items/presentation/widgets/scan_receipt_entry_button.dart';
import '../../../receipt_items/presentation/widgets/transaction_items_section.dart';

class TransactionEntryScreen extends ConsumerStatefulWidget {
  final int? transactionId;  // If provided, edit mode
  /// When provided, pre-sets the transaction type before the first build,
  /// preventing an AnimatedSwitcher mid-animation setState during edit loads.
  final TransactionType? transactionType;

  // Pre-fill parameters used when duplicating a transaction
  final TransactionType? initialType;
  final int? initialAccountId;
  final int? initialCategoryId;
  final String? initialAmount;
  final String? initialNote;
  final String? initialTitle;

  const TransactionEntryScreen({
    super.key,
    this.transactionId,
    this.transactionType,
    this.initialType,
    this.initialAccountId,
    this.initialCategoryId,
    this.initialAmount,
    this.initialNote,
    this.initialTitle,
  });

  @override
  ConsumerState<TransactionEntryScreen> createState() => _TransactionEntryScreenState();
}

class _TransactionEntryScreenState extends ConsumerState<TransactionEntryScreen> {
  final _amountController = TextEditingController();
  final _titleController = TextEditingController();
  final _noteController = TextEditingController();
  
  TransactionType _selectedType = TransactionType.expense;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = TimeOfDay.now();
  int? _selectedAccountId;
  int? _selectedToAccountId;
  int? _selectedCategoryId;
  
  // Currency Conversion (background)
  
  // Suggested Titles
  List<String> _frequentTitles = [];
  String _titleFilter = '';

  // Raw amount value (without formatting)
  String _rawAmount = '';

  // Original values when editing (to correctly validate balance changes)
  double? _originalAmount;

  // Debt this transaction belongs to (null for non-debt rows and for legacy
  // debt rows created before the debtId link existed)
  int? _debtId;

  // Receipt photo of a scanned transaction, removed together with it.
  String? _receiptPhotoPath;

  // Item prices are read in the wallet's currency, so a transaction with
  // receipt items keeps a wallet of its original currency and stays an expense.
  Currency? _itemsCurrency;
  bool _hasItems = false;

  // Focus node for title field (to detect when user finishes typing)
  final _titleFocusNode = FocusNode();

  // Track if auto-select has been applied (only once per title)
  bool _autoSelectApplied = false;

  // Optional Transfer Fee ("Biaya Transfer") — only for new transfers
  double _transferFee = 0.0;
  int? _transferFeeCategoryId;
  bool _transferFeePrefLoaded = false;

  static const _typeOptions = [
    TransactionType.income,
    TransactionType.expense,
    TransactionType.transfer,
  ];

  @override
  void initState() {
    super.initState();
    AnalyticsService.trackScreenView('Transaction_Entry');
    _amountController.text = '0';  // Default to single zero

    // Pre-set the transaction type synchronously before the first build so that
    // edit mode never triggers AnimatedSwitcher mid-animation via setState.
    if (widget.transactionType != null) {
      _selectedType = widget.transactionType!;
    }

    // Apply pre-fill values from duplication (add mode only)
    if (widget.transactionId == null) {
      if (widget.initialType != null) {
        _selectedType = widget.initialType!;
      }
      if (widget.initialAccountId != null) {
        _selectedAccountId = widget.initialAccountId;
      }
      if (widget.initialCategoryId != null) {
        _selectedCategoryId = widget.initialCategoryId;
      }
      if (widget.initialAmount != null && widget.initialAmount!.isNotEmpty) {
        _rawAmount = widget.initialAmount!;
        // Amount display text will be set after accounts load, handled below
      }
      if (widget.initialNote != null) {
        _noteController.text = widget.initialNote!;
      }
      if (widget.initialTitle != null) {
        _titleController.text = widget.initialTitle!;
      }
    }

    // Filter bubbles as user types
    _titleController.addListener(_onTitleChanged);

    // Load remembered transfer fee category (new transactions only)
    if (widget.transactionId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadTransferFeeCategory();
      });
    }

    // Listen for title field focus loss to auto-select account/category (new only)
    if (widget.transactionId == null) {
      _titleFocusNode.addListener(_onTitleFocusChanged);
    }

    // Delay work until the page transition animation has completed so that
    // heavy operations don't compete with the incoming route animation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final route = ModalRoute.of(context);
      if (route?.animation?.isCompleted == true) {
        _loadFrequentTitles();
      } else {
        route?.animation?.addStatusListener((status) {
          if (status == AnimationStatus.completed) {
            _loadFrequentTitles();
          }
        });
      }
    });

    // Load transaction data if editing — wait for the route animation to finish
    // so the setState inside _loadTransaction doesn't compete with the slide-in.
    if (widget.transactionId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = ModalRoute.of(context);
        if (route?.animation?.isCompleted == true || route?.animation == null) {
          _loadTransaction();
        } else {
          route?.animation?.addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              _loadTransaction();
            }
          });
        }
      });
    } else {
      // Auto-open calculator for new transactions — wait for transition to finish
      // so the bottom sheet doesn't fight the page slide animation.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = ModalRoute.of(context);
        if (route?.animation?.isCompleted == true) {
          _autoOpenCalculator();
        } else {
          route?.animation?.addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              _autoOpenCalculator();
            }
          });
        }
      });
    }
  }

  String _transferFeePrefsKey(int? profileId) =>
      'transfer_fee_category_id_${profileId ?? 'default'}';

  Future<void> _loadTransferFeeCategory() async {
    if (_transferFeePrefLoaded) return;
    _transferFeePrefLoaded = true;
    try {
      final profileId = ref.read(activeProfileIdProvider);
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getInt(_transferFeePrefsKey(profileId));
      final categories = ref.read(categoriesStreamProvider).valueOrNull ??
          await ref.read(categoryDaoProvider).getCategoriesByType(CategoryType.expense);
      final expenseCats = categories
          .where((c) => c.type == CategoryType.expense && (profileId == null || c.profileId == profileId))
          .toList();

      int? chosenId;
      if (savedId != null && expenseCats.any((c) => c.id == savedId)) {
        chosenId = savedId;
      } else {
        final adminBank = _findAdminBankCategory(expenseCats);
        chosenId = adminBank?.id;
      }
      if (mounted && chosenId != null && _transferFeeCategoryId == null) {
        setState(() => _transferFeeCategoryId = chosenId);
      }
    } catch (_) {}
  }

  Category? _findAdminBankCategory(List<Category> expenseCats) {
    for (final c in expenseCats) {
      if (c.name.trim().toLowerCase() == 'admin bank') return c;
    }
    for (final c in expenseCats) {
      final n = c.name.trim().toLowerCase();
      if (n.contains('admin') && n.contains('bank')) return c;
    }
    return null;
  }

  Future<void> _persistTransferFeeCategory(int? profileId, int categoryId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_transferFeePrefsKey(profileId), categoryId);
    } catch (_) {}
  }

  Future<int> _resolveOrCreateTransferFeeCategory(int profileId) async {
    final dao = ref.read(categoryDaoProvider);
    final expenseCats = (await dao.getCategoriesByType(CategoryType.expense))
        .where((c) => c.profileId == profileId)
        .toList();

    if (_transferFeeCategoryId != null &&
        expenseCats.any((c) => c.id == _transferFeeCategoryId)) {
      return _transferFeeCategoryId!;
    }

    final existing = _findAdminBankCategory(expenseCats);
    if (existing != null) return existing.id;

    return dao.createCategory(
      CategoriesCompanion(
        profileId: drift.Value(profileId),
        name: const drift.Value('Admin Bank'),
        type: const drift.Value(CategoryType.expense),
        icon: const drift.Value('ph:bank'),
        color: const drift.Value('#60A5FA'),
        isSystem: const drift.Value(false),
        sortOrder: const drift.Value(999),
      ),
    );
  }

  Widget _buildTransferFeeSection({
    required BuildContext context,
    required List<Account> accounts,
    required List<Category> categories,
    required bool isLight,
  }) {
    final trans = ref.watch(translationsProvider);
    final showDecimal = ref.watch(showDecimalProvider);
    final currency = _getCurrency(accounts);
    final expenseCats =
        categories.where((c) => c.type == CategoryType.expense).toList();
    final selectedFeeCategory = _transferFeeCategoryId != null
        ? expenseCats.where((c) => c.id == _transferFeeCategoryId).firstOrNull
        : _findAdminBankCategory(expenseCats);

    final fieldBg = isLight
        ? Colors.black.withValues(alpha: 0.04)
        : Colors.white.withValues(alpha: 0.05);
    final fieldBorder = isLight
        ? Colors.black.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.15);
    final labelColor =
        isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6);
    final primaryText = isLight ? AppColors.textPrimaryLight : Colors.white;
    final hintColor =
        isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            trans.entryTransferFee.toUpperCase(),
            style: TextStyle(
              color: labelColor,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
        ),
        GestureDetector(
          onTap: () async {
            FocusScope.of(context).unfocus();
            final result = await CalculatorBottomSheet.show(
              context,
              initialValue: _transferFee > 0 ? _transferFee : null,
              currency: currency,
              showDecimal: showDecimal,
            );
            if (result != null && mounted) {
              setState(() => _transferFee = result);
            }
          },
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: fieldBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _transferFee > 0
                    ? AppColors.primaryGold.withValues(alpha: 0.5)
                    : fieldBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.receipt_long_outlined,
                  color: AppColors.primaryGold.withValues(alpha: 0.8),
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _transferFee > 0
                        ? '${currency.symbol} ${Formatters.formatCurrency(_transferFee, currency: currency, showDecimal: showDecimal)}'
                        : trans.entryTransferFeeHint,
                    style: TextStyle(
                      color: _transferFee > 0 ? primaryText : hintColor,
                      fontSize: 15,
                      fontWeight:
                          _transferFee > 0 ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
                if (_transferFee > 0)
                  GestureDetector(
                    onTap: () => setState(() => _transferFee = 0.0),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(Icons.close, color: hintColor, size: 18),
                    ),
                  ),
                Icon(
                  Icons.calculate_outlined,
                  color: AppColors.primaryGold.withValues(alpha: 0.55),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        if (_transferFee > 0) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              trans.entryTransferFeeCategory.toUpperCase(),
              style: TextStyle(
                color: labelColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
          ),
          GestureDetector(
            onTap: () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (modalContext) => Padding(
                  padding: EdgeInsets.only(
                    bottom: math.max(
                      MediaQuery.of(modalContext).viewInsets.bottom,
                      MediaQuery.of(modalContext).viewPadding.bottom,
                    ),
                  ),
                  child: CategorySelector(
                    categories: expenseCats,
                    selectedCategoryId: selectedFeeCategory?.id,
                    onCategorySelected: (id) {
                      if (id == null) return;
                      setState(() => _transferFeeCategoryId = id);
                      final profileId = ref.read(activeProfileIdProvider);
                      _persistTransferFeeCategory(profileId, id);
                    },
                    onAddNew: (searchText) async {
                      final name = searchText.trim();
                      final profileId = ref.read(activeProfileIdProvider);
                      if (profileId == null || name.isEmpty) return;
                      final newId = await ref.read(categoryDaoProvider).createCategory(
                        CategoriesCompanion(
                          profileId: drift.Value(profileId),
                          name: drift.Value(name),
                          type: const drift.Value(CategoryType.expense),
                          icon: const drift.Value('📦'),
                          color: const drift.Value('#BDC3C7'),
                          isSystem: const drift.Value(false),
                          sortOrder: const drift.Value(999),
                        ),
                      );
                      if (!mounted) return;
                      setState(() => _transferFeeCategoryId = newId);
                      _persistTransferFeeCategory(profileId, newId);
                    },
                  ),
                ),
              );
            },
            child: Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: fieldBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: fieldBorder),
              ),
              child: Row(
                children: [
                  if (selectedFeeCategory != null)
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: _parseCategoryColor(selectedFeeCategory.color),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: CategoryIconWidget(
                        iconString: selectedFeeCategory.icon,
                        size: 15,
                        color: primaryText,
                      ),
                    )
                  else
                    Icon(
                      Icons.account_balance_outlined,
                      color: AppColors.primaryGold.withValues(alpha: 0.8),
                      size: 20,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      selectedFeeCategory?.name ?? 'Admin Bank',
                      style: TextStyle(color: primaryText, fontSize: 15),
                    ),
                  ),
                  Icon(Icons.expand_more, color: hintColor),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Color _typeAccent(TransactionType type, bool isLight) {
    switch (type) {
      case TransactionType.income:
        return isLight ? AppColors.successLight : const Color(0xFF34D399);
      case TransactionType.expense:
        return isLight ? AppColors.errorLight : const Color(0xFFFB7185);
      case TransactionType.transfer:
        return isLight ? AppColors.infoLight : const Color(0xFF60A5FA);
      default:
        return isLight ? AppColors.primaryGoldTextLight : AppColors.primaryGold;
    }
  }

  Color _parseCategoryColor(String? hex) =>
      parseHexColor(hex).withValues(alpha: 0.2);

  Future<void> _loadTransaction() async {
    final dao = ref.read(transactionDaoProvider);
    final transaction = await dao.getTransactionById(widget.transactionId!);
    
    if (transaction != null && mounted) {
      // Get account to determine currency
      final accountDao = ref.read(accountDaoProvider);
      final account = await accountDao.getAccountById(transaction.accountId);
      if (!mounted) return;
      final Currency currency = account?.currency ?? ref.read(defaultCurrencyProvider);
      final showDecimal = ref.read(showDecimalProvider);

      setState(() {
        _selectedType = transaction.type;
        _selectedAccountId = transaction.accountId;
        _selectedCategoryId = transaction.categoryId;
        _selectedToAccountId = transaction.toAccountId;
        _selectedDate = transaction.date;
        _selectedTime = TimeOfDay.fromDateTime(transaction.date);
        _rawAmount = transaction.amount.toString();
        _originalAmount = transaction.amount;
        _debtId = transaction.debtId;
        _receiptPhotoPath = transaction.receiptPhotoPath;
        _itemsCurrency = currency;
        
        // Format amount
        _amountController.text = Formatters.formatCurrency(
          transaction.amount, 
          currency: currency, 
          showDecimal: showDecimal
        );

        _titleController.text = transaction.title ?? '';
        _noteController.text = transaction.note ?? '';
      });
    }
  }

  @override
  void dispose() {
    _titleFocusNode.removeListener(_onTitleFocusChanged);
    _titleFocusNode.dispose();
    _titleController.removeListener(_onTitleChanged);
    _amountController.dispose();
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _autoOpenCalculator() async {
    if (!mounted) return;
    final accountsAsync = ref.read(accountsStreamProvider);
    final accounts = accountsAsync.valueOrNull;
    final currency = accounts != null ? _getCurrency(accounts) : ref.read(defaultCurrencyProvider);
    final showDecimal = ref.read(showDecimalProvider);

    // If a pre-filled amount exists (e.g. from duplication), just format and display it
    // without opening the calculator automatically.
    final preFilledAmount = double.tryParse(_rawAmount) ?? 0.0;
    if (preFilledAmount > 0) {
      setState(() {
        _amountController.text = Formatters.formatCurrency(
          preFilledAmount,
          currency: currency,
          showDecimal: showDecimal,
        );
      });
      return;
    }

    final result = await CalculatorBottomSheet.show(
      context,
      initialValue: 0,
      currency: currency,
      showDecimal: showDecimal,
    );
    if (result != null && mounted) {
      setState(() {
        _rawAmount = result.toString();
        _amountController.text = Formatters.formatCurrency(
          result,
          currency: currency,
          showDecimal: showDecimal,
        );
      });
    }
  }

  void _onTitleFocusChanged() {
    if (!_titleFocusNode.hasFocus) {
      _autoSelectFromTitle(_titleController.text.trim());
    }
  }

  Future<void> _autoSelectFromTitle(String title) async {
    if (title.isEmpty) return;
    if (widget.transactionId != null) return; // edit mode, skip
    if (_autoSelectApplied && _selectedAccountId != null) return;

    final dao = ref.read(transactionDaoProvider);
    final profileId = ref.read(activeProfileIdProvider);

    // Auto-select account if not already selected
    if (_selectedAccountId == null) {
      final accountId = await dao.getMostUsedAccountForTitle(title, _selectedType, profileId: profileId);
      if (accountId != null && mounted) {
        setState(() => _selectedAccountId = accountId);
      }
    }

    // Auto-select category if not already selected (skip for transfers)
    if (_selectedCategoryId == null && _selectedType != TransactionType.transfer) {
      final categoryId = await dao.getMostUsedCategoryForTitle(title, _selectedType, profileId: profileId);
      if (categoryId != null && mounted) {
        setState(() => _selectedCategoryId = categoryId);
      }
    }

    _autoSelectApplied = true;
  }

  void _onTitleChanged() {
    final text = _titleController.text.trim();
    if (text != _titleFilter) {
      setState(() => _titleFilter = text);
      // Reset auto-select when title changes so it can re-trigger
      _autoSelectApplied = false;
    }
  }

  Future<void> _loadFrequentTitles() async {
    final profileId = ref.read(activeProfileIdProvider);
    final titles = await ref.read(transactionDaoProvider)
        .getMostFrequentTitlesByType(_selectedType, 100, profileId: profileId);
    if (mounted) {
      setState(() => _frequentTitles = titles);
    }
  }

  List<String> get _filteredTitles {
    if (_titleFilter.isEmpty) return _frequentTitles;
    final q = _titleFilter.toLowerCase();
    return _frequentTitles.where((t) => t.toLowerCase().contains(q)).toList();
  }

  bool _isSaving = false;

  Future<void> _saveTransaction() async {
    if (_isSaving) return;
    
    // Capture messenger and navigator early to avoid "deactivated widget" errors after async gaps
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    
    // Unfocus to prevent keyboard/focus issues during navigation
    FocusScope.of(context).unfocus();

    if (_selectedAccountId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please select an account')),
      );
      return;
    }
    
    if (_selectedType == TransactionType.transfer && _selectedToAccountId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please select a destination account')),
      );
      return;
    }
    
    if (_selectedType != TransactionType.transfer && _selectedCategoryId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please select a category')),
      );
      return;
    }

    final amount = double.tryParse(_rawAmount) ?? 0.0;
    if (amount <= 0) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please enter a valid amount')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final dao = ref.read(transactionDaoProvider);

      double? finalDestinationAmount;
      double? finalExchangeRate;

      // Check for cross-currency transfer
      if (_selectedType == TransactionType.transfer && _selectedToAccountId != null) {
        final accountDao = ref.read(accountDaoProvider);
        final fromAccount = await accountDao.getAccountById(_selectedAccountId!);
        final toAccount = await accountDao.getAccountById(_selectedToAccountId!);

        if (fromAccount != null && toAccount != null) {
           if (fromAccount.currency != toAccount.currency) {
              if (!mounted) return;
              
              // Always show dialog for cross-currency to ensure we get the correct receiving amount
              final destinationAmount = await _showConversionDialog(
                context, 
                amount, 
                fromAccount.currency, 
                toAccount.currency
              );

              if (destinationAmount == null) {
                if (mounted) {
                  setState(() => _isSaving = false);
                }
                return; // User cancelled
              }
              
              // EXPLICITLY set values
              finalDestinationAmount = destinationAmount;
              if (destinationAmount > 0) {
                finalExchangeRate = amount / destinationAmount;
                
                // Append rate note
                 final rateText = 'Rate: 1 ${toAccount.currency.code} = ${Formatters.formatNumber(finalExchangeRate)} ${fromAccount.currency.code}';
                if (!_noteController.text.contains('Rate:')) {
                   if (_noteController.text.isNotEmpty) {
                    _noteController.text += '\n$rateText';
                  } else {
                    _noteController.text = rateText;
                  }
                }
              }
           } else {
             // Same currency
             finalDestinationAmount = amount;
             finalExchangeRate = 1.0;
           }
        }
      }

      // If it is a transfer but NOT cross-currency (or accounts not loaded?), default to amount
      if (_selectedType == TransactionType.transfer && finalDestinationAmount == null) {
         finalDestinationAmount = amount;
         finalExchangeRate = 1.0;
      }
      
      // Update state for next time

      int? savedId;
      final transactionCompanion = TransactionsCompanion(
        profileId: ref.read(activeProfileIdProvider) != null ? drift.Value(ref.read(activeProfileIdProvider)!) : const drift.Value.absent(),
        accountId: drift.Value(_selectedAccountId!),
        categoryId: _selectedCategoryId != null ? drift.Value(_selectedCategoryId!) : const drift.Value.absent(),
        toAccountId: _selectedToAccountId != null ? drift.Value(_selectedToAccountId!) : const drift.Value.absent(),
        destinationAmount: finalDestinationAmount != null ? drift.Value(finalDestinationAmount) : const drift.Value.absent(),
        exchangeRate: finalExchangeRate != null ? drift.Value(finalExchangeRate) : const drift.Value.absent(),
        type: drift.Value(_selectedType),
        amount: drift.Value(amount),
        date: drift.Value(DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day, _selectedTime.hour, _selectedTime.minute)),
        title: drift.Value(_titleController.text),
        note: drift.Value(_noteController.text),
        createdAt: widget.transactionId == null ? drift.Value(DateTime.now()) : const drift.Value.absent(),
      );

      if (widget.transactionId != null) {
        // Update existing transaction
        await dao.updateTransaction(widget.transactionId!, transactionCompanion);
        savedId = widget.transactionId;
      } else {
        // Insert new transaction
        if (transactionCompanion.profileId.present) {
           final txProfileId = transactionCompanion.profileId.value;
           final txDate = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day, _selectedTime.hour, _selectedTime.minute);
           savedId = await dao.insertTransaction(transactionCompanion);

           // Optional Transfer Fee: creates a paired expense record
           if (_selectedType == TransactionType.transfer && _transferFee > 0) {
             final feeCatId = await _resolveOrCreateTransferFeeCategory(txProfileId);
             await _persistTransferFeeCategory(txProfileId, feeCatId);
             final trans = ref.read(translationsProvider);
             final transferTitle = _titleController.text.trim();
             await dao.insertTransaction(
               TransactionsCompanion(
                 profileId: drift.Value(txProfileId),
                 accountId: drift.Value(_selectedAccountId!),
                 categoryId: drift.Value(feeCatId),
                 type: const drift.Value(TransactionType.expense),
                 amount: drift.Value(_transferFee),
                 date: drift.Value(txDate),
                 title: drift.Value(trans.entryTransferFee),
                 note: transferTitle.isNotEmpty
                     ? drift.Value(transferTitle)
                     : const drift.Value.absent(),
                 createdAt: drift.Value(DateTime.now()),
               ),
             );
           }

           // TODO: Ideally only fire on the first ever transaction (count == 0
           // before insert). For now fires on every new transaction save.
           AnalyticsService.trackFirstTransactionAdded();
           final txCount = await dao.countAllTransactions(txProfileId);
           if (txCount >= 10) AnalyticsService.trackTenTransactionsAdded();
        } else {
           if (mounted) {
            messenger.showSnackBar(
              const SnackBar(content: Text('No active profile. Please set up a profile first.')),
            );
          }
          setState(() => _isSaving = false);
          return;
        }
      }
      
      if (mounted) {
        // Let the list flash the row that was just created / edited.
        if (savedId != null) {
          ref.read(transactionHighlightProvider.notifier).state =
              TransactionHighlight(id: savedId, at: DateTime.now());
        }
        HapticFeedback.mediumImpact();
        navigator.pop();
      }
    } catch (e) {


      if (mounted) {
        setState(() => _isSaving = false);
        messenger.showSnackBar(
          SnackBar(content: Text('Error saving transaction: $e')),
        );
      }
    }
  }


  Currency _getCurrency(List<Account> accounts) {
    if (_selectedAccountId == null) return ref.read(defaultCurrencyProvider);
    // Find account or default
    try {
      return accounts.firstWhere((a) => a.id == _selectedAccountId).currency;
    } catch (_) {
      return ref.read(defaultCurrencyProvider);
    }
  }

  Future<void> _selectDate() async {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light || (themeMode == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefault = themeMode == AppThemeMode.defaultTheme;
    final pickerSurface = isDefault ? const Color(0xFF221D10) : isLight ? Colors.white : const Color(0xFF0A0A0A);
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (context, child) {
        return Theme(
          data: isLight ? ThemeData.light().copyWith(
            colorScheme: ColorScheme.light(
              primary: AppColors.primaryGold,
              surface: pickerSurface,
            ),
          ) : ThemeData.dark().copyWith(
            colorScheme: ColorScheme.dark(
              primary: AppColors.primaryGold,
              surface: pickerSurface,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _selectTime() async {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light || (themeMode == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefault = themeMode == AppThemeMode.defaultTheme;
    final pickerSurface = isDefault ? const Color(0xFF221D10) : isLight ? Colors.white : const Color(0xFF0A0A0A);
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
      builder: (context, child) {
        return Theme(
          data: isLight ? ThemeData.light().copyWith(
            colorScheme: ColorScheme.light(
              primary: AppColors.primaryGold,
              surface: pickerSurface,
            ),
          ) : ThemeData.dark().copyWith(
            colorScheme: ColorScheme.dark(
              primary: AppColors.primaryGold,
              surface: pickerSurface,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _selectedTime = picked);
    }
  }

  /// The scan flow saved its own transaction: confirm and close this screen.
  void _onReceiptSaved(int _) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ref.read(translationsProvider).reviewSaved)),
    );
    Navigator.of(context).pop(true);
  }

  Future<void> _deleteTransaction() async {
    if (widget.transactionId == null) return;

    // Unfocus to prevent keyboard/focus issues during navigation
    FocusScope.of(context).unfocus();

    final navigator = Navigator.of(context);

    // Show confirmation dialog
    final themeModeDelete = AppThemeProvider.of(context);
    final isLightDelete = themeModeDelete == AppThemeMode.light || (themeModeDelete == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefaultDelete = themeModeDelete == AppThemeMode.defaultTheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDefaultDelete ? const Color(0xFF2D2416) : isLightDelete ? Colors.white : const Color(0xFF0A0A0A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
            const SizedBox(width: 12),
            Text(
              'Delete Transaction?',
              style: TextStyle(color: isLightDelete ? AppColors.textPrimaryLight : Colors.white, fontSize: 18),
            ),
          ],
        ),
        content: Text(
          'This action cannot be undone. The account balance will be updated accordingly.',
          style: TextStyle(color: isLightDelete ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              'Cancel',
              style: TextStyle(color: isLightDelete ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6)),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Delete',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final dao = ref.read(transactionDaoProvider);
      await dao.deleteTransaction(widget.transactionId!);
      // Only after the row (and its items) are gone; a missing file is fine
      // and a file error must not stop the debt clean-up below.
      try {
        await ref.read(receiptPhotoStoreProvider).delete(_receiptPhotoPath);
      } catch (_) {}

      final title = _titleController.text;
      final profileId = ref.read(activeProfileIdProvider);
      final debtDao = ref.read(debtDaoProvider);

      final isCreationTx = _selectedType == TransactionType.debtIn ||
          _selectedType == TransactionType.debtOut;
      final isPaymentTx = _selectedType == TransactionType.debtPaymentOut ||
          _selectedType == TransactionType.debtPaymentIn;

      if (_debtId != null) {
        // Precise path: the transaction points straight at its debt.
        if (isCreationTx) {
          // Creation row deleted → the debt goes with it, along with any
          // payments recorded against it (their balance impact is reversed
          // by removing them).
          await dao.deleteTransactionsByDebt(_debtId!);
          await debtDao.deleteDebt(_debtId!);
        } else if (isPaymentTx && _originalAmount != null) {
          // Settlement row deleted → restore exactly that debt's paid amount.
          await debtDao.reverseDebtPaymentById(_debtId!, _originalAmount!);
        }
      } else {
        // Legacy path: rows written before the debtId link, and group
        // payments, are still matched by title prefix + person name.

        // Debt settlement deleted → reverse paid amount on the debt
        const paymentPrefix = 'Debt Payment: ';
        const groupPaymentPrefix = 'Group Debt Payment: ';
        if (_originalAmount != null && profileId != null) {
          String? personName;
          if (title.startsWith(paymentPrefix)) {
            personName = title.substring(paymentPrefix.length).trim();
          } else if (title.startsWith(groupPaymentPrefix)) {
            personName = title.substring(groupPaymentPrefix.length).trim();
          }
          if (personName != null && personName.isNotEmpty) {
            await debtDao.reverseDebtPayment(profileId, personName, _originalAmount!);
          }
        }

        // Debt creation transaction deleted → delete the linked debt record
        const creationPrefix = 'Debt: ';
        if (isCreationTx && title.startsWith(creationPrefix) && profileId != null) {
          final personName = title.substring(creationPrefix.length).trim();
          if (personName.isNotEmpty) {
            final debtType = _selectedType == TransactionType.debtIn ? DebtType.payable : DebtType.receivable;
            final txDate = DateTime(
              _selectedDate.year, _selectedDate.month, _selectedDate.day,
              _selectedTime.hour, _selectedTime.minute,
            );
            final debt = await debtDao.findDebtByNameAndType(
              profileId, personName, debtType,
              accountId: _selectedAccountId,
              date: txDate,
            );
            if (debt != null) {
              await dao.deleteTransactionsByDebt(debt.id);
              await debtDao.deleteDebt(debt.id);
            }
          }
        }
      }
    } catch (e) {

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error deleting transaction: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    navigator.pop(true);
  }

  Future<void> _addNote() async {
    final trans = ref.read(translationsProvider);
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NoteSheet(
        initial: _noteController.text,
        title: _noteController.text.isEmpty ? trans.entryAddNote : trans.entryEditNote,
        hint: trans.entryNoteHint,
        cancelLabel: trans.cancel,
        saveLabel: trans.save,
      ),
    );

    // null = dismissed or cancelled: keep the note exactly as it was.
    if (result != null && mounted) {
      setState(() => _noteController.text = result);
    }
  }

  Future<double?> _showConversionDialog(
    BuildContext context, 
    double sourceAmount,
    Currency fromCurrency, 
    Currency toCurrency,
  ) async {
    final controller = TextEditingController();
    
    final themeModeConv = AppThemeProvider.of(context);
    final isLightConv = themeModeConv == AppThemeMode.light || (themeModeConv == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefaultConv = themeModeConv == AppThemeMode.defaultTheme;
    return showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: isDefaultConv ? const Color(0xFF1A1410) : isLightConv ? const Color(0xFFF8FAFC) : const Color(0xFF111111),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Currency Conversion', style: TextStyle(color: isLightConv ? AppColors.textPrimaryLight : Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sending: ${Formatters.formatCurrency(sourceAmount, currency: fromCurrency)}',
              style: TextStyle(color: isLightConv ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.7)),
            ),
            const SizedBox(height: 16),
            Text(
              'Amount Received in ${toCurrency.code}:', // e.g. USD
              style: TextStyle(color: isLightConv ? AppColors.textPrimaryLight : Colors.white, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: isLightConv ? AppColors.textPrimaryLight : Colors.white),
              decoration: InputDecoration(
                prefixText: '${toCurrency.symbol} ',
                prefixStyle: const TextStyle(color: AppColors.primaryGold),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: isLightConv ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.2)),
                ),
                focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColors.primaryGold),
                ),
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: isLightConv ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6))),
          ),
          ElevatedButton(
            onPressed: () {
              // Use robust parser based on target currency
              final amount = Formatters.parseCurrency(controller.text, currency: toCurrency);
              if (amount > 0) {
                Navigator.pop(context, amount);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGold,
              foregroundColor: Colors.black,
            ),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  String _getCurrencyPrefix(List<Account> accounts) {
    if (_selectedAccountId == null) return '${ref.read(defaultCurrencyProvider).code} ';
    final account = accounts.firstWhere((a) => a.id == _selectedAccountId);
    return '${account.currency.code} ';
  }

  void _switchType(TransactionType newType) {
    final oldIndex = _typeOptions.indexOf(_selectedType);
    final newIndex = _typeOptions.indexOf(newType);
    if (oldIndex == newIndex) return;
    if (_hasItems && newType != TransactionType.expense) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(ref.read(translationsProvider).itemsTypeLocked)));
      return;
    }
    setState(() {
      _selectedType = newType;
    });
    _loadFrequentTitles();
  }



  Future<void> _openAddAccountDialog({required bool isToAccount}) async {
    // Small delay so the bottom sheet fully closes before showing the dialog
    await Future.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;

    final newId = await showDialog<int>(
      context: context,
      builder: (ctx) => const AddAccountDialog(),
    );

    if (newId != null && mounted) {
      setState(() {
        if (isToAccount) {
          _selectedToAccountId = newId;
        } else {
          _selectedAccountId = newId;
        }
      });
    }
  }

  Widget _buildAccountSelector({
    required BuildContext context,
    required List<Account> accounts,
    required bool isToAccount,
    required String label,
  }) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light || (themeMode == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final selectedId = isToAccount ? _selectedToAccountId : _selectedAccountId;
    final selectedAccount = accounts.where((a) => a.id == selectedId).firstOrNull;
    final lockedCurrency = !isToAccount && _hasItems ? _itemsCurrency : null;
    final choices = lockedCurrency == null
        ? accounts
        : accounts.where((a) => a.currency == lockedCurrency).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
              color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
        ),
        GestureDetector(
          onTap: () {
            showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (modalContext) => Padding(
                padding: EdgeInsets.only(
                  bottom: math.max(
                    MediaQuery.of(modalContext).viewInsets.bottom,
                    MediaQuery.of(modalContext).viewPadding.bottom,
                  ),
                ),
                child: AccountSelector(
                  accounts: choices,
                  selectedAccountId: selectedId,
                  showDecimal: ref.read(showDecimalProvider),
                  onAccountSelected: (id) {
                    setState(() {
                      if (isToAccount) {
                        _selectedToAccountId = id;
                      } else {
                        _selectedAccountId = id;
                      }
                    });
                  },
                  // A new wallet could have another currency.
                  onAddNew: lockedCurrency != null
                      ? null
                      : () => _openAddAccountDialog(isToAccount: isToAccount),
                ),
              ),
            );
          },
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.15),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: AppColors.primaryGold.withValues(alpha: 0.8),
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    selectedAccount?.name ?? ref.read(translationsProvider).entrySelectAccount,
                    style: TextStyle(
                      color: selectedAccount != null
                          ? (isLight ? AppColors.textPrimaryLight : Colors.white)
                          : (isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4)),
                      fontSize: 15,
                    ),
                  ),
                ),
                Icon(
                  Icons.expand_more,
                  color: isLight ? const Color(0xFFCBD5E1) : Colors.white.withValues(alpha: 0.3),
                ),
              ],
            ),
          ),
        ),
        if (lockedCurrency != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 6),
            child: Text(
              ref.read(translationsProvider).itemsWalletCurrencyLocked(lockedCurrency.code),
              style: TextStyle(
                color: AppColors.adaptiveText(
                  context,
                  darkText: AppColors.textSecondary,
                  lightText: AppColors.textSecondaryLight,
                ),
                fontSize: 12,
              ),
            ),
          ),
      ],
    );
  }

// ... inside build method ...
                    // Account Selection
  @override
  Widget build(BuildContext context) {
    // Watch translations
    final trans = ref.watch(translationsProvider);
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light || (themeMode == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);

    final accountsAsync = ref.watch(accountsStreamProvider);
    final categoriesAsync = ref.watch(categoriesStreamProvider);
    _hasItems = widget.transactionId != null &&
        (ref.watch(transactionItemsProvider(widget.transactionId!)).valueOrNull?.isNotEmpty ?? false);

    return Scaffold(
      backgroundColor: Colors.transparent, // const Color(0xFF221D10),
      bottomNavigationBar: StickyActionBar(
        child: Container(
          width: double.infinity,
          height: 58,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryGold.withValues(alpha: 0.28),
                blurRadius: 20,
                spreadRadius: 0,
              ),
            ],
          ),
          child: ElevatedButton(
            onPressed: _isSaving ? null : _saveTransaction,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGold,
              foregroundColor: const Color(0xFF221D10),
              disabledBackgroundColor: AppColors.primaryGold.withValues(alpha: 0.75),
              disabledForegroundColor: const Color(0xFF221D10),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: animation, child: child),
              ),
              child: _isSaving
                  ? const SizedBox(
                      key: ValueKey('saving'),
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF221D10)),
                      ),
                    )
                  : Row(
                      key: const ValueKey('save'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.check_circle, size: 22),
                        const SizedBox(width: 10),
                        Text(
                          trans.entrySaveButton,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: AppColors.backgroundGradient(context),
        ),
        child: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: Icon(Icons.close, color: isLight ? AppColors.textPrimaryLight : Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Text(
                    widget.transactionId != null ? trans.entryTitleEdit : trans.entryTitleAdd,
                    style: TextStyle(
                      color: isLight ? AppColors.textPrimaryLight : Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.transactionId != null) // Only show in edit mode
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: _deleteTransaction,
                          tooltip: trans.delete,
                        ),
                      if (_selectedType == TransactionType.income || _selectedType == TransactionType.expense)
                        IconButton(
                          icon: Icon(Icons.content_copy, color: isLight ? AppColors.textPrimaryLight : Colors.white),
                          onPressed: _duplicateTransaction,
                          tooltip: ref.read(localeProvider).languageCode == 'id' ? 'Duplikat Transaksi' : 'Duplicate Transaction',
                        ),
                      if (_selectedType != TransactionType.transfer)
                        IconButton(
                          icon: Icon(Icons.repeat, color: isLight ? AppColors.textPrimaryLight : Colors.white),
                          onPressed: _showRecurringDialog,
                          tooltip: 'Set as Recurring',
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // Main Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    const SizedBox(height: 12),

                    // Amount Input Section
                    Column(
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 220),
                          style: TextStyle(
                            color: _typeAccent(_selectedType, isLight).withValues(alpha: 0.85),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 2,
                          ),
                          child: Text(trans.entryAmount),
                        ),
                        const SizedBox(height: 16),
                        accountsAsync.when(
                          data: (accounts) {
                            final prefix = _getCurrencyPrefix(accounts);
                            final currency = _getCurrency(accounts);
                            final showDecimal = ref.watch(showDecimalProvider);
                            final accent = _typeAccent(_selectedType, isLight);
                            return PressableScale(
                              pressedScale: 0.96,
                              haptic: PressHaptic.light,
                              onTap: () async {
                                // Dismiss any active keyboard
                                FocusScope.of(context).unfocus();

                                final currentAmount = double.tryParse(_rawAmount) ?? 0.0;
                                final result = await CalculatorBottomSheet.show(
                                  context,
                                  initialValue: currentAmount,
                                  currency: currency,
                                  showDecimal: showDecimal,
                                );
                                if (result != null && mounted) {
                                  setState(() {
                                    _rawAmount = result.toString();
                                    _amountController.text = Formatters.formatCurrency(
                                      result,
                                      currency: currency,
                                      showDecimal: showDecimal,
                                    );
                                  });
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    AnimatedDefaultTextStyle(
                                      duration: const Duration(milliseconds: 220),
                                      style: TextStyle(
                                        color: accent,
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      child: Text(prefix.trim()),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: _AnimatedAmount(
                                          value: double.tryParse(_rawAmount) ?? 0.0,
                                          currency: currency,
                                          showDecimal: showDecimal,
                                          style: TextStyle(
                                            color: (double.tryParse(_rawAmount) ?? 0.0) == 0
                                                ? (isLight ? const Color(0xFFCBD5E1) : Colors.white24)
                                                : (isLight ? AppColors.textPrimaryLight : Colors.white),
                                            fontSize: 34,
                                            fontWeight: FontWeight.w800,
                                            height: 1.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(
                                      Icons.calculate_outlined,
                                      color: accent.withValues(alpha: 0.65),
                                      size: 24,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                          loading: () => const CircularProgressIndicator(color: AppColors.primaryGold),
                          error: (_, _) => const Text('Error loading accounts'),
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // Transaction Type Segmented Control
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragEnd: (details) {
                        final currentIndex = _typeOptions.indexOf(_selectedType);
                        if (details.primaryVelocity != null && details.primaryVelocity! < -200) {
                          if (currentIndex < 2) _switchType(_typeOptions[currentIndex + 1]);
                        } else if (details.primaryVelocity != null && details.primaryVelocity! > 200) {
                          if (currentIndex > 0) _switchType(_typeOptions[currentIndex - 1]);
                        }
                      },
                      child: GlassSegmentedControl<TransactionType>(
                        value: _selectedType,
                        options: const [
                          TransactionType.income,
                          TransactionType.expense,
                          TransactionType.transfer,
                        ],
                        labels: [trans.entryTypeIncome, trans.entryTypeExpense, trans.entryTypeTransfer],
                        onChanged: _switchType,
                        highlightValue: TransactionType.expense,
                        accentColorBuilder: (t) => _typeAccent(t, isLight),
                      ),
                    ),

                    if (widget.transactionId == null &&
                        _selectedType == TransactionType.expense)
                      ScanReceiptEntryButton(onSaved: _onReceiptSaved),

                    const SizedBox(height: 20),

                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.02),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: Column(
                        key: ValueKey(_selectedType),
                        children: [
                          // Debt info banner (edit mode only)
                          if (widget.transactionId != null && (
                              _selectedType == TransactionType.debtIn ||
                              _selectedType == TransactionType.debtOut ||
                              _titleController.text.startsWith('Debt Payment: '))) ...[
                            Builder(builder: (context) {
                              final isCreation = _selectedType == TransactionType.debtIn || _selectedType == TransactionType.debtOut;
                              final title = _titleController.text;
                              final prefix = isCreation ? 'Debt: ' : 'Debt Payment: ';
                              final personName = title.startsWith(prefix)
                                  ? title.substring(prefix.length).trim()
                                  : title;
                              final typeLabel = _selectedType == TransactionType.debtIn
                                  ? trans.debtPayable
                                  : _selectedType == TransactionType.debtOut
                                      ? trans.debtReceivable
                                      : (isCreation ? '' : trans.debtSettle);

                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryGold.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.3)),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.account_balance_wallet_outlined,
                                        color: AppColors.primaryGold, size: 20),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            isCreation ? 'Debt Record' : 'Debt Payment',
                                            style: const TextStyle(
                                              color: AppColors.primaryGold,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            '$personName${typeLabel.isNotEmpty ? ' · $typeLabel' : ''}',
                                            style: TextStyle(
                                              color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.7),
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Edit debt details in the Debt module',
                                            style: TextStyle(
                                              color: isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4),
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 24),
                          ],

                          // Title Field
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 4, bottom: 8),
                                child: Text(
                                  trans.entryTitle.toUpperCase(),
                                  style: TextStyle(
                                    color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ),
                              Container(
                                height: 56,
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                decoration: BoxDecoration(
                                  color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.15),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.title,
                                      color: AppColors.primaryGold.withValues(alpha: 0.8),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: TextField(
                                        controller: _titleController,
                                        focusNode: _titleFocusNode,
                                        style: TextStyle(
                                          color: isLight ? AppColors.textPrimaryLight : Colors.white,
                                          fontSize: 15,
                                        ),
                                        decoration: InputDecoration(
                                          border: InputBorder.none,
                                          hintText: trans.entryTitleHint,
                                          hintStyle: TextStyle(
                                            color: isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4),
                                            fontSize: 15,
                                          ),
                                        ),
                                        onSubmitted: (_) {
                                          if (widget.transactionId == null) {
                                            _autoSelectFromTitle(_titleController.text.trim());
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Frequent Titles Suggestions (filtered by type + text input)
                              if (_filteredTitles.isNotEmpty)
                                Container(
                                  height: 36,
                                  margin: const EdgeInsets.only(top: 12),
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: _filteredTitles.length,
                                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                                    itemBuilder: (context, index) {
                                      final title = _filteredTitles[index];
                                      return GestureDetector(
                                        onTap: () {
                                          _titleController.text = title;
                                          _titleController.selection = TextSelection.fromPosition(
                                            TextPosition(offset: title.length),
                                          );
                                          // Auto-select account/category for new transactions
                                          if (widget.transactionId == null) {
                                            _autoSelectFromTitle(title);
                                          }
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          decoration: BoxDecoration(
                                            color: isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(18),
                                            border: Border.all(color: isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.1)),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            title,
                                            style: TextStyle(
                                              color: isLight ? AppColors.textPrimaryLight : Colors.white.withValues(alpha: 0.9),
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),

                          const SizedBox(height: 16),

                          // Category Dropdown
                          if (_selectedType != TransactionType.transfer)
                            categoriesAsync.when(
                              data: (categories) {
                                // Categories loaded

                                // Convert TransactionType to CategoryType
                                CategoryType? categoryType;
                                if (_selectedType == TransactionType.income) {
                                  categoryType = CategoryType.income;
                                } else if (_selectedType == TransactionType.expense) {
                                  categoryType = CategoryType.expense;
                                }

                                final filteredCategories = categoryType != null
                                    ? categories.where((c) => c.type == categoryType).toList()
                                    : <Category>[];

                                // Get selected category
                                final selectedCategory = filteredCategories
                                    .where((c) => c.id == _selectedCategoryId)
                                    .firstOrNull;

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                                      child: Text(
                                        trans.entryCategory.toUpperCase(),
                                        style: TextStyle(
                                          color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () {
                                        showModalBottomSheet(
                                          context: context,
                                          isScrollControlled: true,
                                          backgroundColor: Colors.transparent,
                                          builder: (modalContext) => Padding(
                                            padding: EdgeInsets.only(
                                              bottom: math.max(
                                                MediaQuery.of(modalContext).viewInsets.bottom,
                                                MediaQuery.of(modalContext).viewPadding.bottom,
                                              ),
                                            ),
                                            child: CategorySelector(
                                              categories: filteredCategories,
                                              selectedCategoryId: _selectedCategoryId,
                                              onCategorySelected: (id) {
                                                setState(() => _selectedCategoryId = id);
                                              },
                                              onAddNew: (searchText) async {
                                                // Safety check for category type
                                                final type = categoryType;
                                                if (type == null) return;

                                                // Direct create if search text is provided
                                                final name = searchText.trim();

                                                if (name.isNotEmpty) {
                                                  // Direct creation path
                                                  await _createNewCategory(name, type);
                                                } else {
                                                  // Fallback to dialog if no text entered
                                                  // Use parent 'context', not the disposed 'modalContext'
                                                  FocusScope.of(context).unfocus();
                                                  await Future.delayed(const Duration(milliseconds: 100));

                                                  if (!context.mounted) return;

                                                  final result = await showDialog<Map<String, dynamic>>(
                                                    context: context,
                                                    builder: (context) => AddCategoryDialog(
                                                      type: type,
                                                      initialName: '',
                                                    ),
                                                  );

                                                  if (context.mounted) {
                                                    FocusScope.of(context).unfocus();
                                                  }

                                                  if (result != null && result['name'] != null) {
                                                    await _createNewCategory(
                                                      result['name'] as String,
                                                      type,
                                                      icon: result['icon'] as String?,
                                                      color: result['color'] as String?,
                                                    );
                                                  }
                                                }
                                              },
                                            ),
                                          ),
                                        );
                                      },
                                      child: Container(
                                        height: 56,
                                        padding: const EdgeInsets.symmetric(horizontal: 16),
                                        decoration: BoxDecoration(
                                          color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.15),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            if (selectedCategory != null)
                                              Container(
                                                width: 32,
                                                height: 32,
                                                decoration: BoxDecoration(
                                                  color: _parseCategoryColor(selectedCategory.color),
                                                  shape: BoxShape.circle,
                                                ),
                                                alignment: Alignment.center,
                                                child: CategoryIconWidget(
                                                  iconString: selectedCategory.icon,
                                                  size: 16,
                                                  color: isLight ? AppColors.textPrimaryLight : Colors.white,
                                                ),
                                              )
                                            else
                                              Icon(
                                                Icons.category_outlined,
                                                color: AppColors.primaryGold.withValues(alpha: 0.8),
                                                size: 20,
                                              ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Text(
                                                selectedCategory?.name ?? trans.entrySelectCategory,
                                                style: TextStyle(
                                                  color: selectedCategory != null
                                                      ? (isLight ? AppColors.textPrimaryLight : Colors.white)
                                                      : (isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4)),
                                                  fontSize: 15,
                                                ),
                                              ),
                                            ),
                                            Icon(
                                              Icons.expand_more,
                                              color: isLight ? const Color(0xFFCBD5E1) : Colors.white.withValues(alpha: 0.3),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                              loading: () => const CircularProgressIndicator(color: AppColors.primaryGold),
                              error: (_, _) => const Text('Error loading categories'),
                            ),

                          if (_selectedType != TransactionType.transfer)
                            const SizedBox(height: 16),

                          // Account Selection
                          accountsAsync.when(
                            data: (accounts) {
                              return Column(
                                children: [
                                  _buildAccountSelector(
                                    context: context,
                                    accounts: accounts,
                                    isToAccount: false,
                                    label: _selectedType == TransactionType.transfer ? trans.entryFromAccount : trans.entryAccount,
                                  ),
                                  if (_selectedType == TransactionType.transfer) ...[
                                    const SizedBox(height: 16),
                                    _buildAccountSelector(
                                      context: context,
                                      accounts: accounts,
                                      isToAccount: true,
                                      label: trans.entryToAccount,
                                    ),
                                    if (widget.transactionId == null) ...[
                                      const SizedBox(height: 16),
                                      _buildTransferFeeSection(
                                        context: context,
                                        accounts: accounts,
                                        categories: categoriesAsync.valueOrNull ?? const [],
                                        isLight: isLight,
                                      ),
                                    ],
                                  ],
                                ],
                              );
                            },
                            loading: () => const CircularProgressIndicator(color: AppColors.primaryGold),
                            error: (_, _) => const Text('Error loading accounts'),
                          ),

                          const SizedBox(height: 16),

                          // Date and Time Row
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: GestureDetector(
                                  onTap: _selectDate,
                                  child: Container(
                                    height: 56,
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                    decoration: BoxDecoration(
                                      color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.15),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.calendar_today,
                                          color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                                          size: 16,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          DateFormat.yMMMd(ref.watch(localeProvider).languageCode).format(_selectedDate),
                                          style: TextStyle(
                                            color: isLight ? AppColors.textPrimaryLight : Colors.white,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: GestureDetector(
                                  onTap: _selectTime,
                                  child: Container(
                                    height: 56,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    decoration: BoxDecoration(
                                      color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.15),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.access_time,
                                          color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _selectedTime.format(context),
                                          style: TextStyle(
                                            color: isLight ? AppColors.textPrimaryLight : Colors.white,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          // Note Row
                          GestureDetector(
                            onTap: _addNote,
                            child: Container(
                              height: 56,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              decoration: BoxDecoration(
                                color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.15),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.edit_note,
                                    color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _noteController.text.isEmpty ? trans.entryAddNote : _noteController.text,
                                      style: TextStyle(
                                        color: _noteController.text.isEmpty
                                            ? (isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6))
                                            : (isLight ? AppColors.textPrimaryLight : Colors.white),
                                        fontSize: 14,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Receipt photo + line items of a scanned transaction
                          if (widget.transactionId != null)
                            TransactionItemsSection(
                              transactionId: widget.transactionId!,
                              currency: _getCurrency(accountsAsync.valueOrNull ?? const []),
                              photoPath: _receiptPhotoPath,
                            ),

                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Future<void> _duplicateTransaction() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final isId = ref.read(localeProvider).languageCode == 'id';

    // Pre-flight validation
    if (_selectedAccountId == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(isId ? 'Pilih akun terlebih dahulu' : 'Please select an account')),
      );
      return;
    }

    if (_selectedType != TransactionType.transfer && _selectedCategoryId == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(isId ? 'Pilih kategori terlebih dahulu' : 'Please select a category')),
      );
      return;
    }

    final amount = double.tryParse(_rawAmount) ?? 0.0;
    if (amount <= 0) {
      messenger.showSnackBar(
        SnackBar(content: Text(isId ? 'Masukkan jumlah yang valid' : 'Please enter a valid amount')),
      );
      return;
    }

    // Confirmation dialog
    final themeModeDup = AppThemeProvider.of(context);
    final isLightDup = themeModeDup == AppThemeMode.light || (themeModeDup == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefaultDup = themeModeDup == AppThemeMode.defaultTheme;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDefaultDup ? const Color(0xFF2D2416) : isLightDup ? Colors.white : const Color(0xFF0A0A0A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.content_copy, color: AppColors.primaryGold, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                isId ? 'Duplikat Transaksi' : 'Duplicate Transaction',
                style: TextStyle(
                  color: isLightDup ? AppColors.textPrimaryLight : Colors.white,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          isId
              ? 'Transaksi saat ini akan disimpan, lalu salinannya akan dibuka untuk Anda tinjau.'
              : 'Current transaction will be saved, then a copy will be opened for you to review.',
          style: TextStyle(
            color: isLightDup ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.8),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              isId ? 'Batal' : 'Cancel',
              style: TextStyle(
                color: isLightDup ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGold,
              foregroundColor: const Color(0xFF1A1410),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(
              isId ? 'Duplikat' : 'Duplicate',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isSaving = true);

    try {
      final dao = ref.read(transactionDaoProvider);
      final profileId = ref.read(activeProfileIdProvider);

      if (profileId == null) {
        if (mounted) {
          setState(() => _isSaving = false);
          messenger.showSnackBar(
            SnackBar(content: Text(isId ? 'Tidak ada profil aktif.' : 'No active profile. Please set up a profile first.')),
          );
        }
        return;
      }

      double? finalDestinationAmount;
      double? finalExchangeRate;

      // Handle cross-currency transfer destination amount
      if (_selectedType == TransactionType.transfer && _selectedToAccountId != null) {
        final accountDao = ref.read(accountDaoProvider);
        final fromAccount = await accountDao.getAccountById(_selectedAccountId!);
        final toAccount = await accountDao.getAccountById(_selectedToAccountId!);

        if (fromAccount != null && toAccount != null) {
          if (fromAccount.currency != toAccount.currency) {
            if (!mounted) return;
            final destinationAmount = await _showConversionDialog(
              context,
              amount,
              fromAccount.currency,
              toAccount.currency,
            );
            if (destinationAmount == null) {
              if (mounted) setState(() => _isSaving = false);
              return;
            }
            finalDestinationAmount = destinationAmount;
            if (destinationAmount > 0) {
              finalExchangeRate = amount / destinationAmount;
            }
          } else {
            finalDestinationAmount = amount;
            finalExchangeRate = 1.0;
          }
        }
      }

      if (_selectedType == TransactionType.transfer && finalDestinationAmount == null) {
        finalDestinationAmount = amount;
        finalExchangeRate = 1.0;
      }

      // Save current transaction to DB
      final transactionCompanion = TransactionsCompanion(
        profileId: drift.Value(profileId),
        accountId: drift.Value(_selectedAccountId!),
        categoryId: _selectedCategoryId != null ? drift.Value(_selectedCategoryId!) : const drift.Value.absent(),
        toAccountId: _selectedToAccountId != null ? drift.Value(_selectedToAccountId!) : const drift.Value.absent(),
        destinationAmount: finalDestinationAmount != null ? drift.Value(finalDestinationAmount) : const drift.Value.absent(),
        exchangeRate: finalExchangeRate != null ? drift.Value(finalExchangeRate) : const drift.Value.absent(),
        type: drift.Value(_selectedType),
        amount: drift.Value(amount),
        date: drift.Value(DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day, _selectedTime.hour, _selectedTime.minute)),
        title: drift.Value(_titleController.text),
        note: drift.Value(_noteController.text),
        createdAt: widget.transactionId == null ? drift.Value(DateTime.now()) : const drift.Value.absent(),
      );

      if (widget.transactionId != null) {
        await dao.updateTransaction(widget.transactionId!, transactionCompanion);
      } else {
        await dao.insertTransaction(transactionCompanion);
        AnalyticsService.trackFirstTransactionAdded();
        final txCount = await dao.countAllTransactions(profileId);
        if (txCount >= 10) AnalyticsService.trackTenTransactionsAdded();
            }

      if (!mounted) return;

      // Push new entry screen pre-filled with current data, date reset to today
      navigator.pushReplacement(
        AppRoutes.modal(
          builder: (_) => TransactionEntryScreen(
            initialType: _selectedType,
            initialAccountId: _selectedAccountId,
            initialCategoryId: _selectedCategoryId,
            initialAmount: _rawAmount,
            initialNote: _noteController.text,
            initialTitle: _titleController.text,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        messenger.showSnackBar(
          SnackBar(content: Text(isId ? 'Gagal menduplikat transaksi: $e' : 'Error duplicating transaction: $e')),
        );
      }
    }
  }

  Future<void> _showRecurringDialog() async {
    final messenger = ScaffoldMessenger.of(context);

    if (_selectedAccountId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please select an account')),
      );
      return;
    }

    if (_selectedCategoryId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please select a category')),
      );
      return;
    }

    final amount = double.tryParse(_rawAmount) ?? 0.0;
    if (amount <= 0) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please enter a valid amount')),
      );
      return;
    }

    final selectedFrequency = await showDialog<RecurringFrequency>(
      context: context,
      builder: (context) => _RecurringFrequencyDialog(
        initialDate: _selectedDate,
        transactionTitle: _titleController.text,
      ),
    );

    if (selectedFrequency == null) return;

    await _createRecurringEntry(selectedFrequency);
  }

  Future<void> _createRecurringEntry(RecurringFrequency frequency) async {
    final messenger = ScaffoldMessenger.of(context);
    final profileId = ref.read(activeProfileIdProvider);

    if (profileId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No active profile. Please set up a profile first.')),
      );
      return;
    }

    final amount = double.tryParse(_rawAmount) ?? 0.0;
    final name = _titleController.text.trim().isNotEmpty
        ? _titleController.text.trim()
        : '${_selectedType.displayName} - ${Formatters.formatNumber(amount)}';

    try {
      final recurringDao = ref.read(recurringDaoProvider);
      final nextDate = recurringDao.calculateNextDate(_selectedDate, frequency);
      await recurringDao.createRecurring(
        RecurringCompanion.insert(
          profileId: profileId,
          name: name,
          type: _selectedType,
          amount: amount,
          accountId: _selectedAccountId!,
          categoryId: drift.Value(_selectedCategoryId),
          frequency: frequency,
          nextDate: nextDate,
          createdAt: DateTime.now(),
        ),
      );

      // If the start date is in the past, immediately generate due transactions
      if (nextDate.isBefore(DateTime.now())) {
        await ref.read(recurringServiceProvider).checkAndGenerateRecurringTransactions();
      }

      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.repeat, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Text('Recurring ${frequency.displayName.toLowerCase()} transaction created'),
              ],
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {

      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Error creating recurring: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _createNewCategory(String name, CategoryType type, {String? icon, String? color}) async {
    try {
      final dao = ref.read(categoryDaoProvider);
      final profileId = ref.read(activeProfileIdProvider);
      if (profileId == null) return;

      // Check for existing category with same name (case-insensitive) and type
      final allByType = await dao.getCategoriesByType(type);
      final trimmedName = name.trim();
      Category? existing;
      for (final c in allByType) {
        if (c.profileId == profileId &&
            c.name.toLowerCase() == trimmedName.toLowerCase()) {
          existing = c;
          break;
        }
      }

      if (existing != null) {
        setState(() {
          _selectedCategoryId = existing!.id;
        });
        return;
      }

      final newCategoryId = await dao.createCategory(
        CategoriesCompanion(
          profileId: drift.Value(profileId),
          name: drift.Value(trimmedName),
          type: drift.Value(type),
          icon: drift.Value(icon ?? '📦'),
          color: drift.Value(color ?? '#BDC3C7'),
          isSystem: const drift.Value(false),
          sortOrder: const drift.Value(999),
        ),
      );

      setState(() {
        _selectedCategoryId = newCategoryId;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ref.read(translationsProvider).entryCategoryCreated),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }
}

class _RecurringFrequencyDialog extends StatefulWidget {
  final DateTime initialDate;
  final String transactionTitle;

  const _RecurringFrequencyDialog({
    required this.initialDate,
    required this.transactionTitle,
  });

  @override
  State<_RecurringFrequencyDialog> createState() => _RecurringFrequencyDialogState();
}

class _RecurringFrequencyDialogState extends State<_RecurringFrequencyDialog> {
  RecurringFrequency _frequency = RecurringFrequency.monthly;

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = themeMode == AppThemeMode.light || (themeMode == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    final isDefault = themeMode == AppThemeMode.defaultTheme;
    return Dialog(
      backgroundColor: isDefault ? const Color(0xFF2D2416) : isLight ? Colors.white : const Color(0xFF0A0A0A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.repeat, color: AppColors.primaryGold, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Set as Recurring',
                    style: TextStyle(
                      color: isLight ? AppColors.textPrimaryLight : Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (widget.transactionTitle.isNotEmpty)
              Text(
                '"${widget.transactionTitle}"',
                style: TextStyle(
                  color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                  fontSize: 14,
                  fontStyle: FontStyle.italic,
                ),
              ),
            const SizedBox(height: 20),
            Text(
              'FREQUENCY',
              style: TextStyle(
                color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: RecurringFrequency.values.map((freq) {
                final isSelected = _frequency == freq;
                return GestureDetector(
                  onTap: () => setState(() => _frequency = freq),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.primaryGold
                          : (isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primaryGold
                            : (isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.15)),
                      ),
                    ),
                    child: Text(
                      freq.displayName,
                      style: TextStyle(
                        color: isSelected
                            ? const Color(0xFF1A1410)
                            : (isLight ? AppColors.textPrimaryLight : Colors.white.withValues(alpha: 0.8)),
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  color: isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.4),
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Starts from ${DateFormat.yMMMd().format(widget.initialDate)}',
                    style: TextStyle(
                      color: isLight ? const Color(0xFF94A3B8) : Colors.white.withValues(alpha: 0.5),
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: isLight ? const Color(0xFF64748B) : Colors.white.withValues(alpha: 0.6),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, _frequency),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: AppColors.primaryGold,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Confirm',
                      style: TextStyle(
                        color: Color(0xFF1A1410),
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the amount and counts up / down to a new value when it changes
/// (e.g. after the calculator closes) instead of snapping.
class _AnimatedAmount extends StatelessWidget {
  final double value;
  final Currency currency;
  final bool showDecimal;
  final TextStyle style;

  const _AnimatedAmount({
    required this.value,
    required this.currency,
    required this.showDecimal,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(
        Formatters.formatCurrency(v, currency: currency, showDecimal: showDecimal),
        maxLines: 1,
        textAlign: TextAlign.center,
        style: style.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Bottom sheet for the transaction note. Edits a private copy so cancelling
/// or swiping the sheet away leaves the existing note untouched.
class _NoteSheet extends StatefulWidget {
  final String initial;
  final String title;
  final String hint;
  final String cancelLabel;
  final String saveLabel;

  const _NoteSheet({
    required this.initial,
    required this.title,
    required this.hint,
    required this.cancelLabel,
    required this.saveLabel,
  });

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = AppThemeProvider.of(context);
    final isLight = AppThemeProvider.isLightMode(context);
    final isDefault = themeMode == AppThemeMode.defaultTheme;
    final bg = isDefault
        ? const Color(0xFF1A1A2E)
        : isLight
            ? const Color(0xFFF8FAFC)
            : const Color(0xFF0A0A0A);
    final textColor = isLight ? AppColors.textPrimaryLight : Colors.white;
    final muted = isLight
        ? const Color(0xFF64748B)
        : Colors.white.withValues(alpha: 0.6);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          math.max(16, MediaQuery.of(context).viewPadding.bottom + 8),
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isLight
                      ? Colors.black.withValues(alpha: 0.15)
                      : Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              widget.title,
              style: TextStyle(
                color: textColor,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: isLight
                    ? Colors.black.withValues(alpha: 0.04)
                    : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isLight
                      ? Colors.black.withValues(alpha: 0.12)
                      : Colors.white.withValues(alpha: 0.15),
                ),
              ),
              child: TextField(
                controller: _controller,
                autofocus: true,
                minLines: 3,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: textColor, fontSize: 15),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: widget.hint,
                  hintStyle: TextStyle(
                    color: isLight
                        ? const Color(0xFF94A3B8)
                        : Colors.white.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      widget.cancelLabel,
                      style: TextStyle(
                        color: muted,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, _controller.text),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: AppColors.primaryGold,
                      foregroundColor: const Color(0xFF1A1410),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      widget.saveLabel,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
