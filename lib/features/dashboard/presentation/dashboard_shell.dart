import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/backup_service.dart';
import '../../../shared/widgets/glass_bottom_nav.dart';
import '../../../shared/theme/app_page_transitions.dart';
import '../../../shared/theme/colors.dart';
import '../../accounts/presentation/screens/accounts_screen.dart';
import '../../transactions/presentation/screens/transactions_history_screen.dart';
import '../../transactions/presentation/screens/transaction_entry_screen.dart';
import '../../../core/providers/database_providers.dart';
import '../../accounts/presentation/screens/account_entry_screen.dart';
import '../../settings/presentation/screens/settings_screen.dart';
import '../../../shared/widgets/fab_button.dart';
import '../../../shared/widgets/transaction_speed_dial_fab.dart';
import '../../../shared/widgets/debt_speed_dial_fab.dart';
import '../../../core/providers/app_init_provider.dart';
import '../../../core/providers/locale_provider.dart';
import 'screens/dashboard_screen.dart';
import '../../../core/models/enums.dart';

import '../../budget/presentation/screens/budget_entry_screen.dart';
import '../../budget/presentation/providers/budget_provider.dart';
import '../../goals/presentation/screens/goal_entry_screen.dart';
import '../../goals/presentation/providers/goal_provider.dart';
import '../../investments/presentation/providers/investment_providers.dart';
import '../../investments/presentation/screens/investment_asset_entry_screen.dart';
import '../../wealth/presentation/screens/wealth_screen.dart';
import '../../debts/presentation/screens/debt_entry_screen.dart';
import '../../../shared/tour/tour_keys.dart';
import '../../../core/providers/nav_providers.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/services/analytics_service.dart';
import '../../transactions/presentation/providers/search_provider.dart';
import '../../feedback/presentation/founder_feedback_modal.dart';
import '../../feedback/services/founder_feedback_service.dart';
import '../../settings/providers/notification_settings_provider.dart';
import '../../../shared/widgets/premium_gate_modal.dart';
import '../../home_widgets/domain/home_widget_models.dart';
import '../../home_widgets/presentation/providers/home_widget_providers.dart';
import '../../home_widgets/services/home_widget_service.dart';

class DashboardShell extends ConsumerStatefulWidget {
  const DashboardShell({super.key});

  @override
  ConsumerState<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends ConsumerState<DashboardShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _currentIndex = 0;
  late final AnimationController _tabAnimController;
  late final CurvedAnimation _tabCurvedAnimation;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  late final AnimationController _fabPulseController;
  late final Animation<double> _fabPulseAnimation;
  bool _fabEverTapped = false;

  /// Tracks whether the transaction speed-dial is currently open so we can
  /// render a transparent barrier that dismisses it on outside tap.
  bool _speedDialOpen = false;
  /// Typed key for [TransactionSpeedDialFab] — allows the tour to call toggle().
  /// Separate from [TourKeys.fab] which is on the [KeyedSubtree] for spotlight positioning.
  final GlobalKey<TransactionSpeedDialFabState> _speedDialKey = TourKeys.speedDial;

  bool _debtDialOpen = false;
  final GlobalKey<DebtSpeedDialFabState> _debtDialKey = GlobalKey();
  StreamSubscription<HomeWidgetLaunchAction>? _widgetClickSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AnalyticsService.trackScreenView('Dashboard_Home');
    _tabAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _tabCurvedAnimation = CurvedAnimation(
      parent: _tabAnimController,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
    );
    _fadeAnimation = Tween<double>(begin: 0.18, end: 1.0).animate(
      _tabCurvedAnimation,
    );
    _slideAnimation = Tween<Offset>(begin: const Offset(0.035, 0), end: Offset.zero).animate(
      _tabCurvedAnimation,
    );
    _tabAnimController.value = 1.0; // Start fully visible

    _fabPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fabPulseAnimation = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _fabPulseController, curve: Curves.easeInOut),
    );

    _loadFabTappedState();

    // Show "Feedback from the Founder" modal on the 3rd app open, and once
    // more after 100 transactions — each at most once ever.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final trigger = await FounderFeedbackService.promptToShow(
        ref.read(transactionDaoProvider).countTransactionsAllProfiles,
      );
      if (trigger == null) return;
      if (!mounted) return;
      final locale = ref.read(localeProvider);
      showFounderFeedbackModal(
        context,
        isIndonesian: locale.languageCode == 'id',
        trigger: trigger,
      );
    });

    _scheduleAutoBackupAfterFrame();
    _initHomeWidgetListener();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_runAutoBackup());
    }
  }

  void _initHomeWidgetListener() {
    HomeWidgetService.init().then((_) {
      if (!mounted) return;
      _widgetClickSubscription =
          HomeWidgetService.widgetActionStream.listen((action) {
        if (mounted) {
          _executeHomeWidgetAction(action);
        }
      });
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pending = ref.read(pendingHomeWidgetActionProvider);
      if (pending != null) {
        ref.read(pendingHomeWidgetActionProvider.notifier).state = null;
        _executeHomeWidgetAction(pending);
      }
    });
  }

  void _executeHomeWidgetAction(HomeWidgetLaunchAction action) {
    // Refresh masked state in case the user toggled the eye icon natively
    ref.read(widgetAmountsMaskedProvider.notifier).reload();

    switch (action) {
      case HomeWidgetLaunchAction.addExpense:
        ref.read(categoriesStreamProvider);
        Navigator.push(
          context,
          AppRoutes.modal(
            builder: (_) => const TransactionEntryScreen(
              transactionType: TransactionType.expense,
            ),
          ),
        );
        break;
      case HomeWidgetLaunchAction.addIncome:
        ref.read(categoriesStreamProvider);
        Navigator.push(
          context,
          AppRoutes.modal(
            builder: (_) => const TransactionEntryScreen(
              transactionType: TransactionType.income,
            ),
          ),
        );
        break;
      case HomeWidgetLaunchAction.addTransfer:
        ref.read(categoriesStreamProvider);
        Navigator.push(
          context,
          AppRoutes.modal(
            builder: (_) => const TransactionEntryScreen(
              transactionType: TransactionType.transfer,
            ),
          ),
        );
        break;
      case HomeWidgetLaunchAction.openBudget:
        ref.read(wealthTabIndexProvider.notifier).state = 0;
        _onTabTap(3);
        break;
      case HomeWidgetLaunchAction.openOverview:
        _onTabTap(2);
        break;
      case HomeWidgetLaunchAction.togglePrivacy:
        ref.read(widgetAmountsMaskedProvider.notifier).toggle();
        break;
      case HomeWidgetLaunchAction.createBudget:
        // Land on Wealth → Budget so closing the form leaves the user there.
        ref.read(wealthTabIndexProvider.notifier).state = 0;
        _onTabTap(3);
        _openBudgetCreation();
        break;
    }
  }

  /// Opens the new-budget form, enforcing the free-tier budget limit.
  /// Shared by the Wealth FAB and the Budget Pulse home screen widget.
  Future<void> _openBudgetCreation() async {
    final premiumEnabled = ref.read(premiumEnabledProvider);
    final iapEnabled = ref.read(iapEnabledProvider);
    final isPremium = ref.read(premiumStatusProvider);
    final budgets = ref.read(budgetsWithSpendingProvider).valueOrNull ?? [];
    if (premiumEnabled && iapEnabled && !isPremium && budgets.length >= 3) {
      final trans = ref.read(translationsProvider);
      await showPremiumGateModal(
        context,
        ref,
        title: trans.premiumGateBudgetTitle,
        description: trans.premiumGateBudgetDesc,
      );
      return;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      AppRoutes.modal(
        builder: (context) => const BudgetEntryScreen(),
      ),
    );
  }

  Future<void> _loadFabTappedState() async {
    final prefs = await SharedPreferences.getInstance();
    final tapped = prefs.getBool('fab_first_tapped') ?? false;
    if (!mounted) return;
    if (tapped) {
      setState(() => _fabEverTapped = true);
    } else {
      _fabPulseController.repeat(reverse: true);
    }
  }

  Future<void> _onFabFirstTap() async {
    if (_fabEverTapped) return;
    setState(() => _fabEverTapped = true);
    _fabPulseController.stop();
    _fabPulseController.animateTo(1.0, duration: const Duration(milliseconds: 150));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fab_first_tapped', true);
  }

  void _scheduleAutoBackupAfterFrame() {
    // Fire-and-forget: run after first frame so no UI is blocked
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_runAutoBackup());
    });
  }

  Future<void> _runAutoBackup() async {
    if (!mounted) return;
    await ref.read(backupServiceProvider).triggerAutoBackupIfDue();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetClickSubscription?.cancel();
    _tabCurvedAnimation.dispose();
    _tabAnimController.dispose();
    _fabPulseController.dispose();
    super.dispose();
  }

  void _onTabTap(int index) {
    // Close speed-dials if open when switching tabs.
    if (_speedDialOpen) {
      _speedDialKey.currentState?.close();
    }
    if (_debtDialOpen) {
      _debtDialKey.currentState?.close();
    }
    if (index == _currentIndex) return;
    final direction = index > _currentIndex ? 1.0 : -1.0;
    setState(() {
      _currentIndex = index;
      _slideAnimation = Tween<Offset>(
        begin: Offset(direction * 0.035, 0),
        end: Offset.zero,
      ).animate(_tabCurvedAnimation);
    });
    _tabAnimController.forward(from: 0.0);
    // Keep the provider in sync so screens can gate their coach-mark tours.
    ref.read(shellTabIndexProvider.notifier).state = index;
  }

  final List<Widget> _screens = const [
    TransactionsHistoryScreen(), // 0: Transactions
    AccountsScreen(), // 1: Wallet (Accounts)
    DashboardScreen(), // 2: Overview (Dashboard)
    WealthScreen(), // 3: Wealth (Budget, Goals, Investment)
    SettingsScreen(), // 4: Settings
  ];

  void _onDebtDialSelected(int optionIndex) {
    // 0 = payable (I Owe), 1 = receivable (Owed to Me)
    const typeMap = [DebtType.payable, DebtType.receivable];
    final selectedType = typeMap[optionIndex];
    Navigator.push(
      context,
      AppRoutes.modal(
        builder: (context) => DebtEntryScreen(initialType: selectedType),
      ),
    );
  }

  void _onSpeedDialSelected(int optionIndex) {
    // Map option index to TransactionType:
    //   0 = Income, 1 = Expense, 2 = Transfer
    const typeMap = [
      TransactionType.income,
      TransactionType.expense,
      TransactionType.transfer,
    ];
    final selectedType = typeMap[optionIndex];

    // Pre-warm categories stream before navigating.
    ref.read(categoriesStreamProvider);

    Navigator.push(
      context,
      AppRoutes.modal(
        builder: (context) =>
            TransactionEntryScreen(transactionType: selectedType),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Trigger initialization (e.g. recurring transactions check)
    ref.watch(appInitProvider);
    // Keep daily budget alert notifications synchronized with active budgets
    ref.watch(budgetNotificationSyncProvider);
    // Keep Android & iOS Home Screen Widgets synchronized with active profile data
    ref.watch(homeWidgetSyncProvider);
    ref.listen<HomeWidgetLaunchAction?>(pendingHomeWidgetActionProvider, (prev, next) {
      if (next != null) {
        ref.read(pendingHomeWidgetActionProvider.notifier).state = null;
        _executeHomeWidgetAction(next);
      }
    });
    // Pre-warm categories and accounts streams so TransactionEntryScreen gets
    // immediate values instead of waiting for the first DB emission after navigation.
    ref.watch(categoriesStreamProvider);
    ref.watch(accountsStreamProvider);
    // Pre-warm transactions provider so data is ready before the user taps
    // the Transactions tab — avoids DB query + currency conversion competing
    // with the slide-in animation on first open.
    ref.watch(convertedFilteredTransactionsProvider);

    return Scaffold(
      extendBody: true, // Important for glass bottom nav
      body: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: AppColors.backgroundGradient(context),
            ),
          ),
          RepaintBoundary(
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: SlideTransition(
                position: _slideAnimation,
                child: _LazyIndexedStack(
                  index: _currentIndex < _screens.length ? _currentIndex : 0,
                  children: _screens,
                ),
              ),
            ),
          ),
          // Animated scrim barrier when a speed-dial is open.
          // Tapping it closes the dial without navigating anywhere.
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !(_speedDialOpen || _debtDialOpen),
              child: GestureDetector(
                onTap: () {
                  _speedDialKey.currentState?.close();
                  _debtDialKey.currentState?.close();
                },
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  color: (_speedDialOpen || _debtDialOpen)
                      ? Colors.black.withValues(alpha: 0.34)
                      : Colors.transparent,
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassBottomNav(
            key: TourKeys.bottomNav,
            currentIndex: _currentIndex,
            onTap: _onTabTap,
            items: [
              BottomNavItem(
                icon: PhosphorIconsRegular.receipt,
                activeIcon: PhosphorIconsFill.receipt,
                label: ref.watch(translationsProvider).navTransactions,
              ),
              BottomNavItem(
                icon: PhosphorIconsRegular.wallet,
                activeIcon: PhosphorIconsFill.wallet,
                label: ref.watch(translationsProvider).navWallet,
              ),
              BottomNavItem(
                icon: PhosphorIconsRegular.squaresFour,
                activeIcon: PhosphorIconsFill.squaresFour,
                label: ref.watch(translationsProvider).dashboardOverview,
              ),
              BottomNavItem(
                icon: PhosphorIconsRegular.chartLineUp,
                activeIcon: PhosphorIconsFill.chartLineUp,
                label: ref.watch(translationsProvider).navWealth,
              ),
              BottomNavItem(
                icon: PhosphorIconsRegular.gearSix,
                activeIcon: PhosphorIconsFill.gearSix,
                label: ref.watch(translationsProvider).navSettings,
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: _buildAnimatedFab(context),
    );
  }

  Widget _buildAnimatedFab(BuildContext context) {
    final fab = _getFab(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.bottomRight,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: animation,
            alignment: Alignment.bottomRight,
            child: child,
          ),
        );
      },
      child: fab ?? const SizedBox.shrink(key: ValueKey('fab_none')),
    );
  }

  Widget? _getFab(BuildContext context) {
    switch (_currentIndex) {
      case 0: // Transactions — speed-dial with Income / Expense / Transfer
        return KeyedSubtree(
          key: TourKeys.fab,
          child: AnimatedBuilder(
            animation: _fabPulseAnimation,
            builder: (context, child) => Transform.scale(
              scale: _fabEverTapped ? 1.0 : _fabPulseAnimation.value,
              child: child,
            ),
            child: TransactionSpeedDialFab(
              key: _speedDialKey,
              onSelected: (index) {
                _onFabFirstTap();
                _onSpeedDialSelected(index);
              },
              onOpenChanged: (isOpen) {
                if (isOpen) _onFabFirstTap();
                setState(() => _speedDialOpen = isOpen);
              },
            ),
          ),
        );
      case 1: // Wallet (Accounts)
        return KeyedSubtree(
          key: TourKeys.walletFab,
          child: FabButton(
            icon: Icons.add_card,
            onPressed: () async {
              final premiumEnabled = ref.read(premiumEnabledProvider);
              final iapEnabled = ref.read(iapEnabledProvider);
              final isPremium = ref.read(premiumStatusProvider);
              final accounts = ref.read(accountsStreamProvider).valueOrNull ?? [];
              if (premiumEnabled && iapEnabled && !isPremium && accounts.length >= 5) {
                final trans = ref.read(translationsProvider);
                await showPremiumGateModal(
                  context,
                  ref,
                  title: trans.premiumGateAccountTitle,
                  description: trans.premiumGateAccountDesc,
                );
                return;
              }
              if (!mounted) return;
              Navigator.push(
                context,
                AppRoutes.modal(
                  builder: (context) => const AccountEntryScreen(),
                ),
              );
            },
          ),
        );
      case 2: // Overview
        return null;
      case 3: // Wealth
        final wealthTab = ref.watch(wealthTabIndexProvider);
        if (wealthTab == 0) {
          return FabButton(
            key: const ValueKey('fab_wealth_budget'),
            icon: Icons.add,
            onPressed: _openBudgetCreation,
          );
        }
        if (wealthTab == 1) {
          return FabButton(
            key: const ValueKey('fab_wealth_goal'),
            icon: Icons.add,
            onPressed: () async {
              final premiumEnabled = ref.read(premiumEnabledProvider);
              final iapEnabled = ref.read(iapEnabledProvider);
              final isPremium = ref.read(premiumStatusProvider);
              final goals = ref.read(goalsWithProgressProvider).valueOrNull ?? [];
              if (premiumEnabled && iapEnabled && !isPremium && goals.length >= 3) {
                final trans = ref.read(translationsProvider);
                await showPremiumGateModal(
                  context,
                  ref,
                  title: trans.premiumGateGoalTitle,
                  description: trans.premiumGateGoalDesc,
                );
                return;
              }
              if (!mounted) return;
              Navigator.push(
                context,
                AppRoutes.modal(
                  builder: (context) => const GoalEntryScreen(),
                ),
              );
            },
          );
        }
        if (wealthTab == 2) {
          return KeyedSubtree(
            key: const ValueKey('fab_wealth_debt'),
            child: DebtSpeedDialFab(
              key: _debtDialKey,
              onSelected: _onDebtDialSelected,
              onOpenChanged: (isOpen) {
                setState(() => _debtDialOpen = isOpen);
              },
            ),
          );
        }
        if (wealthTab == 3) {
          return FabButton(
            key: const ValueKey('fab_wealth_invest'),
            icon: Icons.add,
            onPressed: () async {
              final premiumEnabled = ref.read(premiumEnabledProvider);
              final iapEnabled = ref.read(iapEnabledProvider);
              final isPremium = ref.read(premiumStatusProvider);
              final assets =
                  ref.read(investmentAssetsStreamProvider).valueOrNull ?? [];
              if (premiumEnabled &&
                  iapEnabled &&
                  !isPremium &&
                  assets.length >= kFreeInvestmentAssetLimit) {
                final trans = ref.read(translationsProvider);
                await showPremiumGateModal(
                  context,
                  ref,
                  title: trans.premiumGateInvestmentTitle,
                  description: trans.premiumGateInvestmentDesc,
                );
                return;
              }
              if (!mounted) return;
              Navigator.push(
                context,
                AppRoutes.modal(
                  builder: (context) => const InvestmentAssetEntryScreen(),
                ),
              );
            },
          );
        }
        return null;
      case 4: // Settings
        return null;
      default:
        return null;
    }
  }
}

/// An IndexedStack variant that builds each child only on first activation.
/// Once built, a child stays alive (same behaviour as IndexedStack thereafter).
class _LazyIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const _LazyIndexedStack({required this.index, required this.children});

  @override
  State<_LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<_LazyIndexedStack> {
  late final List<bool> _activated;

  @override
  void initState() {
    super.initState();
    _activated = List.generate(widget.children.length, (i) => i == widget.index);
  }

  @override
  void didUpdateWidget(_LazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_activated[widget.index]) {
      _activated[widget.index] = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: List.generate(widget.children.length, (i) {
        if (!_activated[i]) return const SizedBox.shrink();
        return widget.children[i];
      }),
    );
  }
}
