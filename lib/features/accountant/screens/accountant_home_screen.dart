import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/services/local_storage.dart';
import 'package:wissal/features/auth/login/services/auth_service.dart';
import '../services/accountant_service.dart';
import 'tabs/accountant_custody_tab.dart';
import 'tabs/accountant_expenses_tab.dart';
import 'tabs/accountant_journal_tab.dart';
import 'tabs/accountant_receivables_tab.dart';
import 'tabs/accountant_treasury_tab.dart';

class AccountantHomeScreen extends ConsumerStatefulWidget {
  final bool openedFromAdmin;
  const AccountantHomeScreen({super.key, this.openedFromAdmin = false});

  @override
  ConsumerState<AccountantHomeScreen> createState() =>
      _AccountantHomeScreenState();
}

class _AccountantHomeScreenState extends ConsumerState<AccountantHomeScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(accountantDashboardProvider);
    final pendingCustodyDrivers = asyncData.maybeWhen(
      data: (d) => d.driverAccounts.where((a) => a.hasPendingCustody).length,
      orElse: () => 0,
    );

    return Scaffold(
      backgroundColor: context.bgPage,
      appBar: AppBar(
        backgroundColor: context.bgHeader,
        elevation: 0,
        automaticallyImplyLeading: widget.openedFromAdmin,
        titleSpacing: widget.openedFromAdmin ? 0 : 16,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.account_balance_rounded,
                  color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'بوابة المحاسبة والخزينة',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: context.textPrimary,
                    ),
                  ),
                  Text(
                    AppStorage.userName?.isNotEmpty == true
                        ? AppStorage.userName!
                        : 'المحاسب المالي',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث الأرصدة',
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: () => ref.invalidate(accountantDashboardProvider),
          ),
          if (!widget.openedFromAdmin)
            IconButton(
              tooltip: 'تسجيل الخروج',
              icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: ctx.bgCard,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)),
                    title: Text('تسجيل الخروج',
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.w800,
                            color: ctx.textPrimary)),
                    content: Text('هل تريد تسجيل الخروج من بوابة المحاسبة؟',
                        style: TextStyle(
                            fontFamily: 'Cairo', color: ctx.textSecondary)),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text('إلغاء',
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                color: ctx.textSecondary)),
                      ),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red,
                            foregroundColor: Colors.white),
                        child: const Text('خروج',
                            style: TextStyle(fontFamily: 'Cairo')),
                      ),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  await ref.read(authServiceProvider).signOut();
                  if (context.mounted) context.go('/login');
                }
              },
            ),
        ],
      ),
      body: asyncData.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_off_rounded,
                    size: 52, color: Colors.orange),
                const SizedBox(height: 12),
                Text(
                  'تعذر تحميل السجلات المحاسبية: $e',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      color: context.textSecondary),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: () => ref.invalidate(accountantDashboardProvider),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('إعادة المحاولة',
                      style: TextStyle(fontFamily: 'Cairo')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
        data: (data) => IndexedStack(
          index: _tabIndex,
          children: [
            AccountantTreasuryTab(
              data: data,
              onGoToCustody: () => setState(() => _tabIndex = 1),
              onGoToReceivables: () => setState(() => _tabIndex = 2),
              onGoToExpenses: () => setState(() => _tabIndex = 3),
              onOpenExpenseModal: () async {
                final ok = await showTreasuryMovementSheet(context,
                    initialType: 'expense');
                if (ok == true && mounted) {
                  ref.invalidate(accountantDashboardProvider);
                }
              },
              onOpenTransferModal: () async {
                final ok = await showTreasuryMovementSheet(context,
                    initialType: 'vault_to_bank');
                if (ok == true && mounted) {
                  ref.invalidate(accountantDashboardProvider);
                }
              },
            ),
            AccountantCustodyTab(data: data),
            AccountantReceivablesTab(data: data),
            AccountantExpensesTab(data: data),
            AccountantJournalTab(data: data),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) {
          HapticFeedback.selectionClick();
          setState(() => _tabIndex = i);
        },
        backgroundColor: context.bgHeader,
        indicatorColor: AppColors.primary.withValues(alpha: 0.12),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.account_balance_outlined),
            selectedIcon:
                Icon(Icons.account_balance_rounded, color: AppColors.primary),
            label: 'الخزينة',
          ),
          NavigationDestination(
            icon: _badge(Icons.delivery_dining_outlined, pendingCustodyDrivers),
            selectedIcon: _badge(
              Icons.delivery_dining_rounded,
              pendingCustodyDrivers,
              color: AppColors.primary,
            ),
            label: 'العُهد',
          ),
          const NavigationDestination(
            icon: Icon(Icons.credit_score_outlined),
            selectedIcon:
                Icon(Icons.credit_score_rounded, color: AppColors.primary),
            label: 'الآجل',
          ),
          const NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon:
                Icon(Icons.receipt_long_rounded, color: AppColors.primary),
            label: 'المصروفات',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon:
                Icon(Icons.menu_book_rounded, color: AppColors.primary),
            label: 'اليومية',
          ),
        ],
      ),
    );
  }

  Widget _badge(IconData icon, int count, {Color? color}) {
    final ic = Icon(icon, color: color);
    if (count <= 0) return ic;
    return Badge(
      backgroundColor: Colors.orange[800],
      label: Text(
        '$count',
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
      child: ic,
    );
  }
}
