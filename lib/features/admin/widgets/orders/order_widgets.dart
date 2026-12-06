import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../driver/widgets/driver_actions_helper.dart';
import '../../../merchant/orders/models/order_model.dart';
import '../../services/admin_service.dart';

class OrderSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  const OrderSection(
      {super.key,
      required this.title,
      required this.icon,
      required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(children: [
              Icon(icon, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(title,
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimary)),
            ]),
          ),
          Divider(height: 1, color: context.borderColor),
          Padding(padding: const EdgeInsets.all(12), child: child),
        ],
      ),
    );
  }
}

class OrderInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Color? iconColor;
  final Widget? trailing;
  const OrderInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.iconColor,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 76,
            child: Text(label,
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: context.textSecondary)),
          ),
          if (icon != null) ...[
            Icon(icon, size: 14, color: iconColor),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textPrimary)),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class OrderDetail extends StatelessWidget {
  final IconData icon;
  final String label;
  const OrderDetail({super.key, required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.textSecondary),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: context.textSecondary)),
      ],
    );
  }
}

// ── ألوان وأسماء الحالة موحدة من OrderStatusX ──
class OrderStatusHelper {
  static Color color(String s) => OrderStatusX.parse(s).color;

  static String label(String s) => OrderStatusX.parse(s).label;
  static String payment(String m) => switch (m) {
        'cash' => 'نقدي',
        'transfer' => 'تحويل بنكي',
        'credit' => 'آجل',
        'deferred' => 'آجل',
        _ => m,
      };
}

/// أدوات تواصل موحدة للإدارة (اتصال، واتساب، نسخ)
class AdminContactActions {
  AdminContactActions._();

  static Future<void> call(BuildContext context, String phone) =>
      DriverActionsHelper.callPhone(context, phone);

  static Future<void> copy(BuildContext context, String phone) =>
      DriverActionsHelper.copyPhone(context, phone);

  static Future<void> whatsApp(
    BuildContext context,
    String phone, {
    String? message,
  }) async {
    final waPhone = DriverActionsHelper.normalizeYemenPhone(phone);
    if (waPhone.isEmpty) return;
    HapticFeedback.lightImpact();
    final msg = message ?? 'السلام عليكم، إدارة تطبيق وصًال بخصوص طلبكم';
    final uri =
        Uri.parse('https://wa.me/$waPhone?text=${Uri.encodeComponent(msg)}');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

/// شيت موحد لاختيار السائق وإسناد التوصيل مع عرض حمولة كل سائق الحالية
Future<Map<String, dynamic>?> showAdminDriverPickerSheet(
  BuildContext context,
  AdminService service,
) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.72,
        ),
        decoration: BoxDecoration(
          color: ctx.bgPage,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: ctx.borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  const Icon(Icons.local_shipping_rounded,
                      color: Colors.indigo),
                  const SizedBox(width: 8),
                  Text(
                    'إسناد إلى سائق توصيل',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: ctx.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: ctx.borderColor),
            Flexible(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: service.getDrivers(),
                builder: (c, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(36),
                      child: CircularProgressIndicator(color: AppColors.primary),
                    );
                  }
                  if (snap.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'تعذر جلب قائمة السائقين: ${snap.error}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontFamily: 'Cairo', color: ctx.textSecondary),
                      ),
                    );
                  }
                  final drivers = snap.data ?? const [];
                  if (drivers.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'لا يوجد سائقون مسجلون حالياً.\nيمكنك ترقية مستخدم إلى دور سائق من تبويب التجار والفريق.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          color: ctx.textSecondary,
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(16),
                    itemCount: drivers.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final d = drivers[i];
                      final isActive =
                          d['is_active'] != false && d['is_banned'] != true;
                      final load = (d['active_orders_count'] as int?) ?? 0;
                      final name =
                          (d['full_name'] ?? d['name'] ?? 'سائق بدون اسم')
                              .toString();
                      final phone = d['phone_number']?.toString() ?? '';
                      return Opacity(
                        opacity: isActive ? 1.0 : 0.55,
                        child: ListTile(
                          tileColor: ctx.bgCard,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: ctx.borderColor),
                          ),
                          leading: CircleAvatar(
                            backgroundColor: isActive
                                ? Colors.indigo.withValues(alpha: 0.12)
                                : Colors.red.withValues(alpha: 0.1),
                            child: Icon(
                              Icons.delivery_dining_rounded,
                              color: isActive ? Colors.indigo : Colors.red,
                            ),
                          ),
                          title: Text(
                            name,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.w700,
                              color: ctx.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            isActive
                                ? (phone.isNotEmpty ? phone : 'متاح للتوصيل')
                                : 'حساب موقوف أو محظور',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: ctx.textSecondary,
                            ),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: (load == 0
                                      ? AppColors.primary
                                      : Colors.indigo)
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              load == 0 ? 'متفرغ' : '$load قيد التوصيل',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: load == 0
                                    ? AppColors.primary
                                    : Colors.indigo,
                              ),
                            ),
                          ),
                          onTap: isActive ? () => Navigator.pop(ctx, d) : null,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      );
    },
  );
}

Future<bool> showAdminConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  Color confirmColor = Colors.red,
  String confirmLabel = 'تأكيد',
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: ctx.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        title,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w800,
          color: ctx.textPrimary,
        ),
      ),
      content: Text(
        body,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13,
          color: ctx.textSecondary,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('إلغاء',
              style: TextStyle(fontFamily: 'Cairo', color: ctx.textSecondary)),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: confirmColor,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(confirmLabel,
              style: const TextStyle(
                  fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  return res == true;
}

Future<String?> showAdminReasonDialog(
  BuildContext context, {
  required String title,
  required String hint,
  String confirmLabel = 'تأكيد',
  Color confirmColor = Colors.red,
  bool requiredField = true,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ReasonInputDialog(
      title: title,
      hint: hint,
      confirmLabel: confirmLabel,
      confirmColor: confirmColor,
      requiredField: requiredField,
    ),
  );
}

class _ReasonInputDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String confirmLabel;
  final Color confirmColor;
  final bool requiredField;

  const _ReasonInputDialog({
    required this.title,
    required this.hint,
    required this.confirmLabel,
    required this.confirmColor,
    required this.requiredField,
  });

  @override
  State<_ReasonInputDialog> createState() => _ReasonInputDialogState();
}

class _ReasonInputDialogState extends State<_ReasonInputDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        widget.title,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w800,
          color: context.textPrimary,
        ),
      ),
      content: TextField(
        controller: _ctrl,
        maxLines: 3,
        autofocus: true,
        style: TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: TextStyle(fontFamily: 'Cairo', color: context.textHint),
          filled: true,
          fillColor: context.bgInput,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: context.borderColor),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('إلغاء',
              style:
                  TextStyle(fontFamily: 'Cairo', color: context.textSecondary)),
        ),
        ElevatedButton(
          onPressed: () {
            final text = _ctrl.text.trim();
            if (widget.requiredField && text.isEmpty) return;
            Navigator.pop(context, text.isEmpty ? 'تم الرفض من الإدارة' : text);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: widget.confirmColor,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(widget.confirmLabel,
              style: const TextStyle(
                  fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}
