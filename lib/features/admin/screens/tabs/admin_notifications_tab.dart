import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_text_styles.dart';
import '../../../../../core/constants/app_adaptive_colors.dart';
import '../../../../../core/services/realtime_hub.dart';
import '../../../../../core/services/local_storage.dart';
import '../../services/admin_service.dart';
import '../../widgets/orders/order_detail_sheet.dart';

final _broadcastNotificationsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  return ref.read(adminServiceProvider).getNotifications();
});

class AdminNotificationsTab extends ConsumerStatefulWidget {
  final VoidCallback? onNavigateToReturns;
  final VoidCallback? onNavigateToOrders;
  const AdminNotificationsTab({
    super.key,
    this.onNavigateToReturns,
    this.onNavigateToOrders,
  });

  @override
  ConsumerState<AdminNotificationsTab> createState() =>
      _AdminNotificationsTabState();
}

class _AdminNotificationsTabState extends ConsumerState<AdminNotificationsTab> {
  int _selectedSegment = 0; // 0: تنبيهات الطلبات والنظام، 1: إرسال وبث إشعار
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendBroadcast() async {
    if (_titleCtrl.text.trim().isEmpty || _bodyCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'يرجى إدخال عنوان ونص الإشعار أولاً',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await ref.read(adminServiceProvider).sendNotification(
            title: _titleCtrl.text.trim(),
            body: _bodyCtrl.text.trim(),
          );

      if (mounted) {
        _titleCtrl.clear();
        _bodyCtrl.clear();
        ref.invalidate(_broadcastNotificationsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم إرسال الإشعار لجميع التجار بنجاح ✅',
                style: TextStyle(fontFamily: 'Cairo')),
            backgroundColor: AppColors.primary,
            behavior: SnackBarBehavior.floating,
            shape: StadiumBorder(),
            margin: EdgeInsets.all(16),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('فشل الإرسال: $e',
                style: const TextStyle(fontFamily: 'Cairo')),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: const StadiumBorder(),
            margin: const EdgeInsets.all(16),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _markAllAlertsAsRead() async {
    final uid = AppStorage.userId ?? '';
    if (uid.isEmpty) return;
    try {
      await ref.read(realtimeNotifsProvider.notifier).markAllRead(uid);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم تحديد جميع التنبيهات كمقروءة ✅',
                style: TextStyle(fontFamily: 'Cairo')),
            backgroundColor: AppColors.primary,
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final unreadAlertsCount = ref.watch(unreadCountProvider);

    return SafeArea(
      child: Column(
        children: [
          // ── الهيدر والتبديل بين التنبيهات والبث ──
          Container(
            color: context.bgHeader,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'مركز الإشعارات والتنبيهات',
                      style: AppTextStyles.headlineMedium.copyWith(
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                        fontSize: 18,
                      ),
                    ),
                    if (_selectedSegment == 0 && unreadAlertsCount > 0)
                      TextButton.icon(
                        onPressed: _markAllAlertsAsRead,
                        icon: const Icon(Icons.done_all_rounded, size: 16),
                        label: const Text(
                          'تحديد كمقروء',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 11),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // ── شريط التبديل المزدوج ──
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: context.bgPage,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.borderColor),
                  ),
                  child: Row(
                    children: [
                      // تبويب تنبيهات النظام والطلبات
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedSegment = 0),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _selectedSegment == 0
                                  ? context.bgCard
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: _selectedSegment == 0
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.05),
                                        blurRadius: 4,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.notifications_active_rounded,
                                  size: 16,
                                  color: _selectedSegment == 0
                                      ? AppColors.primary
                                      : Colors.grey,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'تنبيهات الطلبات',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    fontWeight: _selectedSegment == 0
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: _selectedSegment == 0
                                        ? AppColors.primary
                                        : Colors.grey,
                                  ),
                                ),
                                if (unreadAlertsCount > 0) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.red,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '$unreadAlertsCount',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 10,
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      // تبويب إرسال إشعار للتجار
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedSegment = 1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _selectedSegment == 1
                                  ? context.bgCard
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: _selectedSegment == 1
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.05),
                                        blurRadius: 4,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.campaign_rounded,
                                  size: 16,
                                  color: _selectedSegment == 1
                                      ? AppColors.primary
                                      : Colors.grey,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'بث إشعار للتجار',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    fontWeight: _selectedSegment == 1
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: _selectedSegment == 1
                                        ? AppColors.primary
                                        : Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── المحتوى وفق التبويب المحدد ──
          Expanded(
            child: _selectedSegment == 0
                ? _LiveSystemAlertsView(
                    onNavigateToReturns: widget.onNavigateToReturns,
                    onNavigateToOrders: widget.onNavigateToOrders,
                  )
                : _buildBroadcastSenderView(),
          ),
        ],
      ),
    );
  }

  // ══ قسم بث الإشعارات للتاجر ══
  Widget _buildBroadcastSenderView() {
    final broadcastAsync = ref.watch(_broadcastNotificationsProvider);

    return CustomScrollView(
      slivers: [
        // نموذج الإرسال
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.bgCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _titleCtrl,
                    decoration: _inputDec('عنوان الإشعار العام'),
                    style: TextStyle(
                        fontFamily: 'Cairo', color: context.textPrimary),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _bodyCtrl,
                    maxLines: 3,
                    decoration: _inputDec('نص الإشعار والرسالة للتجار...'),
                    style: TextStyle(
                        fontFamily: 'Cairo', color: context.textPrimary),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: _sending ? null : _sendBroadcast,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      _sending ? 'جاري الإرسال...' : 'إرسال لجميع التجار فوراً',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // سجل الإشعارات السابقة
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 10),
            child: Text(
              'سجل الإشعارات المرسلة مسبقاً',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: Colors.grey,
              ),
            ),
          ),
        ),

        broadcastAsync.when(
          loading: () => const SliverToBoxAdapter(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),
          ),
          error: (_, __) => const SliverToBoxAdapter(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('فشل تحميل السجل',
                    style: TextStyle(fontFamily: 'Cairo')),
              ),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return const SliverToBoxAdapter(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('لم يُرسَل أي إشعار بعد',
                        style: TextStyle(fontFamily: 'Cairo', color: Colors.grey)),
                  ),
                ),
              );
            }
            return SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) {
                  final n = list[i];
                  final rawDate = n['created_at'];
                  final date = rawDate is Timestamp
                      ? rawDate.toDate()
                      : DateTime.tryParse(rawDate?.toString() ?? '');

                  return Container(
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.bgCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.campaign_rounded,
                              color: AppColors.primary, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                n['title'] ?? '',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                n['body'] ?? '',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  color: Colors.grey[600],
                                ),
                              ),
                              if (date != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '${date.day}/${date.month}/${date.year} — ${date.hour}:${date.minute.toString().padLeft(2, '0')}',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    color: Colors.grey[400],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
                childCount: list.length,
              ),
            );
          },
        ),

        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }

  InputDecoration _inputDec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle:
            const TextStyle(fontFamily: 'Cairo', color: Color(0xFFAAAAAA)),
        filled: true,
        fillColor: context.bgPage,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.borderColor),
        ),
      );
}

// ══════════════════════════════════════════════════════════════
// ⚡ قائمة تنبيهات النظام والطلبات الواردة لحظياً
// ══════════════════════════════════════════════════════════════
class _LiveSystemAlertsView extends ConsumerWidget {
  final VoidCallback? onNavigateToReturns;
  final VoidCallback? onNavigateToOrders;
  const _LiveSystemAlertsView({
    this.onNavigateToReturns,
    this.onNavigateToOrders,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifs = ref.watch(realtimeNotifsProvider);

    if (notifs.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.notifications_none_rounded,
                size: 48,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'لا توجد تنبيهات جديدة',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: context.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'ستظهر هنا إشعارات الطلبات الجديدة والمرتجعات فور وصولها',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: context.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: notifs.length,
      itemBuilder: (context, i) {
        final alert = notifs[i];
        return _AlertNotificationCard(
          alert: alert,
          onNavigateToReturns: onNavigateToReturns,
          onNavigateToOrders: onNavigateToOrders,
        );
      },
    );
  }
}

class _AlertNotificationCard extends ConsumerWidget {
  final Map<String, dynamic> alert;
  final VoidCallback? onNavigateToReturns;
  final VoidCallback? onNavigateToOrders;
  const _AlertNotificationCard({
    required this.alert,
    this.onNavigateToReturns,
    this.onNavigateToOrders,
  });

  Future<void> _handleTap(BuildContext context, WidgetRef ref) async {
    final notifId = alert['id']?.toString() ?? '';
    final isRead = alert['is_read'] == true;
    final orderId = alert['order_id']?.toString() ?? '';
    final type = alert['type']?.toString() ?? '';

    if (!isRead && notifId.isNotEmpty) {
      unawaited(
        ref
            .read(adminServiceProvider)
            .markNotificationRead(notifId)
            .catchError((_) {}),
      );
    }

    if (orderId.isNotEmpty) {
      final order = await ref.read(adminServiceProvider).getOrderById(orderId);
      if (!context.mounted) return;
      if (order != null) {
        await showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => OrderDetailSheet(
            order: order,
            onStatusChanged: () {
              ref.read(adminServiceProvider).invalidateStatsCache();
              ref.invalidate(adminStatsProvider);
              ref.invalidate(adminTodayStatsProvider);
            },
          ),
        );
        return;
      }
    }

    if (type == 'return_request') {
      onNavigateToReturns?.call();
    } else if (orderId.isNotEmpty) {
      onNavigateToOrders?.call();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = alert['title']?.toString() ?? 'تنبيه نظام';
    final body = alert['body']?.toString() ?? '';
    final type = alert['type']?.toString() ?? '';
    final isRead = alert['is_read'] == true;
    final orderId = alert['order_id']?.toString() ?? '';

    final rawDate = alert['created_at'];
    final date = rawDate is Timestamp
        ? rawDate.toDate()
        : DateTime.tryParse(rawDate?.toString() ?? '');

    // تخصيص الأيقونة واللون وفق نوع الحدث
    final Color badgeColor;
    final IconData badgeIcon;

    switch (type) {
      case 'new_order':
        badgeColor = const Color(0xFFF39C12);
        badgeIcon = Icons.add_shopping_cart_rounded;
        break;
      case 'return_request':
        badgeColor = const Color(0xFF9B59B6);
        badgeIcon = Icons.assignment_return_rounded;
        break;
      case 'order_cancelled':
        badgeColor = const Color(0xFFE74C3C);
        badgeIcon = Icons.cancel_rounded;
        break;
      case 'order_delivered':
        badgeColor = const Color(0xFF27AE60);
        badgeIcon = Icons.check_circle_rounded;
        break;
      default:
        badgeColor = AppColors.primary;
        badgeIcon = Icons.notifications_active_rounded;
    }

    return InkWell(
      onTap: () => _handleTap(context, ref),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isRead ? context.bgCard : badgeColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isRead
                ? context.borderColor
                : badgeColor.withValues(alpha: 0.35),
            width: isRead ? 1 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(badgeIcon, size: 20, color: badgeColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 14,
                            fontWeight:
                                isRead ? FontWeight.w600 : FontWeight.w800,
                            color: context.textPrimary,
                          ),
                        ),
                      ),
                      if (!isRead)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: badgeColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  if (body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      body,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: context.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (date != null)
                        Text(
                          _formatTime(date),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            color: context.textHint,
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                      if (orderId.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'عرض الطلب: ${orderId.length > 8 ? orderId.substring(0, 8) : orderId}',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: badgeColor,
                                ),
                              ),
                              const SizedBox(width: 3),
                              Icon(Icons.open_in_new_rounded,
                                  size: 11, color: badgeColor),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'الآن';
    if (diff.inMinutes < 60) return 'منذ ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'منذ ${diff.inHours} ساعة';
    if (diff.inDays < 7) return 'منذ ${diff.inDays} يوم';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}
