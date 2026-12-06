import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/services/local_storage.dart';
import '../widgets/driver_actions_helper.dart';
import '../widgets/driver_route_map_sheet.dart';
import '../widgets/new_order_sheet.dart';
import 'driver_order_detail_screen.dart';
import 'driver_stats_screen.dart';
import 'driver_history_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/services/realtime_hub.dart';
import 'package:wissal/features/auth/login/services/auth_service.dart';
import 'package:wissal/features/merchant/orders/services/orders_service.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/widgets/signature_pad_dialog.dart';

class DriverHomeScreen extends ConsumerStatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  ConsumerState<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends ConsumerState<DriverHomeScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _sheetOpen = false;
  bool _isAvailable = true;
  final db = FirebaseFirestore.instance;

  final List<Map<String, dynamic>> _newOrderQueue = [];
  final Set<String> _declinedOrderIds = {};
  final Map<String, String> _cachedSignatures = {};
  ProviderSubscription? _ordersSubscription;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    final initialOrders = ref.read(realtimeConfirmedOrdersProvider);
    final Set<String> knownOrderIds = {
      for (final order in initialOrders)
        if ((order['id']?.toString() ?? '').isNotEmpty) order['id'].toString(),
    };
    _ordersSubscription = ref.listenManual<List<Map<String, dynamic>>>(
      realtimeConfirmedOrdersProvider,
      (prev, next) {
        if (!_isAvailable) return;
        final newOrders = next.where((e) {
          final id = e['id']?.toString() ?? '';
          return id.isNotEmpty &&
              !knownOrderIds.contains(id) &&
              !_declinedOrderIds.contains(id);
        }).toList();

        for (final order in newOrders) {
          final id = order['id']?.toString() ?? '';
          knownOrderIds.add(id);
          final assignedDriver = order['driver_id'] as String?;
          if (assignedDriver == null || assignedDriver.isEmpty) {
            _onNewOrder(id, order);
          }
        }
      },
    );
  }

  @override
  void dispose() {
    _ordersSubscription?.close();
    _ordersSubscription = null;
    _tabCtrl.dispose();
    _newOrderQueue.clear();
    super.dispose();
  }

  // ══ استقبال طلب جديد من RealtimeHub مع طابور معالجة محكوم السعة ══
  void _onNewOrder(String orderId, Map<String, dynamic> data) {
    if (!mounted || !_isAvailable) return;
    _newOrderQueue.removeWhere((item) => item['id'] == orderId);
    if (_newOrderQueue.length >= 10) {
      _newOrderQueue.removeAt(0);
    }
    _newOrderQueue.add({'id': orderId, 'data': data});
    if (!_sheetOpen) {
      _processNextOrderInQueue();
    }
  }

  Future<void> _processNextOrderInQueue() async {
    if (!mounted || _newOrderQueue.isEmpty || !_isAvailable) return;
    if (_sheetOpen) return;

    // إذا كان السائق في شاشة فرعية (التفاصيل/الإحصائيات/السجل)، ننتظر عودته للشاشة الرئيسية
    final isTopRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (!isTopRoute) {
      Future.delayed(
        const Duration(seconds: 2),
        _processNextOrderInQueue,
      );
      return;
    }

    _sheetOpen = true;
    final next = _newOrderQueue.removeAt(0);
    final orderId = next['id'] as String;
    final data = next['data'] as Map<String, dynamic>;

    try {
      final accepted = await NewOrderSheet.show(
        context,
        orderId: orderId,
        data: data,
      );

      if (accepted == true && mounted) {
        await _acceptOrder(orderId, data);
      } else {
        _declinedOrderIds.add(orderId);
      }
    } catch (_) {
    } finally {
      _sheetOpen = false;
      if (mounted && _newOrderQueue.isNotEmpty && _isAvailable) {
        Future.delayed(
          const Duration(milliseconds: 250),
          _processNextOrderInQueue,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final confirmedOrders = ref.watch(realtimeConfirmedOrdersProvider);
    final shippedOrders = ref.watch(realtimeMyShippedOrdersProvider);

    return Scaffold(
      backgroundColor: context.bgPage,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(shippedOrders),
            _buildTabBar(confirmedOrders.length, shippedOrders.length),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _OrdersListFromProvider(
                    orders: confirmedOrders,
                    emptyIcon: Icons.inbox_outlined,
                    emptyText: 'لا توجد طلبات جاهزة للاستلام',
                    status: 'confirmed',
                    onAction: _handleAction,
                    onTap: _openDetail,
                  ),
                  _OrdersListFromProvider(
                    orders: shippedOrders,
                    emptyIcon: Icons.check_circle_outline_rounded,
                    emptyText: 'لا توجد طلبات قيد التوصيل',
                    status: 'shipped',
                    onAction: _handleAction,
                    onTap: _openDetail,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ══ الهيدر ══
  Widget _buildHeader(List<Map<String, dynamic>> shippedOrders) {
    final activeCount = shippedOrders.length;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B5E20), Color(0xFF1B8E3D), Color(0xFF25C25A)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              // ── أيقونة المندوب ──
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(Icons.delivery_dining_rounded,
                    color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),

              // ── الاسم والحالة ──
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مرحباً ${AppStorage.userName ?? 'المندوب'} 👋',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: _isAvailable
                                ? const Color(0xFF69F0AE)
                                : Colors.orangeAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          activeCount > 0
                              ? '$activeCount طلب قيد التوصيل'
                              : (_isAvailable
                                  ? 'متاح لاستقبال الطلبات'
                                  : 'في وضع الاستراحة'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── أزرار الهيدر ──
              Row(
                children: [
                  _HeaderIconBtn(
                    icon: Icons.history_rounded,
                    tooltip: 'السجل',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const DriverHistoryScreen()),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _HeaderIconBtn(
                    icon: Icons.bar_chart_rounded,
                    tooltip: 'الإحصائيات والعهدة',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const DriverStatsScreen()),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _HeaderIconBtn(
                    icon: Icons.logout_rounded,
                    tooltip: 'تسجيل الخروج',
                    onTap: _confirmLogout,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              // تبديل حالة التوفر (متاح / استراحة)
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _isAvailable = !_isAvailable);
                  if (_isAvailable && _newOrderQueue.isNotEmpty) {
                    _processNextOrderInQueue();
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _isAvailable
                        ? Colors.white.withValues(alpha: 0.20)
                        : Colors.orange.withValues(alpha: 0.90),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isAvailable
                            ? Icons.notifications_active_rounded
                            : Icons.pause_circle_filled_rounded,
                        color: Colors.white,
                        size: 14,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _isAvailable ? 'متاح للطلبات' : 'استراحة (إيقاف التنبيه)',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const RealtimeIndicator(),
              const Spacer(),
              if (shippedOrders.isNotEmpty)
                GestureDetector(
                  onTap: () => DriverRouteMapSheet.show(
                    context,
                    orders: shippedOrders,
                    onOpenOrder: _openDetail,
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.route_rounded,
                            color: Color(0xFF1B8E3D), size: 15),
                        SizedBox(width: 4),
                        Text(
                          'خريطة المسار',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1B8E3D),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ══ TabBar ══
  Widget _buildTabBar(int confirmedCount, int shippedCount) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TabBar(
        controller: _tabCtrl,
        labelStyle: const TextStyle(
            fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.w700),
        unselectedLabelStyle:
            const TextStyle(fontFamily: 'Cairo', fontSize: 13),
        labelColor: Colors.white,
        unselectedLabelColor: context.textSecondary,
        indicator: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        padding: const EdgeInsets.all(4),
        tabs: [
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('📦 جاهزة للاستلام'),
                if (confirmedCount > 0) ...[
                  const SizedBox(width: 6),
                  _Badge(count: confirmedCount, color: Colors.orange),
                ],
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('🚚 قيد التوصيل'),
                if (shippedCount > 0) ...[
                  const SizedBox(width: 6),
                  _Badge(count: shippedCount, color: Colors.blue),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══ فتح تفاصيل الطلب ══
  void _openDetail(String orderId, Map<String, dynamic> data) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DriverOrderDetailScreen(
          orderId: orderId,
          data: data,
          onAction: _handleAction,
        ),
      ),
    );
  }

  // ══ تأكيد تسجيل الخروج ══
  Future<void> _confirmLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('تسجيل الخروج',
            style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w800,
                color: ctx.textPrimary)),
        content: Text('هل تريد تسجيل الخروج؟',
            style: TextStyle(fontFamily: 'Cairo', color: ctx.textSecondary)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء',
                  style: TextStyle(fontFamily: 'Cairo', color: Colors.grey))),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
              child: const Text('خروج', style: TextStyle(fontFamily: 'Cairo'))),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      await ref.read(authServiceProvider).signOut();
    } catch (_) {}

    if (mounted) {
      context.go('/login');
    }
  }

  /// قبول الطلب مباشرة من الشيت
  Future<void> _acceptOrder(String orderId, Map<String, dynamic> data) async {
    if (!mounted) return;

    final driverId = AppStorage.userId;
    if (driverId == null || driverId.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('خطأ: السائق غير مسجل الدخول بشكل صحيح',
              style: TextStyle(fontFamily: 'Cairo')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    BuildContext? dialogContext;
    bool dialogOpen = true;
    bool dismissedBeforeBuild = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        if (dismissedBeforeBuild) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (ctx.mounted &&
                Navigator.of(ctx, rootNavigator: true).canPop()) {
              Navigator.of(ctx, rootNavigator: true).pop();
            }
          });
        } else {
          dialogContext = ctx;
        }
        return const PopScope(
          canPop: false,
          child: Center(
              child: CircularProgressIndicator(color: AppColors.primary)),
        );
      },
    );

    void closeLoadingDialog() {
      if (!dialogOpen) return;
      dialogOpen = false;
      dismissedBeforeBuild = true;
      final ctx = dialogContext;
      if (ctx != null &&
          ctx.mounted &&
          Navigator.of(ctx, rootNavigator: true).canPop()) {
        Navigator.of(ctx, rootNavigator: true).pop();
      }
      dialogContext = null;
    }

    try {
      await OrdersService.assignOrderToDriver(
        orderId: orderId,
      ).timeout(const Duration(seconds: 10));

      closeLoadingDialog();
      HapticFeedback.mediumImpact();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(children: [
              Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Text('✅ تم قبول الطلب — أنت في الطريق!',
                  style: TextStyle(fontFamily: 'Cairo')),
            ]),
            backgroundColor: AppColors.primary,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            margin: const EdgeInsets.all(16),
          ),
        );
        Future.delayed(
            const Duration(milliseconds: 300), () => _tabCtrl.animateTo(1));
      }
    } catch (e) {
      closeLoadingDialog();
      if (mounted) {
        final err = e.toString().toLowerCase();
        final message = (err.contains('network') ||
                err.contains('timeout') ||
                err.contains('socket'))
            ? 'تعذر الاتصال بالخادم، يرجى التحقق من اتصالك بالإنترنت'
            : (err.contains('another') || err.contains('مندوب آخر'))
                ? 'تم استلام هذا الطلب من قبل مندوب آخر مسبقاً'
                : 'تعذر قبول الطلب في الوقت الحالي، يرجى المحاولة مجدداً';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message, style: const TextStyle(fontFamily: 'Cairo')),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    }
  }

  bool _isHandlingAction = false;

  Future<bool> _handleAction(
    String orderId,
    String action,
    String merchantName, {
    bool skipConfirm = true,
  }) async {
    if (_isHandlingAction) return false;
    _isHandlingAction = true;

    try {
      final isPickup = action == 'pick_up';
      final actionLabel = isPickup ? 'استلام من المستودع' : 'تأكيد التسليم';
      final actionColor = isPickup ? Colors.blue : AppColors.primary;

      final shippedList = ref.read(realtimeMyShippedOrdersProvider);
      final orderMap = shippedList.firstWhere(
        (o) => o['id'] == orderId,
        orElse: () => <String, dynamic>{},
      );
      final orderTotal = (orderMap['total_amount'] as num?)?.toDouble() ??
          (orderMap['total'] as num?)?.toDouble() ??
          0.0;
      final payMethod =
          (orderMap['payment_method'] ?? 'cash').toString().toLowerCase();
      final isCashOrder = !isPickup && payMethod == 'cash' && orderTotal > 0;

      if (!skipConfirm || isCashOrder) {
        final confirmMsg = isPickup
            ? 'هل استلمت طلب "$merchantName" من المستودع وأنت في الطريق؟'
            : (isCashOrder
                ? 'هل تم تسليم طلب "$merchantName" وتحصيل مبلغ ${orderTotal.toStringAsFixed(0)} ر.ي نقداً؟'
                : 'هل تم تسليم طلب "$merchantName" للعميل بنجاح؟');

        final confirm = await showModalBottomSheet<bool>(
          context: context,
          backgroundColor: Colors.transparent,
          builder: (sheetCtx) => Container(
            padding: EdgeInsets.fromLTRB(
                24, 12, 24, 24 + MediaQuery.of(sheetCtx).padding.bottom),
            decoration: BoxDecoration(
              color: sheetCtx.bgCard,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: sheetCtx.borderColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: actionColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isPickup
                        ? Icons.inventory_rounded
                        : (isCashOrder
                            ? Icons.payments_rounded
                            : Icons.check_circle_rounded),
                    color: actionColor,
                    size: 36,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isCashOrder ? 'تأكيد تحصيل الكاش والتسليم' : actionLabel,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: sheetCtx.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  confirmMsg,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    color: sheetCtx.textSecondary,
                    height: 1.6,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheetCtx, false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: sheetCtx.borderColor),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text('إلغاء',
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                color: sheetCtx.textSecondary)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: () => Navigator.pop(sheetCtx, true),
                        icon: Icon(
                            isPickup
                                ? Icons.inventory_rounded
                                : Icons.check_rounded,
                            size: 18),
                        label: Text(
                          isCashOrder ? 'تم التحصيل ← التوقيع' : actionLabel,
                          style: const TextStyle(
                              fontFamily: 'Cairo', fontWeight: FontWeight.w700),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: actionColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

        if (confirm != true || !mounted) return false;
      }

      String? signatureUrl;

      // ── في حالة التسليم: نستخدم التوقيع المخزن أو نطلب التوقيع قبل أي مؤشر تحميل ──
      if (!isPickup) {
        signatureUrl = _cachedSignatures[orderId] ??
            (orderMap['signature_url'] as String?);

        if (signatureUrl == null || signatureUrl.isEmpty) {
          signatureUrl = await DigitalSignatureDialog.show(
            context,
            orderId: orderId,
            merchantName: merchantName,
          );
          if (signatureUrl != null && signatureUrl.isNotEmpty) {
            _cachedSignatures[orderId] = signatureUrl;
          }
        }

        if (signatureUrl == null || signatureUrl.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    '⚠️ تم إلغاء العملية: يجب توقيع التاجر لتأكيد التسليم',
                    style: TextStyle(fontFamily: 'Cairo')),
                backgroundColor: Colors.orange,
              ),
            );
          }
          return false;
        }
      }

      BuildContext? dialogCtx;
      bool dismissedBeforeBuild = false;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (c) {
          if (dismissedBeforeBuild) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (c.mounted && Navigator.of(c, rootNavigator: true).canPop()) {
                Navigator.of(c, rootNavigator: true).pop();
              }
            });
          } else {
            dialogCtx = c;
          }
          return const PopScope(
            canPop: false,
            child: Center(
                child: CircularProgressIndicator(color: AppColors.primary)),
          );
        },
      );

      void dismissDialog() {
        dismissedBeforeBuild = true;
        final ctx = dialogCtx;
        if (ctx != null &&
            ctx.mounted &&
            Navigator.of(ctx, rootNavigator: true).canPop()) {
          Navigator.of(ctx, rootNavigator: true).pop();
        }
        dialogCtx = null;
      }

      try {
        if (isPickup) {
          await OrdersService.assignOrderToDriver(orderId: orderId)
              .timeout(const Duration(seconds: 12));
        } else {
          await OrdersService.deliverOrderByDriver(
            orderId: orderId,
            signatureUrl: signatureUrl,
          ).timeout(const Duration(seconds: 20));
          _cachedSignatures.remove(orderId);
        }
        dismissDialog();
        HapticFeedback.mediumImpact();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Icon(
                      isPickup
                          ? Icons.inventory_rounded
                          : Icons.celebration_rounded,
                      color: Colors.white,
                      size: 18),
                  const SizedBox(width: 8),
                  Text(
                    isPickup
                        ? '✅ تم استلام الطلب من المستودع'
                        : '🎉 تم تأكيد التسليم بنجاح',
                    style: const TextStyle(fontFamily: 'Cairo'),
                  ),
                ],
              ),
              backgroundColor: actionColor,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              margin: const EdgeInsets.all(16),
            ),
          );

          if (isPickup) {
            Future.delayed(const Duration(milliseconds: 300), () {
              if (mounted) _tabCtrl.animateTo(1);
            });
          }
        }
        return true;
      } catch (e) {
        dismissDialog();
        if (mounted) {
          final err = e.toString().toLowerCase();
          final message = (err.contains('network') ||
                  err.contains('timeout') ||
                  err.contains('socket'))
              ? 'تعذر الاتصال بالخادم، يرجى التحقق من اتصالك بالإنترنت'
              : 'تعذر استكمال العملية، يرجى المحاولة مجدداً';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text(message, style: const TextStyle(fontFamily: 'Cairo')),
              backgroundColor: Colors.red,
            ),
          );
        }
        return false;
      }
    } finally {
      _isHandlingAction = false;
    }
  }
}

class _HeaderIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _HeaderIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: Colors.white, size: 19),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════
// قائمة الطلبات
// ══════════════════════════════════════════
class _OrdersListFromProvider extends StatelessWidget {
  final List<Map<String, dynamic>> orders;
  final IconData emptyIcon;
  final String emptyText;
  final String status;
  final Future<bool> Function(String, String, String, {bool skipConfirm})
      onAction;
  final void Function(String, Map<String, dynamic>) onTap;

  const _OrdersListFromProvider({
    required this.orders,
    required this.emptyIcon,
    required this.emptyText,
    required this.status,
    required this.onAction,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final docs = orders;

    if (docs.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(emptyIcon,
                  size: 40, color: AppColors.primary.withValues(alpha: 0.4)),
            ),
            const SizedBox(height: 16),
            Text(
              emptyText,
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15,
                  color: context.textSecondary),
            ),
            const SizedBox(height: 6),
            Text(
              status == 'confirmed'
                  ? 'ستظهر الطلبات هنا فور تأكيدها'
                  : 'الطلبات التي استلمتها ستظهر هنا',
              style: TextStyle(
                  fontFamily: 'Cairo', fontSize: 12, color: context.textHint),
            ),
          ],
        ),
      );
    }

    final sorted = List<Map<String, dynamic>>.from(docs)
      ..sort((a, b) {
        DateTime? parse(dynamic v) {
          if (v is Timestamp) return v.toDate();
          if (v is DateTime) return v;
          if (v is String) return DateTime.tryParse(v);
          return null;
        }

        final aTime = parse(a['created_at']);
        final bTime = parse(b['created_at']);
        if (aTime == null || bTime == null) return 0;
        return bTime.compareTo(aTime);
      });
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
      itemCount: sorted.length,
      itemBuilder: (context, index) {
        final data = sorted[index];
        final orderId = data['id'] as String? ?? '';
        return _DriverOrderCard(
          orderId: orderId,
          data: data,
          onAction: onAction,
          onTap: onTap,
        );
      },
    );
  }
}

// ══════════════════════════════════════════
// بطاقة الطلب للسائق
// ══════════════════════════════════════════
class _DriverOrderCard extends StatelessWidget {
  final String orderId;
  final Map<String, dynamic> data;
  final Future<bool> Function(String, String, String, {bool skipConfirm})
      onAction;
  final void Function(String, Map<String, dynamic>) onTap;

  const _DriverOrderCard({
    required this.orderId,
    required this.data,
    required this.onAction,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final merchantName =
        data['merchant_name'] ?? data['customer_name'] ?? 'غير معروف';
    final storeName = data['store_name'] as String?;
    final phone = (data['phone_number'] ?? data['contact']) as String?;
    final address = (data['delivery_address'] ?? data['store_name']) as String?;
    final lat = (data['latitude'] as num?)?.toDouble();
    final lng = (data['longitude'] as num?)?.toDouble();
    final total = (data['total_amount'] as num?)?.toDouble() ??
        (data['total'] as num?)?.toDouble() ??
        0.0;
    final deliveryFee = (data['delivery_fee'] as num?)?.toDouble() ?? 0.0;
    final status = data['status'] as String? ?? '';
    final isConfirmed = status == 'confirmed' || status == 'preparing';
    final orderNum =
        (data['order_number'] ?? data['invoice_number'] ?? '').toString();
    final notes = data['notes'] as String?;
    final itemsCount = (data['items_count'] as num?)?.toInt() ?? 0;

    String timeAgo = '';
    if (data['created_at'] is Timestamp) {
      final dt = (data['created_at'] as Timestamp).toDate();
      final diff = DateTime.now().difference(dt);
      if (diff.inMinutes < 60) {
        timeAgo = 'منذ ${diff.inMinutes} دقيقة';
      } else if (diff.inHours < 24) {
        timeAgo = 'منذ ${diff.inHours} ساعة';
      } else {
        timeAgo = 'منذ ${diff.inDays} يوم';
      }
    }

    return GestureDetector(
      onTap: () => onTap(orderId, data),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isConfirmed
                ? Colors.blue.withValues(alpha: 0.22)
                : AppColors.primary.withValues(alpha: 0.22),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: context.shadowColor,
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            // ── شريط الحالة العلوي ──
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: isConfirmed
                    ? Colors.blue.withValues(alpha: 0.08)
                    : AppColors.primary.withValues(alpha: 0.08),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Row(
                children: [
                  Icon(
                    isConfirmed
                        ? Icons.inventory_2_rounded
                        : Icons.local_shipping_rounded,
                    size: 14,
                    color: isConfirmed ? Colors.blue : AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isConfirmed ? 'جاهز للاستلام' : 'قيد التوصيل',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isConfirmed ? Colors.blue : AppColors.primary,
                    ),
                  ),
                  if (deliveryFee > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'أجرتك: ${deliveryFee.toStringAsFixed(0)} ر.ي',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.teal,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (timeAgo.isNotEmpty)
                    Text(
                      timeAgo,
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10,
                          color: context.textSecondary),
                    ),
                ],
              ),
            ),

            // ── محتوى البطاقة ──
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              merchantName.toString(),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: context.textPrimary,
                              ),
                            ),
                            if (storeName != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                storeName,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: context.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${total.toStringAsFixed(0)} ر.ي',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color:
                                  isConfirmed ? Colors.blue : AppColors.primary,
                            ),
                          ),
                          if (orderNum.isNotEmpty)
                            Text(
                              '#$orderNum',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                color: context.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),
                  if (address != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on_rounded,
                            color: Colors.orange, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            address,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: context.textSecondary,
                              height: 1.5,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),

                  // ── شريط الاتصال والملاحة بلمسة واحدة ──
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (phone != null && phone.trim().isNotEmpty) ...[
                        Expanded(
                          child: _QuickCardAction(
                            icon: Icons.call_rounded,
                            label: 'اتصال',
                            color: const Color(0xFF1B8E3D),
                            onTap: () =>
                                DriverActionsHelper.callPhone(context, phone),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _QuickCardAction(
                            icon: Icons.chat_rounded,
                            label: 'واتساب',
                            color: const Color(0xFF16A085),
                            onTap: () => DriverActionsHelper.openWhatsApp(
                              context,
                              phone,
                              orderNum: orderNum,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (address != null || (lat != null && lng != null))
                        Expanded(
                          child: _QuickCardAction(
                            icon: Icons.navigation_rounded,
                            label: 'GPS',
                            color: Colors.blue,
                            onTap: () =>
                                DriverActionsHelper.launchGpsNavigation(
                              context,
                              lat: lat,
                              lng: lng,
                              address: address,
                            ),
                          ),
                        ),
                      if (phone != null && phone.trim().isNotEmpty) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () =>
                              DriverActionsHelper.copyPhone(context, phone),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 7),
                            decoration: BoxDecoration(
                              color: context.bgInput,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: context.borderColor),
                            ),
                            child: Icon(Icons.copy_rounded,
                                size: 15, color: context.textSecondary),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // ── ملاحظات ──
                  if (notes != null && notes.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.amber
                            .withValues(alpha: context.isDark ? 0.14 : 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.sticky_note_2_outlined,
                              size: 13, color: Colors.amber),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              notes,
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  color: context.isDark
                                      ? const Color(0xFFFFD54F)
                                      : const Color(0xFF92400E)),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (itemsCount > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(Icons.inventory_2_outlined,
                            size: 13, color: context.textSecondary),
                        const SizedBox(width: 4),
                        Text(
                          '$itemsCount صنف',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: context.textSecondary),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 12),
                ],
              ),
            ),

            // ── زر السحب للتأكيد المباشر ──
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: _SwipeActionButton(
                label: isConfirmed
                    ? '← اسحب لتأكيد الاستلام'
                    : '← اسحب لتأكيد التسليم',
                color: isConfirmed ? Colors.blue : AppColors.primary,
                icon: isConfirmed
                    ? Icons.inventory_rounded
                    : Icons.check_circle_rounded,
                onConfirmed: () => onAction(
                  orderId,
                  isConfirmed ? 'pick_up' : 'deliver',
                  merchantName.toString(),
                  skipConfirm: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickCardAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickCardAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════
// بادج العدد
// ══════════════════════════════════════════
class _Badge extends StatelessWidget {
  final int count;
  final Color color;
  const _Badge({required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$count',
        style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: Colors.white),
      ),
    );
  }
}

// ══════════════════════════════════════════
// زر السحب لتأكيد الإجراء
// ══════════════════════════════════════════
class _SwipeActionButton extends StatefulWidget {
  final String label;
  final Color color;
  final IconData icon;
  final Future<bool> Function() onConfirmed;

  const _SwipeActionButton({
    required this.label,
    required this.color,
    required this.icon,
    required this.onConfirmed,
  });

  @override
  State<_SwipeActionButton> createState() => _SwipeActionButtonState();
}

class _SwipeActionButtonState extends State<_SwipeActionButton> {
  double _dragX = 0;
  bool _confirmed = false;
  static const double _threshold = 0.75;

  void _onDragUpdate(DragUpdateDetails d, double maxDrag) {
    if (_confirmed) return;
    setState(() {
      _dragX = (_dragX - d.delta.dx).clamp(0.0, maxDrag);
    });
  }

  Future<void> _onDragEnd(DragEndDetails d, double maxDrag) async {
    if (_confirmed) return;
    if (maxDrag > 0 && _dragX / maxDrag >= _threshold) {
      setState(() => _confirmed = true);
      HapticFeedback.mediumImpact();
      await Future.delayed(const Duration(milliseconds: 180));
      if (!mounted) return;
      final success = await widget.onConfirmed();
      if (mounted && !success) {
        setState(() {
          _confirmed = false;
          _dragX = 0;
        });
      }
    } else {
      setState(() => _dragX = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final maxDrag = (constraints.maxWidth - 52.0).clamp(100.0, 600.0);
      final progress = (_dragX / maxDrag).clamp(0.0, 1.0);

      return Container(
        height: 52,
        decoration: BoxDecoration(
          color: widget.color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: widget.color.withValues(alpha: 0.3)),
        ),
        child: Stack(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 50),
              width: _dragX + 52,
              decoration: BoxDecoration(
                color: widget.color.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            Center(
              child: AnimatedOpacity(
                opacity: 1 - progress,
                duration: const Duration(milliseconds: 100),
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: widget.color,
                  ),
                ),
              ),
            ),
            Positioned(
              right: _dragX + 4,
              top: 4,
              child: GestureDetector(
                onHorizontalDragUpdate: (d) => _onDragUpdate(d, maxDrag),
                onHorizontalDragEnd: (d) => _onDragEnd(d, maxDrag),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 50),
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _confirmed ? Colors.green : widget.color,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: widget.color.withValues(alpha: 0.4),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Icon(
                    _confirmed ? Icons.check_rounded : widget.icon,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}
