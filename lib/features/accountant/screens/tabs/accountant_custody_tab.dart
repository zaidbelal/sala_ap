import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import 'package:wissal/features/admin/widgets/orders/order_widgets.dart';
import '../../services/accountant_service.dart';
import '../../widgets/accountant_shared_widgets.dart';

class AccountantCustodyTab extends ConsumerStatefulWidget {
  final AccountantDashboardData data;
  const AccountantCustodyTab({super.key, required this.data});

  @override
  ConsumerState<AccountantCustodyTab> createState() =>
      _AccountantCustodyTabState();
}

class _AccountantCustodyTabState extends ConsumerState<AccountantCustodyTab> {
  int _subTab = 0; // 0: عهد السائقين الحالية، 1: سجل سندات التصفية
  String _filter = 'all'; // all, pending, cleared, shortage
  String _query = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drivers = widget.data.driverAccounts.where((d) {
      if (_filter == 'pending' && !d.hasPendingCustody) return false;
      if (_filter == 'cleared' && d.hasPendingCustody) return false;
      if (_filter == 'shortage' && d.totalShortageHistorical <= 0) return false;
      if (_query.isNotEmpty) {
        final tokens = ArabicNormalizer.normalize(_query)
            .split(' ')
            .where((t) => t.isNotEmpty)
            .toList();
        if (!ArabicNormalizer.matches('${d.driverName} ${d.phone}', tokens)) {
          return false;
        }
      }
      return true;
    }).toList();

    final settlements = widget.data.settlements.where((s) {
      if (_query.isEmpty) return true;
      final tokens = ArabicNormalizer.normalize(_query)
          .split(' ')
          .where((t) => t.isNotEmpty)
          .toList();
      return ArabicNormalizer.matches(
          '${s.driverName} ${s.voucherNumber} ${s.notes}', tokens);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: context.bgCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                _SubTabBtn(
                  label: 'عُهد السائقين (${widget.data.driverAccounts.length})',
                  selected: _subTab == 0,
                  onTap: () => setState(() => _subTab = 0),
                ),
                _SubTabBtn(
                  label: 'سندات التصفية (${widget.data.settlements.length})',
                  selected: _subTab == 1,
                  onTap: () => setState(() => _subTab = 1),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _query = v.trim()),
            style: TextStyle(
                fontFamily: 'Cairo', fontSize: 13, color: context.textPrimary),
            decoration: InputDecoration(
              hintText: _subTab == 0
                  ? 'ابحث باسم السائق أو رقمه...'
                  : 'ابحث برقم السند STL أو اسم السائق...',
              hintStyle: TextStyle(
                  fontFamily: 'Cairo', fontSize: 12, color: context.textHint),
              prefixIcon: Icon(Icons.search_rounded,
                  size: 20, color: context.textHint),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: context.bgCard,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: context.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: context.borderColor),
              ),
            ),
          ),
        ),
        if (_subTab == 0)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                for (final f in const [
                  ('all', 'الكل', AppColors.primary),
                  ('pending', 'عليه عهدة ⏳', Colors.orange),
                  ('cleared', 'مصفّى ✓', Colors.green),
                  ('shortage', 'عجز سابق ⚠️', Colors.red),
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text(
                        f.$2,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _filter == f.$1 ? Colors.white : f.$3,
                        ),
                      ),
                      selected: _filter == f.$1,
                      selectedColor: f.$3,
                      backgroundColor: f.$3.withValues(alpha: 0.1),
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _filter = f.$1),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async => ref.invalidate(accountantDashboardProvider),
            child: _subTab == 0
                ? (drivers.isEmpty
                    ? const AccountantEmptyState(
                        icon: Icons.delivery_dining_rounded,
                        title: 'لا توجد حسابات مطابقة',
                        subtitle:
                            'ستظهر هنا عهد السائقين النقدية فور تسليمهم الطلبات',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                        itemCount: drivers.length,
                        itemBuilder: (_, i) => _DriverCustodyCard(
                          account: drivers[i],
                          onSettle: () => _openSettlementSheet(drivers[i]),
                        ),
                      ))
                : (settlements.isEmpty
                    ? const AccountantEmptyState(
                        icon: Icons.receipt_long_rounded,
                        title: 'لا توجد سندات تصفية مسجلة',
                        subtitle:
                            'كل عملية توريد عهدة سائق تصدر سنداً موثقاً يظهر هنا',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                        itemCount: settlements.length,
                        itemBuilder: (_, i) =>
                            _SettlementVoucherCard(voucher: settlements[i]),
                      )),
          ),
        ),
      ],
    );
  }

  Future<void> _openSettlementSheet(DriverCustodyAccount account) async {
    final settled = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DriverSettlementSheet(account: account),
    );
    if (settled == true && mounted) {
      ref.invalidate(accountantDashboardProvider);
    }
  }
}

class _SubTabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SubTabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primary.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? AppColors.primary : context.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _DriverCustodyCard extends StatelessWidget {
  final DriverCustodyAccount account;
  final VoidCallback onSettle;
  const _DriverCustodyCard({required this.account, required this.onSettle});

  @override
  Widget build(BuildContext context) {
    final hasCustody = account.hasPendingCustody;
    final badgeColor = hasCustody ? Colors.orange[800]! : AppColors.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: hasCustody
              ? Colors.orange.withValues(alpha: 0.4)
              : context.borderColor,
          width: hasCustody ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: badgeColor.withValues(alpha: 0.12),
                child: Icon(Icons.delivery_dining_rounded, color: badgeColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.driverName,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                    if (account.phone.isNotEmpty)
                      Text(
                        account.phone,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          color: context.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (account.phone.isNotEmpty) ...[
                IconButton(
                  tooltip: 'اتصال',
                  icon: const Icon(Icons.call_rounded,
                      color: AppColors.primary, size: 19),
                  onPressed: () =>
                      AdminContactActions.call(context, account.phone),
                ),
                IconButton(
                  tooltip: 'واتساب',
                  icon: const Icon(Icons.chat_rounded,
                      color: Color(0xFF16A34A), size: 19),
                  onPressed: () => AdminContactActions.whatsApp(
                    context,
                    account.phone,
                    message:
                        'السلام عليكم ${account.driverName}، قسم المحاسبة في تطبيق وصًال بخصوص توريد العهدة المالية',
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: context.borderColor),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'العهدة الحالية بيد السائق',
                  value: AccountantFormatters.money(account.grossCodAmount),
                  color: hasCustody ? Colors.orange[800]! : AppColors.primary,
                ),
              ),
              Expanded(
                child: _MiniMetric(
                  label: 'طلبات غير مصفاة',
                  value: '${account.unsettledOrders.length} طلب',
                  color: context.textPrimary,
                ),
              ),
              Expanded(
                child: _MiniMetric(
                  label: 'إجمالي ما تم توريده',
                  value: AccountantFormatters.money(
                      account.totalSettledHistorical),
                  color: const Color(0xFF0284C7),
                ),
              ),
            ],
          ),
          if (account.totalShortageHistorical > 0 ||
              account.lastSettlementAt != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (account.lastSettlementAt != null)
                  AccountantVoucherBadge(
                    voucherNumber:
                        'آخر تصفية: ${AccountantFormatters.date(account.lastSettlementAt!)}',
                    color: const Color(0xFF0284C7),
                  ),
                if (account.totalShortageHistorical > 0)
                  AccountantVoucherBadge(
                    voucherNumber:
                        'فروقات عجز سابقة: ${AccountantFormatters.money(account.totalShortageHistorical)}',
                    color: Colors.red,
                  ),
              ],
            ),
          ],
          if (hasCustody) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: onSettle,
                icon: const Icon(Icons.fact_check_rounded, size: 18),
                label: Text(
                  'مراجعة واستلام العهدة (${account.unsettledOrders.length} طلبات)',
                  style: const TextStyle(
                      fontFamily: 'Cairo', fontWeight: FontWeight.w800),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 10,
            color: context.textSecondary,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _DriverSettlementSheet extends ConsumerStatefulWidget {
  final DriverCustodyAccount account;
  const _DriverSettlementSheet({required this.account});

  @override
  ConsumerState<_DriverSettlementSheet> createState() =>
      _DriverSettlementSheetState();
}

class _DriverSettlementSheetState
    extends ConsumerState<_DriverSettlementSheet> {
  late Set<String> _selectedIds;
  bool _deductFees = true;
  String _depositTarget = 'cash_vault';
  late TextEditingController _receivedCtrl;
  final _notesCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedIds =
        widget.account.unsettledOrders.map((o) => o.orderId).toSet();
    _receivedCtrl = TextEditingController(
      text: _expectedNet.toStringAsFixed(0),
    );
  }

  @override
  void dispose() {
    _receivedCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double get _selectedGross => widget.account.unsettledOrders
      .where((o) => _selectedIds.contains(o.orderId))
      .fold(0.0, (s, o) => s + o.amount);

  double get _selectedFees => widget.account.unsettledOrders
      .where((o) => _selectedIds.contains(o.orderId))
      .fold(0.0, (s, o) => s + o.deliveryFee);

  double get _expectedNet => (_deductFees
          ? (_selectedGross - _selectedFees)
          : _selectedGross)
      .clamp(0.0, double.infinity);

  double get _receivedAmt =>
      double.tryParse(
          ArabicNormalizer.normalizeDigits(_receivedCtrl.text).trim()) ??
      0.0;

  double get _variance => _receivedAmt - _expectedNet;

  void _syncExpectedField() {
    _receivedCtrl.text = _expectedNet.toStringAsFixed(0);
    setState(() {});
  }

  Future<void> _submit() async {
    if (_selectedIds.isEmpty) {
      setState(() => _error = 'اختر طلباً واحداً على الأقل للتصفية');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final res = await ref.read(accountantServiceProvider).settleDriverCustody(
            driverId: widget.account.driverId,
            orderIds: _selectedIds.toList(),
            receivedAmount: _receivedAmt,
            deductDriverFees: _deductFees,
            depositTarget: _depositTarget,
            notes: _notesCtrl.text,
          );
      if (!mounted) return;
      final voucher = res['voucherNumber']?.toString() ?? '';
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ تم اعتماد سند التصفية $voucher بمبلغ ${AccountantFormatters.money(_receivedAmt)}',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final orders = widget.account.unsettledOrders;
    final variance = _variance;
    final isMatch = variance.abs() < 0.5;
    final isShort = variance < -0.5;

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
        decoration: BoxDecoration(
          color: context.bgPage,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: context.borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(
                children: [
                  const Icon(Icons.fact_check_rounded, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تصفية عهدة: ${widget.account.driverName}',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: context.textPrimary,
                          ),
                        ),
                        Text(
                          'حدد الطلبات الموردة وأدخل المبلغ المستلم الفعلي',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            color: context.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (_selectedIds.length == orders.length) {
                          _selectedIds.clear();
                        } else {
                          _selectedIds =
                              orders.map((o) => o.orderId).toSet();
                        }
                      });
                      _syncExpectedField();
                    },
                    child: Text(
                      _selectedIds.length == orders.length
                          ? 'إلغاء الكل'
                          : 'تحديد الكل',
                      style: const TextStyle(
                          fontFamily: 'Cairo', fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: context.borderColor),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // قائمة الطلبات في عهدة السائق
                  ...orders.map((o) {
                    final checked = _selectedIds.contains(o.orderId);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: context.bgCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: checked ? AppColors.primary : context.borderColor,
                        ),
                      ),
                      child: CheckboxListTile(
                        value: checked,
                        activeColor: AppColors.primary,
                        onChanged: (v) {
                          setState(() {
                            if (v == true) {
                              _selectedIds.add(o.orderId);
                            } else {
                              _selectedIds.remove(o.orderId);
                            }
                          });
                          _syncExpectedField();
                        },
                        title: Row(
                          children: [
                            Text(
                              '#${o.orderNumber} • ${o.storeName}',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: context.textPrimary,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              AccountantFormatters.money(o.amount),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        subtitle: Row(
                          children: [
                            Text(
                              AccountantFormatters.dateTime(o.deliveredAt),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10.5,
                                color: context.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              o.hasSignature ? 'موقّع ✓' : 'بدون توقيع ⚠️',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: o.hasSignature
                                    ? AppColors.primary
                                    : Colors.orange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.bgCard,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'خصم أجور التوصيل المستحقة للسائق',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: context.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            '${_selectedIds.length} طلبات × 500 ر.ي = ${AccountantFormatters.money(_selectedFees)}',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: context.textSecondary,
                            ),
                          ),
                          value: _deductFees,
                          activeThumbColor: AppColors.primary,
                          onChanged: (v) {
                            setState(() => _deductFees = v);
                            _syncExpectedField();
                          },
                        ),
                        Divider(height: 16, color: context.borderColor),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'إجمالي الكاش المحصّل:',
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: context.textSecondary),
                            ),
                            Text(
                              AccountantFormatters.money(_selectedGross),
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: context.textPrimary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'الصافي المطلوب توريده للخزينة:',
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: context.textPrimary),
                            ),
                            Text(
                              AccountantFormatters.money(_expectedNet),
                              style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.primary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'جهة الإيداع:',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: context.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        DepositTargetToggle(
                          value: _depositTarget,
                          onChanged: (v) => setState(() => _depositTarget = v),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _receivedCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: context.textPrimary,
                          ),
                          decoration: InputDecoration(
                            labelText: 'المبلغ الفعلي المستلم من السائق (ر.ي)',
                            labelStyle: TextStyle(
                                fontFamily: 'Cairo',
                                color: context.textSecondary),
                            suffixIcon: TextButton(
                              onPressed: _syncExpectedField,
                              child: const Text('تطابق تام',
                                  style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.w700)),
                            ),
                            filled: true,
                            fillColor: context.bgInput,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  BorderSide(color: context.borderColor),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: (isMatch
                                    ? Colors.green
                                    : isShort
                                        ? Colors.red
                                        : Colors.blue)
                                .withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            isMatch
                                ? '✅ مطابقة تامة (لا يوجد عجز أو زيادة)'
                                : isShort
                                    ? '⚠️ عجز في العهدة بمقدار: ${AccountantFormatters.money(variance.abs())} — سيُقيد كفرق عهدة'
                                    : '➕ فائض إضافي بمقدار: ${AccountantFormatters.money(variance)}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: isMatch
                                  ? Colors.green[700]
                                  : isShort
                                      ? Colors.red
                                      : Colors.blue[700],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _notesCtrl,
                          maxLines: 2,
                          style: TextStyle(
                              fontFamily: 'Cairo', color: context.textPrimary),
                          decoration: InputDecoration(
                            hintText: 'ملاحظات السند أو سبب الفرق (اختياري)...',
                            hintStyle: TextStyle(
                                fontFamily: 'Cairo', color: context.textHint),
                            filled: true,
                            fillColor: context.bgInput,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  BorderSide(color: context.borderColor),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: Colors.red),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _submitting ? null : _submit,
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.verified_rounded),
                      label: Text(
                        _submitting
                            ? 'جاري قيد السند...'
                            : 'اعتماد السند وتوريد ${AccountantFormatters.money(_receivedAmt)}',
                        style: const TextStyle(
                            fontFamily: 'Cairo', fontWeight: FontWeight.w800),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettlementVoucherCard extends StatelessWidget {
  final DriverSettlementVoucher voucher;
  const _SettlementVoucherCard({required this.voucher});

  @override
  Widget build(BuildContext context) {
    final hasShortage = voucher.varianceAmount < -0.5;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasShortage
              ? Colors.red.withValues(alpha: 0.35)
              : context.borderColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AccountantVoucherBadge(
                voucherNumber: voucher.voucherNumber,
                color: hasShortage ? Colors.red : AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  voucher.driverName,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
              ),
              Text(
                AccountantFormatters.money(voucher.receivedAmount),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '${voucher.ordersCount} طلبات • المطلوب: ${AccountantFormatters.money(voucher.expectedNetAmount)}',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.5,
                  color: context.textSecondary,
                ),
              ),
              Text(
                voucher.depositTarget == 'bank'
                    ? '🏦 إيداع بنكي'
                    : '💵 صندوق الخزينة',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.5,
                  color: context.textSecondary,
                ),
              ),
              if (hasShortage)
                Text(
                  '⚠️ عجز: ${AccountantFormatters.money(voucher.varianceAmount.abs())}',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.red,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'اعتماد: ${voucher.settledByName}',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10.5,
                  color: context.textHint,
                ),
              ),
              const Spacer(),
              Text(
                AccountantFormatters.dateTime(voucher.createdAt),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10.5,
                  color: context.textHint,
                ),
              ),
            ],
          ),
          if (voucher.notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'ملاحظة: ${voucher.notes}',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: context.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
