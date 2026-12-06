import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/widgets/app_map.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/features/merchant/orders/services/orders_service.dart';
import '../widgets/driver_actions_helper.dart';

class DriverOrderDetailScreen extends StatefulWidget {
  final String orderId;
  final Map<String, dynamic> data;
  final Future<bool> Function(
    String orderId,
    String action,
    String merchantName, {
    bool skipConfirm,
  }) onAction;

  const DriverOrderDetailScreen({
    super.key,
    required this.orderId,
    required this.data,
    required this.onAction,
  });

  @override
  State<DriverOrderDetailScreen> createState() =>
      _DriverOrderDetailScreenState();
}

class _DriverOrderDetailScreenState extends State<DriverOrderDetailScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loadingItems = true;
  String? _itemsError;
  bool _isSubmittingAction = false;
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _orderStream;

  @override
  void initState() {
    super.initState();
    _orderStream = FirebaseFirestore.instance
        .collection('orders')
        .doc(widget.orderId)
        .snapshots();
    _loadItems();
  }

  Future<void> _loadItems() async {
    if (mounted) {
      setState(() {
        _loadingItems = true;
        _itemsError = null;
      });
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('order_items')
          .where('order_id', isEqualTo: widget.orderId)
          .get();
      if (!mounted) return;
      setState(() {
        _items = snap.docs.map((d) => {'id': d.id, ...d.data()}).toList();
        _loadingItems = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingItems = false;
          _itemsError = 'تعذر تحميل أصناف الطلب، تحقق من الاتصال';
        });
      }
    }
  }

  Future<void> _showReportIssueSheet(
      BuildContext context, Map<String, dynamic> orderData) async {
    const reasons = [
      'العميل لا يرد على الهاتف',
      'المحل / البقالة مغلق حالياً',
      'العنوان غير دقيق أو تعذر الوصول',
      'العميل طلب تأجيل التسليم',
      'رفض العميل استلام الطلب',
    ];
    String selectedReason = reasons.first;
    final notesCtrl = TextEditingController();
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          padding: EdgeInsets.fromLTRB(
            20,
            14,
            20,
            20 +
                MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).padding.bottom,
          ),
          decoration: BoxDecoration(
            color: ctx.bgCard,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ctx.borderColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.orange.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.report_problem_rounded,
                          color: Colors.orange, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'إبلاغ عن تعذر التسليم',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ctx.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...reasons.map((r) {
                  final isSel = r == selectedReason;
                  return InkWell(
                    onTap: () => setModalState(() => selectedReason = r),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isSel
                            ? Colors.orange.withValues(alpha: 0.12)
                            : ctx.bgInput,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSel ? Colors.orange : ctx.borderColor,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isSel
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 18,
                            color: isSel ? Colors.orange : ctx.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              r,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13,
                                fontWeight:
                                    isSel ? FontWeight.w700 : FontWeight.w500,
                                color: ctx.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      color: ctx.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'تفاصيل إضافية للإدارة (اختياري)...',
                    hintStyle: TextStyle(
                        fontFamily: 'Cairo', fontSize: 12, color: ctx.textHint),
                    filled: true,
                    fillColor: ctx.bgInput,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: submitting
                      ? null
                      : () async {
                          setModalState(() => submitting = true);
                          try {
                            await OrdersService.reportDeliveryIssue(
                              orderId: widget.orderId,
                              reason: selectedReason,
                              notes: notesCtrl.text.trim(),
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    '✅ تم إرسال البلاغ للإدارة فوراً',
                                    style: TextStyle(fontFamily: 'Cairo'),
                                  ),
                                  backgroundColor: AppColors.primary,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (_) {
                            if (ctx.mounted) {
                              setModalState(() => submitting = false);
                            }
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'تعذر إرسال البلاغ السحابي حالياً، يمكنك الاتصال بالإدارة مباشرة',
                                    style: TextStyle(fontFamily: 'Cairo'),
                                  ),
                                  backgroundColor: Colors.red,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          }
                        },
                  icon: submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(
                    submitting ? 'جاري الإرسال...' : 'إرسال البلاغ للإدارة',
                    style: const TextStyle(
                        fontFamily: 'Cairo', fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange.shade700,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => notesCtrl.dispose());
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _orderStream,
      builder: (context, snap) {
        final d = (snap.hasData && snap.data!.exists && snap.data!.data() != null)
            ? {'id': snap.data!.id, ...snap.data!.data()!}
            : widget.data;

        final merchantName =
            d['merchant_name'] ?? d['customer_name'] ?? 'غير معروف';
        final storeName = d['store_name'] as String?;
        final phone = (d['phone_number'] ?? d['contact']) as String?;
        final address = (d['delivery_address'] ?? d['store_name']) as String?;
        final lat = (d['latitude'] as num?)?.toDouble();
        final lng = (d['longitude'] as num?)?.toDouble();
        final notes = d['notes'] as String?;
        final deliveryIssue = d['delivery_issue']?.toString().trim() ?? '';
        final total = (d['total_amount'] as num?)?.toDouble() ??
            (d['total'] as num?)?.toDouble() ??
            0.0;
        final deliveryFee = (d['delivery_fee'] as num?)?.toDouble() ?? 0.0;
        final status = d['status'] as String? ?? '';
        final orderNum = (d['order_number'] ?? d['invoice_number'] ?? '').toString();
        final paymentMethod = d['payment_method'] as String? ?? 'cash';
        final isConfirmed = status == 'confirmed' || status == 'preparing';
        final canDriverAct =
            status == 'confirmed' || status == 'preparing' || status == 'shipped' || status == 'on_the_way';

        return Scaffold(
          backgroundColor: context.bgPage,
          appBar: AppBar(
            backgroundColor: context.bgHeader,
            elevation: 0,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(Icons.arrow_back_ios_new_rounded,
                  color: context.textPrimary, size: 20),
              onPressed: () => Navigator.pop(context),
            ),
            title: Column(
              children: [
                Text(
                  'تفاصيل الطلب',
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: context.textPrimary),
                ),
                if (orderNum.isNotEmpty)
                  Text(
                    '#$orderNum',
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: context.textSecondary),
                  ),
              ],
            ),
            actions: [
              if (orderNum.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.copy_rounded,
                      color: AppColors.primary, size: 20),
                  tooltip: 'نسخ رقم الطلب',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: orderNum));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('تم نسخ رقم الطلب',
                            style: TextStyle(fontFamily: 'Cairo')),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── بطاقة الحالة الدقيقة ──
                _StatusBanner(status: status),

                if (deliveryIssue.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border:
                          Border.all(color: Colors.red.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.report_problem_rounded,
                            color: Colors.red, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'بلاغ ميداني: $deliveryIssue',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.red,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),

                // ── بطاقة العميل ──
                _InfoCard(
                  title: 'معلومات العميل',
                  icon: Icons.store_rounded,
                  iconColor: AppColors.primary,
                  children: [
                    _InfoRow(label: 'الاسم', value: merchantName.toString()),
                    if (storeName != null)
                      _InfoRow(label: 'المتجر', value: storeName),
                    if (phone != null && phone.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'الهاتف',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 13,
                                    color: context.textSecondary,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  phone,
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: context.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: _ActionChipBtn(
                                    icon: Icons.call_rounded,
                                    label: 'اتصال',
                                    color: AppColors.primary,
                                    onTap: () => DriverActionsHelper.callPhone(
                                        context, phone),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ActionChipBtn(
                                    icon: Icons.chat_rounded,
                                    label: 'واتساب',
                                    color: const Color(0xFF16A085),
                                    onTap: () =>
                                        DriverActionsHelper.openWhatsApp(
                                      context,
                                      phone,
                                      orderNum: orderNum,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ActionChipBtn(
                                    icon: Icons.copy_rounded,
                                    label: 'نسخ',
                                    color: Colors.blueGrey,
                                    onTap: () => DriverActionsHelper.copyPhone(
                                        context, phone),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 12),

                // ── بطاقة التوصيل ──
                _InfoCard(
                  title: 'معلومات التوصيل',
                  icon: Icons.location_on_rounded,
                  iconColor: Colors.orange,
                  children: [
                    if (address != null || (lat != null && lng != null))
                      _MapButton(
                        address: address,
                        lat: lat,
                        lng: lng,
                        merchantName: (storeName ?? merchantName).toString(),
                      ),
                    _InfoRow(
                      label: 'طريقة الدفع',
                      value: switch (paymentMethod) {
                        'cash' => '💵 كاش عند الاستلام',
                        'credit' || 'deferred' => '⏳ دفع آجل (على الحساب)',
                        'transfer' => '💳 تحويل بنكي',
                        _ => paymentMethod,
                      },
                    ),
                    _InfoRow(
                      label: 'إجمالي الطلب',
                      value: '${total.toStringAsFixed(0)} ر.ي',
                      valueStyle: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                      ),
                    ),
                    if (deliveryFee > 0)
                      _InfoRow(
                        label: 'أجرة التوصيل لك',
                        value: '${deliveryFee.toStringAsFixed(0)} ر.ي',
                        valueStyle: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: Colors.teal,
                        ),
                      ),
                  ],
                ),

                // ── ملاحظات ──
                if (notes != null && notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.amber
                          .withValues(alpha: context.isDark ? 0.14 : 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: Colors.amber.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.sticky_note_2_rounded,
                            color: Colors.amber, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('ملاحظات العميل',
                                  style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFD97706))),
                              const SizedBox(height: 4),
                              Text(notes,
                                  style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 13,
                                      color: context.isDark
                                          ? const Color(0xFFFFD54F)
                                          : const Color(0xFF92400E),
                                      height: 1.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),

                // ── قائمة الأصناف ──
                _InfoCard(
                  title: 'الأصناف المطلوبة',
                  icon: Icons.inventory_2_rounded,
                  iconColor: Colors.blue,
                  children: _loadingItems
                      ? [
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: CircularProgressIndicator(
                                  color: AppColors.primary, strokeWidth: 2),
                            ),
                          )
                        ]
                      : _itemsError != null
                          ? [
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Text(
                                      _itemsError!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                        color: context.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    TextButton.icon(
                                      onPressed: _loadItems,
                                      icon: const Icon(Icons.refresh_rounded,
                                          size: 16),
                                      label: const Text('إعادة المحاولة',
                                          style:
                                              TextStyle(fontFamily: 'Cairo')),
                                    ),
                                  ],
                                ),
                              )
                            ]
                          : _items.isEmpty
                              ? [
                                  const _InfoRow(
                                      label: 'الأصناف', value: 'لا توجد بيانات')
                                ]
                              : _items
                                  .map((item) => _ItemRow(item: item))
                                  .toList(),
                ),
              ],
            ),
          ),
          bottomNavigationBar: !canDriverAct
              ? null
              : SafeArea(
                  top: false,
                  maintainBottomViewPadding: true,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    decoration: BoxDecoration(
                      color: context.bgCard,
                      boxShadow: [
                        BoxShadow(
                          color: context.shadowColor,
                          blurRadius: 16,
                          offset: const Offset(0, -4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        if (!isConfirmed) ...[
                          OutlinedButton.icon(
                            onPressed: _isSubmittingAction
                                ? null
                                : () => _showReportIssueSheet(context, d),
                            icon: const Icon(Icons.report_problem_outlined,
                                size: 18),
                            label: const Text('إبلاغ',
                                style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.orange.shade700,
                              side: BorderSide(color: Colors.orange.shade400),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 15),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: SizedBox(
                            height: 54,
                            child: ElevatedButton.icon(
                              onPressed: _isSubmittingAction
                                  ? null
                                  : () async {
                                      setState(
                                          () => _isSubmittingAction = true);
                                      try {
                                        final success = await widget.onAction(
                                          widget.orderId,
                                          isConfirmed ? 'pick_up' : 'deliver',
                                          merchantName.toString(),
                                          skipConfirm: false,
                                        );
                                        if (success && context.mounted) {
                                          Navigator.pop(context);
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() =>
                                              _isSubmittingAction = false);
                                        }
                                      }
                                    },
                              icon: _isSubmittingAction
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white),
                                    )
                                  : Icon(
                                      isConfirmed
                                          ? Icons.inventory_rounded
                                          : Icons.check_circle_rounded,
                                      size: 20,
                                    ),
                              label: Text(
                                isConfirmed
                                    ? 'استلمت من المستودع 📦'
                                    : 'تم التسليم للعميل ✅',
                                style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isConfirmed
                                    ? Colors.blue
                                    : AppColors.primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16)),
                                elevation: 0,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _ActionChipBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionChipBtn({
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
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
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
// ويدجت شريط الحالة الدقيقة
// ══════════════════════════════════════════
class _StatusBanner extends StatelessWidget {
  final String status;
  const _StatusBanner({required this.status});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String text) = switch (status) {
      'confirmed' || 'preparing' => (
          Icons.inventory_2_rounded,
          Colors.blue,
          'الطلب جاهز في المستودع — بانتظار استلامك',
        ),
      'shipped' || 'on_the_way' => (
          Icons.local_shipping_rounded,
          AppColors.primary,
          'الطلب معك الآن — بانتظار التسليم للعميل',
        ),
      'delivered' => (
          Icons.verified_rounded,
          const Color(0xFF10B981),
          'تم تسليم هذا الطلب للعميل بنجاح',
        ),
      'returned' || 'return_requested' => (
          Icons.assignment_return_rounded,
          Colors.orange,
          'الطلب في حالة إرجاع / مراجعة مرتجع',
        ),
      'cancelled' || 'rejected' => (
          Icons.cancel_rounded,
          Colors.red,
          'هذا الطلب ملغي أو مرفوض',
        ),
      _ => (
          Icons.hourglass_top_rounded,
          Colors.amber,
          'الطلب قيد المراجعة',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════
// بطاقة معلومات
// ══════════════════════════════════════════
class _InfoCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color iconColor;
  final List<Widget> children;

  const _InfoCard({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, color: iconColor, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: context.textPrimary),
                ),
              ],
            ),
          ),
          Divider(
              height: 1, indent: 16, endIndent: 16, color: context.borderColor),
          ...children,
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════
// زر فتح الخريطة والملاحة السريعة للسائق
// ══════════════════════════════════════════
class _MapButton extends StatelessWidget {
  final String? address;
  final double? lat;
  final double? lng;
  final String merchantName;

  const _MapButton({
    this.address,
    this.lat,
    this.lng,
    required this.merchantName,
  });

  void _showUnifiedMap(BuildContext context) {
    final location = (lat != null && lng != null) ? LatLng(lat!, lng!) : null;
    final hasAnyTarget =
        location != null || (address != null && address!.trim().isNotEmpty);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        height: MediaQuery.of(context).size.height * 0.88,
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.location_on_rounded,
                      color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'موقع $merchantName',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: context.textPrimary),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AppMap(
                initialLocation: location,
                defaultCenter: location ?? const LatLng(15.3694, 44.1910),
                initialZoom: 16.5,
                title: 'موقع العميل',
                markerLabel: merchantName,
                allowPick: false,
                showSearch: false,
                showCurrentLocation: true,
              ),
            ),
            if (hasAnyTarget)
              Padding(
                padding: EdgeInsets.fromLTRB(
                    16, 10, 16, 16 + MediaQuery.of(context).padding.bottom),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () => DriverActionsHelper.launchGpsNavigation(
                      context,
                      lat: lat,
                      lng: lng,
                      address: address,
                    ),
                    icon: const Icon(Icons.navigation_rounded),
                    label: const Text(
                      'الملاحة عبر تطبيق الخرائط الخارجي (GPS)',
                      style: TextStyle(
                          fontFamily: 'Cairo', fontWeight: FontWeight.w700),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'العنوان',
            style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: context.textSecondary),
          ),
          const SizedBox(height: 4),
          if (address != null && address!.isNotEmpty)
            Text(
              address!,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                color: context.textPrimary,
                height: 1.6,
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showUnifiedMap(context),
                  icon: const Icon(Icons.map_rounded, size: 18),
                  label: const Text(
                    'عرض الخريطة',
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: BorderSide(
                        color: AppColors.primary.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => DriverActionsHelper.launchGpsNavigation(
                    context,
                    lat: lat,
                    lng: lng,
                    address: address,
                  ),
                  icon: const Icon(Icons.navigation_rounded, size: 18),
                  label: const Text(
                    'بدء GPS',
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════
// صف معلومة
// ══════════════════════════════════════════
class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle? valueStyle;

  const _InfoRow({
    required this.label,
    required this.value,
    this.valueStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              color: context.textSecondary,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              style: valueStyle ??
                  TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textPrimary,
                  ),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════
// صف الصنف
// ══════════════════════════════════════════
class _ItemRow extends StatelessWidget {
  final Map<String, dynamic> item;
  const _ItemRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final name = item['product_name'] ?? item['name'] ?? 'صنف';
    final qty = (item['quantity'] as num?)?.toInt() ?? 0;
    final price = (item['price'] as num?)?.toDouble() ?? 0.0;
    final total = qty * price;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.inventory_2_outlined,
                size: 16, color: AppColors.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.toString(),
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.textPrimary)),
                Builder(
                  builder: (_) {
                    final unit =
                        (item['unit_label'] ?? item['unit'])?.toString().trim();
                    final unitText =
                        unit != null && unit.isNotEmpty ? unit : 'كرتون';
                    return Text(
                        '$qty $unitText × ${price.toStringAsFixed(0)} ر.ي',
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            color: context.textSecondary));
                  },
                ),
              ],
            ),
          ),
          Text(
            '${total.toStringAsFixed(0)} ر.ي',
            style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.primary),
          ),
        ],
      ),
    );
  }
}
