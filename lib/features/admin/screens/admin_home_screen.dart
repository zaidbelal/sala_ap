import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/local_storage.dart';
import '../services/admin_service.dart';
import 'tabs/admin_dashboard_tab.dart';
import 'tabs/admin_orders_tab.dart';
import 'tabs/admin_catalog_tab.dart';
import 'tabs/admin_notifications_tab.dart';
import 'tabs/admin_returns_tab.dart';
import 'tabs/admin_merchants_tab.dart';

final _adminPendingOrdersBadgeProvider = StreamProvider.autoDispose<int>((ref) {
  return ref.read(adminServiceProvider).watchPendingOrdersCount();
});

final _adminPendingReturnsBadgeProvider = StreamProvider.autoDispose<int>((ref) {
  return ref.read(adminServiceProvider).watchPendingReturnsCount();
});

final _adminUnreadNotifsBadgeProvider = StreamProvider.autoDispose<int>((ref) {
  final userId = AppStorage.userId ?? '';
  return ref.read(adminServiceProvider).watchUnreadNotificationsCount(userId);
});

class AdminHomeScreen extends ConsumerStatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  ConsumerState<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends ConsumerState<AdminHomeScreen> {
  int _currentIndex = 0;
  final ValueNotifier<int> _ordersTabNotifier = ValueNotifier<int>(0);

  void _goToTab(int index) => setState(() => _currentIndex = index);

  void _openOrdersTab([int filterIndex = 0]) {
    _ordersTabNotifier.value = filterIndex;
    _goToTab(1);
  }

  late final List<Widget> _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = [
      AdminDashboardTab(
        onNavigateToOrders: () => _openOrdersTab(0),
        onNavigateToPendingOrders: () => _openOrdersTab(1),
        onNavigateToMerchants: () => _goToTab(3),
        onNavigateToReturns: () => _goToTab(4),
      ),
      AdminOrdersTab(tabIndexNotifier: _ordersTabNotifier),
      const AdminCatalogTab(),
      const AdminMerchantsTab(),
      const AdminReturnsTab(),
      AdminNotificationsTab(
        onNavigateToReturns: () => _goToTab(4),
        onNavigateToOrders: () => _openOrdersTab(0),
      ),
    ];
  }

  @override
  void dispose() {
    _ordersTabNotifier.dispose();
    super.dispose();
  }

  Widget _badgedIcon(IconData icon, int count, {Color? color}) {
    final ic = Icon(icon, color: color);
    if (count <= 0) return ic;
    return Badge(
      backgroundColor: Colors.redAccent,
      label: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      child: ic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingOrders =
        ref.watch(_adminPendingOrdersBadgeProvider).valueOrNull ?? 0;
    final pendingReturns =
        ref.watch(_adminPendingReturnsBadgeProvider).valueOrNull ?? 0;
    final unreadNotifs =
        ref.watch(_adminUnreadNotifsBadgeProvider).valueOrNull ?? 0;

    return Scaffold(
      backgroundColor: context.bgPage,
      body: IndexedStack(index: _currentIndex, children: _tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (i) {
          HapticFeedback.selectionClick();
          setState(() => _currentIndex = i);
        },
        backgroundColor: context.bgHeader,
        indicatorColor: AppColors.primary.withValues(alpha: 0.12),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon:
                Icon(Icons.dashboard_rounded, color: AppColors.primary),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: _badgedIcon(Icons.receipt_long_outlined, pendingOrders),
            selectedIcon: _badgedIcon(
              Icons.receipt_long_rounded,
              pendingOrders,
              color: AppColors.primary,
            ),
            label: 'الطلبات',
          ),
          const NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon:
                Icon(Icons.inventory_2_rounded, color: AppColors.primary),
            label: 'الكتالوج',
          ),
          const NavigationDestination(
            icon: Icon(Icons.store_outlined),
            selectedIcon: Icon(Icons.store_rounded, color: AppColors.primary),
            label: 'التجار',
          ),
          NavigationDestination(
            icon: _badgedIcon(Icons.assignment_return_outlined, pendingReturns),
            selectedIcon: _badgedIcon(
              Icons.assignment_return_rounded,
              pendingReturns,
              color: AppColors.primary,
            ),
            label: 'المرجوعات',
          ),
          NavigationDestination(
            icon: _badgedIcon(Icons.notifications_outlined, unreadNotifs),
            selectedIcon: _badgedIcon(
              Icons.notifications_rounded,
              unreadNotifs,
              color: AppColors.primary,
            ),
            label: 'الإشعارات',
          ),
        ],
      ),
    );
  }
}
