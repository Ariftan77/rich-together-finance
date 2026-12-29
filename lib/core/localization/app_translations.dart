abstract class AppTranslations {
  // Navigation
  String get navDashboard;
  String get navTransactions;
  String get navWallet;
  String get navSettings;
  String get navReports;
  
  String get dashboardTitle;
  String get dashboardOverview;
  String get dashboardTotalBalance;
  String get dashboardNetWorth;
  String get dashboardIncome;
  String get dashboardExpense;
  String get recentTransactions;
  String get viewAll;
  String get noTransactions;
  // Common
  String get ok;
  String get cancel;
  String get save;
  String get delete;
  String get edit;
  String get search;
  String get error;
  String get success;
  String get loading;
  String get commonSearch;
  String get commonToday;
  String get commonYesterday;
  String get commonThisMonth;
  String get commonPastDue;
  String get commonDueToday;
  String get commonDaysLeft;
  String get commonTarget;
  String get commonOf;
  String get commonPaid;
  String get commonAmount;
  String get commonMax;
  String get commonOthers;
  String get filterAll;
  String get commonShare;

  // Transaction Entry
  String get entryTitleAdd;
  String get entryTitleEdit;
  String get entryAmount;
  String get entryTypeIncome;
  String get entryTypeExpense;
  String get entryTypeTransfer;
  String get entryTypeAdjustmentIn;
  String get entryTypeAdjustmentOut;
  String get entryTypeDebtIn;
  String get entryTypeDebtOut;
  String get entryTypeDebtPaymentOut;
  String get entryTypeDebtPaymentIn;
  String get entryTypeInvestmentOut;
  String get entryTypeInvestmentIn;
  String get entryCategoryCreated;
  String get entryCategory;
  String get entryAccount;
  String get entryFromAccount;
  String get entryToAccount;
  String get entryTitle;
  String get entryTitleHint;
  String get entryNote;
  String get entryNoteHint;
  String get entryDate;
  String get entrySaveButton;
  
  String get entrySelectCategory;
  String get entrySearchCategory;
  String get entrySearchAccount;
  String get entryNoAccounts;
  String get entryAddCategory;

  
  String get entrySelectAccount;
  String get entryAddNote;
  String get entryEditNote;
  String get txnActionDuplicate;
  String get txnDeleteConfirmTitle;
  String get txnDeleteConfirmBody;
  String get txnDeleted;
  String get txnDeleteFailed;
  String get entryTransferFee;
  String get entryTransferFeeHint;
  String get entryTransferFeeCategory;
  String get entryTransferFeeCategoryHint;
  
  // Transaction Feedback
  String transactionCreated(String amount);
  String transactionUpdated(String amount);
  String get errorInsufficientFunds;
  String get errorSelectCategory;
  String get errorSelectAccount;
  String get errorSelectDestAccount;
  String get errorInvalidAmount;
  String get errorNoActiveProfile;
  String get errorEnterCategoryName;
  String get errorLoadingCashFlow;
  String get errorLoadingCategories;
  
  String get accountTitleAdd;
  String get accountTitleEdit;
  String get accountNameExists;
  String get accountNoProfile;
  String get accountAdjustmentRequired;
  String get accountAdjustmentApplied;
  String get accountBalanceAdjustment;
  String get accountAdjustmentHint;
  String get accountInitialBalance;
  String get accountInitialBalanceHint;
  String get accountAdjustBalance;
  String get accountAdjustBalanceHint;
  String get accountInitialBalanceApplied;
  String get accountApply;
  String get accountViewHistory;
  String get accountEditDetails;
  String get accountNameHint;
  String get accountBalanceHint;
  String get accountStartingBalanceHint;
  String get accountBalanceRequired;
  String get accountType;
  String get accountCurrency;
  String get accountSave;
  
  // Settings
  String get settingsTheme;
  String get settingsLanguage;
  String get settingsProfile;
  String get settingsPreferences;
  String get settingsSecurity;
  String get settingsAbout;
  String get settingsNotifications;
  String get settingsDailyReminder;
  String get settingsDailyReminderSubtitle;
  String get settingsReminderTime;
  String get settingsCustomReminderText;
  String get settingsCustomReminderHint;
  String get settingsCustomReminderDialogTitle;
  String get settingsResetToDefault;
  String get settingsReminderResetDone;
  String get settingsBudgetAlert;
  String get settingsBudgetAlertSubtitle;
  String get settingsBudgetAlertTime;
  String get settingsBudgetAlertThreshold;
  String settingsBudgetAlertThresholdSubtitle(int percent);
  String get settingsBudgetThresholdDialogTitle;
  String get settingsBudgetThresholdDialogNote;
  String get notificationPermissionDenied;
  String get notificationOpenSettings;
  String get notificationReminderTitle;
  String get notificationReminderBody;
  String notificationBudgetNearTitle(int threshold);
  String get notificationBudgetExceededTitle;
  String get notificationBudgetCombinedTitle;
  String notificationBudgetSingleNearBody(String name, int percent);
  String notificationBudgetMultiNearBody(int count, int threshold, String items);
  String notificationBudgetSingleExceededBody(String name, int percent);
  String notificationBudgetMultiExceededBody(int count, String items);
  String notificationBudgetCombinedBody(String exceededItems, int threshold, String nearItems);
  String notificationBudgetMoreSuffix(int moreCount);
  String get settingsSyncBackup;
  String get settingsManageCategories;
  String get settingsBackupRestore;
  String get settingsBaseCurrency;
  String get settingsShowDecimals;
  String get settingsCardShadow;
  String get settingsTextSize;
  String get settingsTextSizeStandard;
  String get settingsTextSizeLarge;
  String get settingsTextSizeExtraLarge;
  String get settingsHideCategoryIcon;
  String get settingsPremium;

  String get settingsAboutApp;
  
  // About Screen
  String get aboutTagline;
  String get aboutFeatures;
  String get aboutFeatureExpense;
  String get aboutFeatureBudget;
  String get aboutFeatureAnalytics;
  String get aboutFeatureMultiProfile;
  String get aboutFeatureOffline;
  String get aboutFeatureGoals;
  String get aboutFeatureDebts;
  String get aboutFeatureRecurring;
  String get aboutFeatureMultiCurrency;
  String get aboutFeatureSync;
  String get aboutFeatureInvestment;
  String get aboutFeatureEncrypted;
  String get aboutComingSoon;
  String get aboutDeveloper;
  String get aboutContact;
  String get aboutCopyright;
  String get aboutEncryptionWarning;

  // Help & FAQ
  String get helpTitle;
  String get helpFaq1Question;
  String get helpFaq1Answer;
  String get helpFaq2Question;
  String get helpFaq2Answer;
  String get helpFaq3Question;
  String get helpFaq3Answer;
  String get helpFaq4Question;
  String get helpFaq4Answer;
  String get helpFaq5Question;
  String get helpFaq5Answer;
  String get helpFaq6Question;
  String get helpFaq6Answer;
  String get helpFaq7Question;
  String get helpFaq7Answer;
  String get helpFaq8Question;
  String get helpFaq8Answer;
  String get helpContactSupport;
  String get helpContactEmail;

  // Privacy Policy
  String get privacyTitle;
  String get privacyLastUpdated;
  String get privacyDataCollectionTitle;
  String get privacyDataCollectionContent;
  String get privacyAiScanTitle;
  String get privacyAiScanContent;
  String get privacyLocalStorageTitle;
  String get privacyLocalStorageContent;
  String get privacyEncryptionTitle;
  String get privacyEncryptionContent;
  String get privacyBackupTitle;
  String get privacyBackupContent;
  String get privacyAnalyticsTitle;
  String get privacyAnalyticsContent;
  String get privacyDeletionTitle;
  String get privacyDeletionContent;
  String get privacyContactTitle;
  String get privacyContactContent;

  // Terms of Service
  String get termsTitle;
  String get termsLastUpdated;
  String get termsAcceptanceTitle;
  String get termsAcceptanceContent;
  String get termsUsageTitle;
  String get termsUsageContent;
  String get termsAccuracyTitle;
  String get termsAccuracyContent;
  String get termsAdviceTitle;
  String get termsAdviceContent;
  String get termsLiabilityTitle;
  String get termsLiabilityContent;
  String get termsUpdatesTitle;
  String get termsUpdatesContent;
  String get termsSecurityTitle;
  String get termsSecurityContent;
  String get termsAiScanTitle;
  String get termsAiScanContent;
  String get termsContactTitle;
  String get termsContactContent;

  // Sync Screen
  String get syncTitle;
  String get syncSignIn;
  String get syncSignUp;
  String get syncFullName;
  String get syncEmail;
  String get syncPassword;
  String get syncNoAccount;
  String get syncHaveAccount;
  String get syncConnectedAs;
  String get syncBackedUp;
  String get syncNow;
  String get syncLogOut;
  String get syncLoggedIn;
  String get syncCompleted;
  String get syncFailed;
  String get syncStillNeedHelp;

  String get settingsClearData;
  String get settingsSendFeedback;
  String get settingsSendFeedbackHint;
  String get settingsSendFeedbackSuccess;
  String get settingsSendFeedbackError;
  String get settingsSendFeedbackEmpty;

  // Wealth / Navigation
  String get navWealth;
  String get wealthBudget;
  String get wealthGoals;
  String get wealthInvestment;

  // Goals
  String get goalTitleAdd;
  String get goalTitleEdit;
  String get goalName;
  String get goalNameHint;
  String get goalTargetAmount;
  String get goalCurrency;
  String get goalDeadline;
  String get goalNoDeadline;
  String get goalLinkAccounts;
  String get goalLinkInvestments;
  String get goalSelectInvestments;
  String get goalNoInvestmentsAvailable;
  String get goalInvestmentsSelected;
  String get goalSaved;
  String get goalRemaining;
  String get goalMonthlyNeeded;
  String get goalAchieved;
  String get goalMarkAchieved;
  String get goalNoGoals;
  String get goalNoGoalsHint;
  String get goalDeleted;
  String get goalSelectAccounts;
  String get goalAllAccounts;
  String get goalNoAccountsAvailable;
  String get goalSearchAccounts;
  String get goalClearAll;
  String get goalAccountsSelected;

  // Debts
  String get debtTitle;
  String get debtTitleAdd;
  String get debtPurchaseSection;
  String get debtPurchaseTitleHint;
  String get debtPurchaseHelper;
  String get debtPurchaseCategoryRequired;
  String get debtTitleEdit;
  String get debtPayable;
  String get debtReceivable;
  String get debtPersonName;
  String get debtPersonNameHint;
  String get debtCreatedDate;
  String get debtDueDate;
  String get debtSettle;
  String get debtSettleGroup;
  String get debtSettleAccount;
  String get debtNoDebts;
  String get debtNoDebtsHint;
  String get debtSettled;


  // Recurring
  String get recurringTitle;
  String get recurringTitleAdd;
  String get recurringTitleEdit;
  String get recurringName;
  String get recurringFrequency;
  String get recurringInterval;
  String get recurringStartDate;
  String get recurringEndDate;
  String get recurringNoEndDate;
  String get recurringLastRun;
  String get recurringNextRun;
  String get recurringNoRecurring;
  String get recurringNoRecurringHint;
  String get recurringDaily;
  String get recurringWeekly;
  String get recurringMonthly;
  String get recurringYearly;

  // Budget
  String get budgetTitle;
  String get budgetTitleAdd;
  String get budgetTitleEdit;
  String get budgetAmount;
  String get budgetPeriod;
  String get budgetSpent;
  String get budgetRemaining;
  String get budgetExceeded;
  String get budgetLimit;
  String budgetPeriodLimit(String period);
  String get budgetNoBudgets;
  String get budgetNoBudgetsHint;
  
  // Dashboard & Reports
  String get chartCashflow;
  String get chartSpending;
  String get chartSavingsRate;
  String get savingsRateLabel;
  String get savingsRateVsPrev;
  String get deepAnalyticsTab;
  String get monthlyDetailsTab;
  String get monthOverMonthTitle;
  String get monthOverMonthThisMonth;
  String get monthOverMonthLastMonth;
  String get monthOverMonthLastYear;
  String get ytdTopCategoriesTitle;
  String get categoryTrendTitle;
  String get sectionTrends;
  String get sectionSpendingAnalysis;
  String get sectionBehaviorPatterns;
  String get dowSpendingTitle;
  String get dowMon;
  String get dowTue;
  String get dowWed;
  String get dowThu;
  String get dowFri;
  String get dowSat;
  String get dowSun;
  String get recurringSplitTitle;
  String get recurringSplitCommitted;
  String get recurringSplitDiscretionary;
  String get recurringSplitNoData;
  String get budgetPerfTitle;
  String get budgetPerfExceeded;
  String get budgetPerfNoBudgets;
  String get reportTabIncomeExpr; // This one I added but didn't use yet.
  String get reportTabCashflow;
  String get reportTabSpending;
  String get reportNoData;
  String get reportNet;
  String get dashboardBalanceCurrency;
  String get close;

  // Wallet
  String get walletTitle;
  String get walletNoAccounts;
  String get walletSearch;
  String get walletNoResults;

  // Settings
  String get settingsTapToSwitch;
  String get settingsConnectSupabase;
  String get settingsLockApp;
  String get settingsLockAppSubtitleOn;
  String get settingsLockAppSubtitleOff;
  String get settingsBiometric;
  String get settingsChangePin;
  String get settingsAboutTitle;
  String get settingsRateUs;
  String get settingsJoinCommunity;
  String get settingsWhatsNew;
  String get settingsNoAnnouncements;
  String get settingsHelp;
  String get settingsPrivacy;
  String get settingsTerms;
  String get settingsSelectCurrency;
  String get settingsVerifyPin;
  String get settingsEnterCurrentPin;
  String get settingsSetNewPin;
  String get settingsEnterNewPin;
  String get settingsConfirmNewPin;
  String get settingsPinLengthError;
  String get settingsPinMatchError;
  String get settingsPinSetSuccess;
  String get settingsIncorrectPin;
  String get settingsClearDataTitle;
  String get settingsClearDataContent;
  String get settingsClearDataConfirmPrompt;
  String get settingsClearDataConfirmKeyword;
  String get settingsClearEverything;
  String get settingsClearSuccess;
  String get settingsClearError;
  String get settingsDeleteAccount;
  String get settingsDeleteAccountTitle;
  String get settingsDeleteAccountContent;
  String get settingsDeleteAccountConfirmPrompt;
  String get settingsDeleteAccountConfirmKeyword;
  String get settingsDeleteAccountSuccess;
  String get settingsDeleteAccountError;
  String get deleteProfileTitle;
  String get deleteProfileContent;
  String get deleteProfileButton;
  String get deleteProfileSuccess;
  String get genericCancel;
  String get genericVerify;
  String get genericSet;
  String get settingsVersion;
  String get settingsNoProfile;

  // Premium
  String get premiumRedeemVoucher;
  String get premiumGetPremium;
  String get premiumLifetimeSubtitle;
  String get premiumGetPremiumSubtitle;
  String get premiumSyncSubscription;
  String get premiumSyncSubtitle;
  String get premiumRestorePurchase;
  String get premiumEnterVoucherCode;
  String get premiumRedeem;
  String get premiumActivated;
  String get premiumInvalidVoucher;
  String get premiumVoucherUsed;
  String get premiumNotSignedIn;
  String get premiumVoucherDisabled;
  String get premiumRestored;
  String get premiumCheckingPlayStore;
  String get premiumSignInGoogle;
  String get premiumSignInSubtitle;
  String get premiumSignInRequired;
  String get premiumSignInRequiredDesc;
  String get premiumSignInChooseMethod;
  String get premiumSignInWithGoogle;
  String get premiumSignInWithApple;
  String get premiumSignInContinueGoogle;
  String get premiumSignInContinueApple;
  String get premiumSignInButtonGoogle;
  String get premiumSignInButtonApple;
  String get premiumSignOutTooltip;
  String get premiumGoogleAccount;
  String get premiumAppleAccount;
  String get premiumRestartAppToHideAds;
  String get premiumVoucherSuccessTitle;
  String get premiumVoucherSuccessBody;
  String get premiumSignInFailed;
  String get premiumSignInSuccess;
  String get premiumSignOutSuccess;
  String get premiumSignedInTryAgain;
  String get categoryTapToEditIcon;

  // Report Details
  String get reportDetailChart;
  String get reportDetailCategory;
  String get reportDetailTitle;
  String get reportDetailByCategory;
  String get reportDetailByTitle;
  String get reportDetailDailyAvgExpense;
  String get reportDetailDailyAvgIncome;

  // Export Report
  String get exportReport;
  String get exportDateFrom;
  String get exportDateTo;
  String get exportSelectStartDate;
  String get exportSelectEndDate;
  String get exportButton;
  String get exportSuccess;
  String get exportError;
  String get exportNoData;
  String get exportGenerating;

  // Categories Screen
  String get categoriesTitle;
  String get categoriesSearchHint;
  String get categoriesFilterExpense;
  String get categoriesFilterIncome;
  String categoryUsedInTransactions(int count);
  String get categoryNoneFound;
  String get categoryAdded;
  String get categoryAddError;
  String get categoryUpdated;
  String get categoryUpdateError;
  String get categoryDeleted;
  String get categoryDeleteError;
  String get categoryCannotDeleteTitle;
  String categoryCannotDeleteContent(int count);

  // Profile Selector Modal
  String get profileSwitchTitle;
  String get profileAddNew;
  String get profileAddNewAdTitle;
  String get profileAddNewAdContent;
  String get profileAddNewAdWatch;
  String get profileAdNotCompleted;
  String get profileErrorDeleting;

  // Add Profile Dialog
  String get profileNew;
  String get profileChooseAvatar;
  String get profileName;
  String get profileNameHint;
  String get profileNameEmpty;
  String get profileNameExists;
  String profileCreated(String name);

  // Edit Profile Dialog
  String get profileEditTitle;
  String get profileUpdated;

  // Backup Screen
  String get backupTitle;
  String get backupManual;
  String get backupExport;
  String get backupExportSubtitle;
  String get backupImport;
  String get backupImportSubtitle;
  String get backupRestoreConfirmTitle;
  String get backupRestoreConfirmContent;
  String get backupRestoreConfirmButton;
  String get backupExportSuccess;
  String get backupExportFailed;
  String get backupImportSuccess;
  String get backupImportFailed;
  String get backupSelectBackup;
  String get backupDriveConfirmTitle;
  String get backupDriveConfirmContent;
  String get backupUploadSuccess;
  String get backupUploadFailed;
  String get backupRestoreSuccess;
  String get backupRestoreFailed;
  String get backupLoadFailed;
  String get backupNoneOnDrive;
  String get backupGoogleSignInFailed;
  String get backupGoogleDrive;
  String get backupConnectDrive;
  String get backupToDrive;
  String get backupToDriveSubtitle;
  String get backupRestoreFromDrive;
  String get backupRestoreFromDriveSubtitle;
  String get backupDisconnect;
  String get backupDailyAutoInfo;
  String get backupCloudEnable;
  String get backupCloudEnableSubtitle;
  String get backupNeverBackedUp;
  String get backupLastJustNow;
  String backupLastMinutesAgo(int minutes);
  String backupLastHoursAgo(int hours);
  String backupLastDaysAgo(int days);

  // Date Range Filter Modal
  String get filterByDateRange;
  String get filterClear;
  String get filterDateFrom;
  String get filterDateFromPlaceholder;
  String get filterDateTo;
  String get filterDateToPlaceholder;
  String get filterDateToAfterFrom;
  String get filterEmptyHint;
  String get filterApply;

  // Transaction History Screen
  String get txnCustomRange;
  String get txnNoTransactions;
  String get txnNoTransactionsHint;
  String get txnNoAccountHint;
  String get txnZeroBalanceHint;
  String get txnFilterDebt;
  String get txnFilterAdjustment;
  String get txnDaySummaryTxn;

  // Transaction History Search Screen (full-history search)
  String get historySearchTitle;
  String get historySearchTooltip;
  String get historySearchHint;
  String get historySearchIntroTitle;
  String get historySearchIntroHint;
  String get historySearchNoResults;
  String get historySearchNoResultsHint;
  String get historySearchDateRange;
  String historySearchResults(int count);

  // Debt Payoff Card (Phase 6)
  String get debtPayoffTitle;
  String get debtPayoffTotalRemaining;
  String get debtPayoffOverdue;
  String get debtPayoffDueSoon;
  String get debtPayoffNoDeadline;
  String get debtPayoffNextDue;
  String get debtPayoffPaid;
  String get debtPayoffCollected;

  // Coach Mark Tour - Transactions Screen
  String get tourRecurringTitle;
  String get tourRecurringDesc;
  String get tourDateFilterTitle;
  String get tourDateFilterDesc;
  String get tourMonthNavTitle;
  String get tourMonthNavDesc;
  String get tourSearchTitle;
  String get tourSearchDesc;
  String get tourAddTitle;
  String get tourAddDesc;
  String get tourNavbarTitle;
  String get tourNavbarDesc;
  String get tourWalletInitTitle;
  String get tourWalletInitDesc;

  // Coach Mark Tour - Dashboard Screen
  String get tourDashTabsTitle;
  String get tourDashTabsDesc;
  String get tourDashSummaryRowsTitle;
  String get tourDashSummaryRowsDesc;
  String get tourDashFinHealthTitle;
  String get tourDashFinHealthDesc;
  String get tourDashPieChartTitle;
  String get tourDashPieChartDesc;
  String get tourDashPullRefreshTitle;
  String get tourDashPullRefreshDesc;
  String get tourDashExportTitle;
  String get tourDashExportDesc;
  String get tourDashReportsSubTabsTitle;
  String get tourDashReportsSubTabsDesc;
  String get tourDashMonthlyCardTitle;
  String get tourDashMonthlyCardDesc;
  String get tourDashScrollMoreTitle;
  String get tourDashScrollMoreDesc;

  // Coach Mark Tour - Accounts Screen
  String get tourAccFiltersTitle;
  String get tourAccFiltersDesc;
  String get tourAccFilterDotTitle;
  String get tourAccFilterDotDesc;
  String get tourAccCurrencyTitle;
  String get tourAccCurrencyDesc;
  String get tourAccTypeTitle;
  String get tourAccTypeDesc;
  String get tourAccTotalTitle;
  String get tourAccTotalDesc;
  String get tourAccTapEditTitle;
  String get tourAccTapEditDesc;

  // Coach Mark Tour - Wealth Screen
  String get tourWealthTabsTitle;
  String get tourWealthTabsDesc;
  String get tourWealthBudgetFilterTitle;
  String get tourWealthBudgetFilterDesc;
  String get tourWealthPeriodCollapseTitle;
  String get tourWealthPeriodCollapseDesc;
  String get tourWealthPeriodBarTitle;
  String get tourWealthPeriodBarDesc;
  String get tourWealthBudgetTapTitle;
  String get tourWealthBudgetTapDesc;
  String get tourWealthGoalTapTitle;
  String get tourWealthGoalTapDesc;
  String get tourWealthGoalLongPressTitle;
  String get tourWealthGoalLongPressDesc;
  String get tourWealthDebtPayoffTitle;
  String get tourWealthDebtPayoffDesc;
  String get tourWealthDebtGroupTitle;
  String get tourWealthDebtGroupDesc;
  String get tourWealthDebtTapTitle;
  String get tourWealthDebtTapDesc;

  // Coach Mark Tour - Settings Screen
  String get tourSettingsBellTitle;
  String get tourSettingsBellDesc;
  String get tourSettingsProfileTitle;
  String get tourSettingsProfileDesc;
  String get tourSettingsBackupTitle;
  String get tourSettingsBackupDesc;
  String get tourSettingsLockTitle;
  String get tourSettingsLockDesc;
  String get tourSettingsBioTitle;
  String get tourSettingsBioDesc;
  String get tourSettingsThemeTitle;
  String get tourSettingsThemeDesc;
  String get tourSettingsCatsTitle;
  String get tourSettingsCatsDesc;
  String get tourSettingsFeedbackTitle;
  String get tourSettingsFeedbackDesc;

  // Coach Mark Tour - Report Details Screen
  String get tourReportTabsTitle;
  String get tourReportTabsDesc;
  String get tourReportSegmentTitle;
  String get tourReportSegmentDesc;
  String get tourReportPieLongTitle;
  String get tourReportPieLongDesc;
  String get tourReportCategoryTitle;
  String get tourReportCategoryDesc;
  String get tourReportTitleRowTitle;
  String get tourReportTitleRowDesc;

  // Coach Mark Tour - Account Transaction History Screen
  String get tourAccHistTypeTitle;
  String get tourAccHistTypeDesc;
  String get tourAccHistSearchTitle;
  String get tourAccHistSearchDesc;
  String get tourAccHistScrollTitle;
  String get tourAccHistScrollDesc;
  String get tourAccHistTapTitle;
  String get tourAccHistTapDesc;

  // Coach Mark Tour - Recurring List Screen
  String get tourRecurringSearchTitle;
  String get tourRecurringSearchDesc;
  String get tourRecurringInactiveTitle;
  String get tourRecurringInactiveDesc;
  String get tourRecurringNextRunTitle;
  String get tourRecurringNextRunDesc;
  String get tourRecurringTapTitle;
  String get tourRecurringTapDesc;

  // Coach Mark Tour - Wallet Screen
  String get tourWalletBalanceTitle;
  String get tourWalletBalanceDesc;
  String get tourWalletFabTitle;
  String get tourWalletFabDesc;
  String get tourWalletCardTitle;
  String get tourWalletCardDesc;

  // Financial Health Score (Phase 7)
  String get healthScoreTitle;
  String get healthScoreLabel;
  String get healthScoreSavings;
  String get healthScoreBudget;
  String get healthScoreDebt;
  String get healthScoreTrend;
  String get healthScoreGradeA;
  String get healthScoreGradeB;
  String get healthScoreGradeC;
  String get healthScoreGradeD;
  String get healthScoreGradeF;
  String get healthScoreTapToExpand;

  // Financial Health Score – methodology sheet
  String get healthScoreMethodologyTitle;
  String get healthScoreFormulaLabel;
  String get healthScoreFormulaDesc;
  String get healthScoreGradeScaleLabel;
  String get healthScoreWeight;
  String get healthScoreSavingsDesc;
  String get healthScoreSavingsFormula;
  String get healthScoreBudgetDesc;
  String get healthScoreBudgetNote;
  String get healthScoreDebtDesc;
  String get healthScoreDebtFormula;
  String get healthScoreTrendDesc;
  String get healthScoreTrendFormula;
  String get healthScoreThresholdLabel;
  String get healthScoreCurrentScore;

  // Share Achievement Feature
  String get shareAchievement;
  String get achievementsTitle;
  String get shareCaptionSavingsStreak;
  String get shareCaptionFinanceChampion;
  String get shareCaptionBudgetChampion;
  String get shareCaptionBudgetDisciplined;
  String get shareCaptionGradeA;
  String get shareCaptionGradeB;
  String get shareCaptionSpendingUnderControl;

  // Premium Gate Modal
  String get premiumGateButtonBuyLifetime;
  String get premiumGateButtonMaybeLater;
  String get premiumGateTagline;
  String get premiumGateRestorePurchase;
  String get premiumGateBudgetTitle;
  String get premiumGateBudgetDesc;
  String get premiumGateGoalTitle;
  String get premiumGateGoalDesc;
  String get premiumGateAccountTitle;
  String get premiumGateAccountDesc;
  String get premiumGateExportTitle;
  String get premiumGateExportDesc;
  String get premiumGateDeepAnalyticsTitle;
  String get premiumGateDeepAnalyticsDesc;
  String get premiumGateProfileTitle;
  String get premiumGateProfileDesc;
  String get premiumGateCloudBackupDesc;
  String get premiumGateCloudBackupTitle;
  String get premiumGateCustomNotifTitle;
  String get premiumGateCustomNotifDesc;
  String get premiumTableHeaderFree;
  String get premiumTableHeaderPremium;

  // Premium Benefits Modal
  String get premiumBenefitsTitle;
  String get premiumBenefitsSeeWhat;
  String get premiumBenefitsSeeUnlocked;
  String get premiumBenefitsModalTitle;
  String get premiumBenefitsModalTitleUnlocked;
  String get premiumBenefitsModalSubtitle;
  String get premiumBenefitsModalSubtitleOwned;
  String get premiumBenefitsClose;
  String get premiumGateUnlockAllForever;
  String get premiumFeatureWallets;
  String get premiumFeatureGoals;
  String get premiumFeatureBudgets;
  String get premiumFeatureProfiles;
  String get premiumFeatureAnalytics;
  String get premiumFeatureCloudBackup;
  String get premiumFeatureCustomNotif;
  String get premiumFreeLimit5;
  String get premiumFreeLimit3;
  String get premiumFreeLimit1;
  String get premiumFreeLocked;
  String get premiumUnlimited;

  // Apple Sign-In
  String get premiumSignInApple;
  String get signInRequired;
  String get signInRequiredDesc;
  String get premiumCheckingAppStore;

  // IAP error messages
  String get iapErrorProductNotFound;
  String get iapErrorServiceUnavailable;
  String get iapErrorBillingUnavailable;
  String get iapErrorFeatureNotSupported;
  String get iapErrorPurchaseFailed;
  String get iapErrorActivationFailed;
  String get iapErrorDisabled;
  // Shown when the Play Store returns itemAlreadyOwned but local state is not
  // premium — the user needs to tap Restore to recover their purchase.
  String get iapErrorAlreadyOwned;
  String get iapActionTryAgain;
  String get iapActionContactSupport;
  // Label for the Restore action button in the alreadyOwned snackbar.
  String get iapActionRestore;

  // Sign-In Benefits Modal (shown after unsigned purchase/voucher)
  String get signInBenefitsTitle;
  String get signInBenefitRestore;
  String get signInBenefitBackup;
  String get signInBenefitsSignInButton;
  String get signInBenefitsSkipButton;

  // ===== Investment tracking (snapshot-based) =====
  String get investmentAssetTypeStock;
  String get investmentAssetTypeCrypto;
  String get investmentAssetTypeGold;
  String get investmentAssetTypeSilver;
  String get investmentAssetTypeEtf;
  String get investmentAssetTypeMutualFund;
  String get investmentAssetTypeProperty;
  String get investmentAssetTypeBond;
  String get investmentAssetTypeOther;

  String get investmentTotalValue;
  String get investmentInvested;
  String get investmentGain;
  String get investmentReturn;
  String get investmentReturnBreakdownTitle;
  String get investmentTotalPutIn;
  String get investmentInvestedFormula;
  String get investmentGainFormula;
  String get investmentReturnFormula;
  String get investmentReturnBreakdownNote;
  String get investmentSinceLastUpdate;

  String get investmentEmptyTitle;
  String get investmentEmptyHint;
  String get investmentSaveButton;
  String get investmentDeleteConfirmAction;
  String get investmentAddAsset;
  String get investmentUpdateValues;
  String get investmentAssetsSection;

  String get investmentChartTitle;
  String get investmentChartValueLabel;
  String get investmentChartInvestedLabel;
  /// Shown instead of the chart until three snapshot dates exist - two points
  /// would draw a trend line the data cannot support.
  String investmentChartNeedMore(int count);
  String get investmentAllocationTitle;
  String get investmentAllocationHint;
  String get investmentAssetChartTitle;
  String get investmentUpdateValue;
  String get investmentSelectAssetType;
  String get investmentWalletLabel;
  String get investmentWalletNone;
  String investmentWalletNoneInCurrency(String currencyCode);
  String get investmentWalletAddedHint;
  String get investmentWalletWithdrawnHint;
  String get investmentContributionAdded;
  String get investmentContributionWithdrawn;

  String get investmentAssetNameLabel;
  String get investmentAssetNameHint;
  String get investmentAssetTypeLabel;
  String get investmentAssetCurrencyLabel;
  String get investmentCurrentValueLabel;
  String get investmentInvestedSoFarLabel;
  String get investmentInvestedSoFarHint;
  String get investmentNoteLabel;
  String get investmentAddAssetTitle;
  String get investmentEditAssetTitle;
  String get investmentDeleteAsset;
  String get investmentDeleteAssetConfirm;

  String get investmentUpdateTitle;
  String get investmentUpdateAsOf;
  String get investmentUpdateValueLabel;
  String get investmentUpdateContributionLabel;
  String get investmentUpdateContributionHint;
  String get investmentUpdateSaved;
  String get investmentUpdateNothingEntered;

  String get investmentSellTitle;
  String get investmentSellProceedsLabel;
  String get investmentSellHint;
  String get investmentSellOrWithdraw;
  String get investmentSellAll;
  String get investmentSellAllHint;
  String get investmentWithdrawPart;
  String get investmentWithdrawPartHint;
  String get investmentSellAction;
  String get investmentSellDone;

  String get investmentHistoryTitle;
  String get investmentHistoryEmpty;
  String investmentHistoryAssetCount(int count);
  String get investmentDeleteSession;
  String get investmentDeleteSessionConfirm;

  String investmentLastUpdated(String date);

  String get premiumGateInvestmentTitle;
  String get premiumGateInvestmentDesc;
  String get premiumFeatureInvestments;
  String get dashboardInvestments;

  // Home Screen Widgets
  String get settingsHomeWidgets;
  String get settingsHomeWidgetsSubtitle;
  String get widgetQuickAddTitle;
  String get widgetQuickAddDesc;
  String get widgetBudgetPulseTitle;
  String get widgetBudgetPulseDesc;
  String get widgetCashFlowTitle;
  String get widgetCashFlowDesc;
  String get widgetHideAmounts;
  String get widgetHideAmountsSubtitle;
  String get widgetPinButton;
  String get widgetRefreshNow;
  String get widgetRefreshedToast;
  String get widgetHowToAddIos;
  String get widgetHowToAddAndroid;
  String get widgetLblExpenseShort;
  String get widgetLblIncomeShort;
  String get widgetLblTransferShort;
  String get widgetLblSafePerDay;
  String get widgetLblBudgetLeft;
  String get widgetLblOverBudget;
  String get widgetLblNoBudget;
  String widgetLblDaysLeft(int days);
  String get widgetLblTodaySpend;
  String get widgetLblMonthIn;
  String get widgetLblMonthOut;
  String get widgetLblStale;

  // Receipt scan
  String get scanReceiptAction;
  String get scanPremiumTitle;
  String get scanPremiumDesc;
  String get scanConsentTitle;
  String scanConsentSentTo(String provider);
  String get scanConsentNotKept;
  String get scanConsentLocalOnly;
  String scanConsentMonthlyLimit(int limit);
  String get scanConsentPhotoNote;
  String get scanConsentAccept;
  String get scanConsentDecline;
  String get scanTitle;
  String scanScansLeft(int left, int limit);
  String get scanSavePhoto;
  String get scanSavePhotoHint;
  String get scanCamera;
  String get scanGallery;
  String get scanUseLastPhoto;
  String get scanReading;
  String get scanRetry;
  String get scanEnterManually;
  String get scanRestorePurchase;
  String get scanErrorOffline;
  String get scanErrorNotPremium;
  String scanErrorLimitReached(String date);
  String get scanErrorRateLimited;
  String get scanErrorUnavailable;
  String get scanErrorUnreadable;
  String get scanErrorProvider;
  String get scanErrorBadRequest;
  String get scanErrorImage;
  String get scanCameraPermissionDenied;
  String get scanCameraUnavailable;
  String get reviewTitle;
  String get reviewDate;
  String get reviewDateUnusual;
  String get reviewTitleField;
  String get reviewCategory;
  String get reviewChooseCategory;
  String get reviewCurrency;
  String get reviewWallet;
  String get reviewChooseWallet;
  String reviewNoWalletForCurrency(String code);
  String get reviewCreateWallet;
  String get reviewTotal;
  String get reviewNewChip;
  String reviewItemsHeader(int count);
  String reviewMismatch(String itemsTotal, String total);
  String get reviewSave;
  String get reviewDiscardTitle;
  String get reviewDiscardBody;
  String get reviewDiscardKeep;
  String get reviewDiscardConfirm;
  String get reviewSaved;
  String get reviewSaveFailed;
  String get reviewEditItem;
  String get reviewItemName;
  String get reviewItemQty;
  String get reviewItemUnit;
  String get reviewItemUnitPrice;
  String get reviewRemoveItem;

  // Item prices
  String get itemsTitle;
  String get itemsSearchHint;
  String get itemsEmpty;
  String get itemsNoMatch;
  String itemsPurchaseCount(int count);
  String itemsLastBought(String date);
  String get itemsLoadFailed;
  String get itemsPremiumTitle;
  String get itemsPremiumDesc;
  String get itemCompareWith;
  String get itemRemoveCompare;
  String get itemPurchases;
  String get itemMixedCurrency;
  String get comparePickerTitle;
  String comparePickerLimit(int selected, int max);
  String get compareSaveFailed;
  String get transactionItemsAmountNote;
  String get receiptPhotoTitle;
  String get receiptPhotoMissing;
  String get itemLineDeleteConfirm;
  String get itemLineSaveFailed;
  String get itemExistingNames;
  String get backupReceiptPhotosNote;
  String get itemsTypeLocked;
  String itemsWalletCurrencyLocked(String code);
  String get itemNameRequired;
  String get itemQtyInvalid;
  String get itemPriceInvalid;
  String get axisThousandSuffix;
  String get axisMillionSuffix;
  String get axisBillionSuffix;
}
