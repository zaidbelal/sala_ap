import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/local_storage.dart';
import '../../../../core/services/realtime_hub.dart';
import '../orders/models/order_model.dart';
import '../orders/screens/order_status_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:go_router/go_router.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _isMarkingRead = false;

  Future<void> _markAllRead() async {
    if (_isMarkingRead || !mounted) return;
    if (ref.read(unreadCountProvider) == 0) return;
    final uid = AppStorage.userId ?? '';
    if (uid.isEmpty) return;
    setState(() => _isMarkingRead = true);
    try {
      await ref.read(realtimeNotifsProvider.notifier).markAllRead(uid);
    } finally {
      if (mounted) setState(() => _isMarkingRead = false);
    }
  }

  Future<void> _onNotificationTap(Map<String, dynamic> data) async {
    HapticFeedback.selectionClick();
    final id = data['id']?.toString() ?? '';
    final isRead = data['is_read'] == true;
    if (!isRead && id.isNotEmpty) {
      ref.read(realtimeNotifsProvider.notifier).markRead(id);
    }

    final orderId = data['order_id']?.toString().trim() ?? '';
    if (orderId.isEmpty || AppStorage.isDriver || AppStorage.hasAdminAccess) {
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('orders')
          .doc(orderId)
          .get();
      if (!mounted) return;
      if (doc.exists && doc.data() != null) {
        final order = OrderModel.fromJson({'id': doc.id, ...doc.data()!});
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => OrderStatusScreen(order: order)),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر فتح تفاصيل الطلب حالياً',
              style: TextStyle(fontFamily: 'Cairo')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _handleBack(BuildContext context) {
    try {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
        return;
      }
    } catch (_) {}

    if (AppStorage.hasAdminAccess) {
      context.go('/admin');
    } else if (AppStorage.isDriver) {
      context.go('/driver');
    } else {
      context.go('/merchant');
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifs = ref.watch(realtimeNotifsProvider);
    final unreadCount = ref.watch(unreadCountProvider);
    final notificationsNotifier = ref.read(realtimeNotifsProvider.notifier);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack(context);
      },
      child: Scaffold(
        backgroundColor: context.bgPage,
        body: SafeArea(
          child: Column(
            children: [
              // ── Header ──
              Container(
                color: context.bgHeader,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => _handleBack(context),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: context.bgPage,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.arrow_back_ios_new_rounded,
                            size: 16, color: context.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'الإشعارات',
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: context.textPrimary),
                      ),
                    ),
                    if (unreadCount > 0)
                      TextButton.icon(
                        onPressed: _isMarkingRead ? null : _markAllRead,
                        icon: _isMarkingRead
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.done_all_rounded, size: 17),
                        label: const Text(
                          'قراءة الكل',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.w700),
                        ),
                      )
                    else
                      const Icon(Icons.notifications_rounded,
                          color: AppColors.primary, size: 22),
                  ],
                ),
              ),

              // ── القائمة ──
              Expanded(
                child: notifs.isEmpty
                    ? _EmptyNotif()
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                        itemCount: notifs.length +
                            (notificationsNotifier.hasMore &&
                                    notifs.length >= 50
                                ? 1
                                : 0),
                        itemBuilder: (context, i) {
                          if (i < notifs.length) {
                            return _NotifCard(
                              data: notifs[i],
                              onTap: () => _onNotificationTap(notifs[i]),
                            );
                          }
                          final userId = AppStorage.userId ?? '';
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: notificationsNotifier.isLoadingMore
                                  ? const CircularProgressIndicator()
                                  : TextButton.icon(
                                      onPressed: () => notificationsNotifier
                                          .loadMore(userId),
                                      icon:
                                          const Icon(Icons.expand_more_rounded),
                                      label: Text(
                                        notificationsNotifier.loadMoreError ??
                                            'تحميل الإشعارات الأقدم',
                                      ),
                                    ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════
class _NotifCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback? onTap;
  const _NotifCard({required this.data, this.onTap});

  @override
  Widget build(BuildContext context) {
    final title = data['title']?.toString() ?? 'إشعار';
    final body = data['body']?.toString() ?? '';
    final isRead = data['is_read'] == true;
    final hasOrder = (data['order_id']?.toString().trim() ?? '').isNotEmpty;
    final createdAt = data['created_at'] != null
        ? (data['created_at'] is Timestamp
            ? (data['created_at'] as Timestamp).toDate()
            : DateTime.tryParse(data['created_at'].toString()))
        : null;

    const color = AppColors.primary;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isRead ? context.bgCard : color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isRead
                ? context.borderColor
                : color.withValues(alpha: 0.3),
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 6),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.notifications_rounded,
                  size: 20, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(title,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: context.textPrimary,
                              fontWeight:
                                  isRead ? FontWeight.w600 : FontWeight.w800)),
                    ),
                    if (!isRead)
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                            color: color, shape: BoxShape.circle),
                      ),
                    if (hasOrder) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.arrow_forward_ios_rounded,
                          size: 12, color: context.iconSecondary),
                    ],
                  ]),
                  if (body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: context.textSecondary,
                            height: 1.5)),
                  ],
                  if (createdAt != null) ...[
                    const SizedBox(height: 6),
                    Text(_formatTime(createdAt),
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 10,
                            color: context.textHint)),
                  ],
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

// ════════════════════════════════════════
class _EmptyNotif extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.07),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.notifications_off_outlined,
                size: 48, color: AppColors.primary),
          ),
          const SizedBox(height: 16),
          const Text('لا توجد إشعارات',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('ستظهر هنا إشعارات الطلبات',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  color: context.textSecondary)),
        ],
      ),
    );
  }
}
