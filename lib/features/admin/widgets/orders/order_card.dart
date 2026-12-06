import 'package:flutter/material.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../services/admin_service.dart';
import 'order_detail_sheet.dart';
import 'order_widgets.dart';

class OrderCard extends StatelessWidget {
  final AdminOrder order;
  final VoidCallback onStatusChanged;
  final bool selectable;
  final bool selected;
  final VoidCallback? onToggleSelect;

  const OrderCard({
    super.key,
    required this.order,
    required this.onStatusChanged,
    this.selectable = false,
    this.selected = false,
    this.onToggleSelect,
  });

  @override
  Widget build(BuildContext context) {
    final color = OrderStatusHelper.color(order.status);
    final label = OrderStatusHelper.label(order.status);
    final hasDriver =
        order.driverName != null && order.driverName!.trim().isNotEmpty;
    final hasIssue = order.deliveryIssue != null &&
        (order.deliveryIssue!['reason']?.toString().isNotEmpty ?? false);

    return GestureDetector(
      onTap: () {
        if (selectable && onToggleSelect != null) {
          onToggleSelect!();
          return;
        }
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => OrderDetailSheet(
            order: order,
            onStatusChanged: onStatusChanged,
          ),
        );
      },
      onLongPress: onToggleSelect,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.06)
              : context.bgCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.primary : context.borderColor,
            width: selected ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: context.shadowColor,
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            // شريط اللون العلوي
            Container(
              height: 3,
              decoration: BoxDecoration(
                color: color,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (selectable) ...[
                        Checkbox(
                          value: selected,
                          activeColor: AppColors.primary,
                          onChanged: (_) => onToggleSelect?.call(),
                        ),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              order.storeName ?? order.merchantName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: context.textPrimary),
                            ),
                            if (order.storeName != null)
                              Text(order.merchantName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      color: context.textSecondary)),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                          border:
                              Border.all(color: color.withValues(alpha: 0.2)),
                        ),
                        child: Text(label,
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: color)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Divider(height: 1, color: context.borderColor),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      OrderDetail(
                          icon: Icons.tag_rounded,
                          label: order.orderNumber ??
                              (order.id.length >= 8
                                  ? order.id.substring(0, 8).toUpperCase()
                                  : order.id.toUpperCase())),
                      OrderDetail(
                          icon: Icons.attach_money_rounded,
                          label: '${order.total.toStringAsFixed(0)} ر.ي'),
                      OrderDetail(
                          icon: Icons.inventory_2_outlined,
                          label: '${order.itemsCount} أصناف'),
                      OrderDetail(
                          icon: Icons.access_time_rounded,
                          label: _formatDate(order.createdAt)),
                      if (order.phoneNumber != null)
                        OrderDetail(
                            icon: Icons.phone_rounded,
                            label: order.phoneNumber!),
                      if (order.deliveryAddress != null &&
                          order.deliveryAddress!.trim().isNotEmpty)
                        OrderDetail(
                            icon: Icons.location_on_outlined,
                            label: order.deliveryAddress!),
                    ],
                  ),
                  if (hasDriver || hasIssue) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (hasDriver)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.indigo.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.local_shipping_rounded,
                                    size: 13, color: Colors.indigo),
                                const SizedBox(width: 4),
                                Text(
                                  'السائق: ${order.driverName}',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.indigo,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (hasIssue)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.warning_amber_rounded,
                                    size: 13, color: Colors.red),
                                const SizedBox(width: 4),
                                Text(
                                  'بلاغ توصيل: ${order.deliveryIssue!['reason']}',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.red,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.touch_app_rounded,
                          size: 13, color: context.textHint),
                      const SizedBox(width: 4),
                      Text(
                          selectable
                              ? 'اضغط لتحديد الطلب'
                              : 'اضغط للتفاصيل وتغيير الحالة',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: context.textHint)),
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

  String _formatDate(DateTime dt) =>
      '${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
}
