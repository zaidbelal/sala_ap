import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import 'package:wissal/features/admin/widgets/orders/order_widgets.dart';
import '../../services/accountant_service.dart';
import '../../widgets/accountant_shared_widgets.dart';

class AccountantReceivablesTab extends ConsumerStatefulWidget {
  final AccountantDashboardData data;
  const AccountantReceivablesTab({super.key, required this.data});

  @override
  ConsumerState<AccountantReceivablesTab> createState() =>
      _AccountantReceivablesTabState();
}

class _AccountantReceivablesTabState
    extends ConsumerState<AccountantReceivablesTab> {
  int _subTab = 0; // 0: أرصدة التجار، 1: سندات التحصيل السابقة
  String _filter = 'all'; // all, due, over_limit
  String _query = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.data.merchantReceivables.where((m) {
      if (_filter == 'due' && m.outstandingBalance <= 0) return false;
      if (_filter == 'over_limit' && !m.isOverLimit) return false;
      if (_query.isNotEmpty) {
        final tokens = ArabicNormalizer.normalize(_query)
            .split(' ')
            .where((t) => t.isNotEmpty)
            .toList();
        if (!ArabicNormalizer.matches(
            '${m.storeName} ${m.merchantName} ${m.phone}', tokens)) {
          return false;
        }
      }
      return true;
    }).toList();

    final payments = widget.data.creditPayments.where((p) {
      if (_query.isEmpty) return true;
      final tokens = ArabicNormalizer.normalize(_query)
          .split(' ')
          .where((t) => t.isNotEmpty)
          .toList();
      return ArabicNormalizer.matches(
          '${p.storeName} ${p.voucherNumber} ${p.referenceNo ?? ''}', tokens);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: AccountantKpiTile(
                  title: 'إجمالي الذمم المستحقة',
                  value: AccountantFormatters.money(
                      widget.data.summary.pendingReceivables),
                  icon: Icons.credit_score_rounded,
                  color: const Color(0xFF7C3AED),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AccountantKpiTile(
                  title: 'إجمالي ما تم تحصيله',
                  value: AccountantFormatters.money(
                      widget.data.summary.totalReceivablesCollected),
                  icon: Icons.check_circle_rounded,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: context.bgCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                _SegBtn(
                  label:
                      'حسابات الآجل (${widget.data.merchantReceivables.length})',
                  selected: _subTab == 0,
                  onTap: () => setState(() => _subTab = 0),
                ),
                _SegBtn(
                  label: 'سندات السداد (${widget.data.creditPayments.length})',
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
                  ? 'ابحث باسم المتجر أو التاجر أو الهاتف...'
                  : 'ابحث برقم السند RCP أو اسم المتجر...',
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
                  ('due', 'عليه رصيد', Color(0xFF7C3AED)),
                  ('over_limit', 'متجاوز السقف ⚠️', Colors.red),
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
                ? (accounts.isEmpty
                    ? const AccountantEmptyState(
                        icon: Icons.credit_score_rounded,
                        title: 'لا توجد حسابات آجل مطابقة',
                        subtitle:
                            'عند تفعيل الدفع الآجل أو وجود فواتير آجلة للتجار ستظهر هنا',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                        itemCount: accounts.length,
                        itemBuilder: (_, i) => _ReceivableCard(
                          account: accounts[i],
                          onRecordPayment: () =>
                              _openRecordPayment(accounts[i]),
                        ),
                      ))
                : (payments.isEmpty
                    ? const AccountantEmptyState(
                        icon: Icons.receipt_rounded,
                        title: 'لا توجد سندات سداد مسجلة',
                        subtitle: 'ستظهر هنا كل سندات القبض المحصلة من التجار',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                        itemCount: payments.length,
                        itemBuilder: (_, i) => _CreditVoucherCard(v: payments[i]),
                      )),
          ),
        ),
      ],
    );
  }

  Future<void> _openRecordPayment(MerchantReceivableAccount acc) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RecordCreditPaymentSheet(account: acc),
    );
    if (ok == true && mounted) {
      ref.invalidate(accountantDashboardProvider);
    }
  }
}

class _SegBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SegBtn({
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
                ? const Color(0xFF7C3AED).withValues(alpha: 0.14)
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
              color:
                  selected ? const Color(0xFF7C3AED) : context.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReceivableCard extends StatelessWidget {
  final MerchantReceivableAccount account;
  final VoidCallback onRecordPayment;
  const _ReceivableCard({
    required this.account,
    required this.onRecordPayment,
  });

  @override
  Widget build(BuildContext context) {
    final hasDue = account.outstandingBalance > 0;
    final accent = account.isOverLimit
        ? Colors.red
        : hasDue
            ? const Color(0xFF7C3AED)
            : AppColors.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: account.isOverLimit
              ? Colors.red.withValues(alpha: 0.45)
              : context.borderColor,
          width: account.isOverLimit ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: accent.withValues(alpha: 0.12),
                child: Icon(Icons.store_rounded, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.storeName,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                    Text(
                      '${account.merchantName}${account.phone.isNotEmpty ? ' • ${account.phone}' : ''}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (account.phone.isNotEmpty)
                IconButton(
                  tooltip: 'تواصل واتساب',
                  icon: const Icon(Icons.chat_rounded,
                      color: Color(0xFF16A34A), size: 20),
                  onPressed: () => AdminContactActions.whatsApp(
                    context,
                    account.phone,
                    message:
                        'السلام عليكم ${account.storeName}، قسم المحاسبة في وصًال: رصيدكم المستحق ${AccountantFormatters.money(account.outstandingBalance)}',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _ColMetric(
                  label: 'الرصيد المتبقي',
                  value: AccountantFormatters.money(account.outstandingBalance),
                  color: accent,
                ),
              ),
              Expanded(
                child: _ColMetric(
                  label: 'مسحوبات الآجل',
                  value:
                      AccountantFormatters.money(account.totalDeferredPurchases),
                  color: context.textPrimary,
                ),
              ),
              Expanded(
                child: _ColMetric(
                  label: 'تم سداده',
                  value: AccountantFormatters.money(account.totalPaid),
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          if (account.creditLimit > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: account.utilization.clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: context.bgInput,
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'سقف الائتمان: ${AccountantFormatters.money(account.creditLimit)}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10.5,
                    color: context.textSecondary,
                  ),
                ),
                if (account.isOverLimit)
                  const Text(
                    '⚠️ متجاوز السقف',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.red,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onRecordPayment,
              icon: const Icon(Icons.payments_rounded, size: 17),
              label: const Text(
                'إصدار سند قبض سداد دين',
                style:
                    TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                side: BorderSide(color: accent),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ColMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _ColMetric({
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
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _RecordCreditPaymentSheet extends ConsumerStatefulWidget {
  final MerchantReceivableAccount account;
  const _RecordCreditPaymentSheet({required this.account});

  @override
  ConsumerState<_RecordCreditPaymentSheet> createState() =>
      _RecordCreditPaymentSheetState();
}

class _RecordCreditPaymentSheetState
    extends ConsumerState<_RecordCreditPaymentSheet> {
  late final TextEditingController _amountCtrl;
  final _refCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _depositTarget = 'cash_vault';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.account.outstandingBalance > 0
          ? widget.account.outstandingBalance.toStringAsFixed(0)
          : '',
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amt = double.tryParse(
            ArabicNormalizer.normalizeDigits(_amountCtrl.text).trim()) ??
        0;
    if (amt <= 0) {
      setState(() => _error = 'أدخل مبلغ سداد أكبر من صفر');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res =
          await ref.read(accountantServiceProvider).recordCreditPayment(
                merchantId: widget.account.merchantId,
                amount: amt,
                depositTarget: _depositTarget,
                referenceNo: _refCtrl.text,
                notes: _notesCtrl.text,
              );
      if (!mounted) return;
      final voucher = res['voucherNumber']?.toString() ?? '';
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ تم قيد سند القبض $voucher بمبلغ ${AccountantFormatters.money(amt)}',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        decoration: BoxDecoration(
          color: context.bgPage,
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
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: context.borderColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                'سند قبض سداد دين: ${widget.account.storeName}',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: context.textPrimary,
                ),
              ),
              Text(
                'الرصيد المستحق حالياً: ${AccountantFormatters.money(widget.account.outstandingBalance)}',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF7C3AED),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary),
                decoration: InputDecoration(
                  labelText: 'المبلغ المدفوع (ر.ي)',
                  labelStyle: TextStyle(
                      fontFamily: 'Cairo', color: context.textSecondary),
                  filled: true,
                  fillColor: context.bgCard,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              DepositTargetToggle(
                value: _depositTarget,
                onChanged: (v) => setState(() => _depositTarget = v),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _refCtrl,
                style:
                    TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
                decoration: InputDecoration(
                  labelText: 'رقم الحوالة / المرجع البنكي (اختياري)',
                  labelStyle: TextStyle(
                      fontFamily: 'Cairo', color: context.textSecondary),
                  filled: true,
                  fillColor: context.bgCard,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                style:
                    TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
                decoration: InputDecoration(
                  labelText: 'ملاحظات السند (اختياري)',
                  labelStyle: TextStyle(
                      fontFamily: 'Cairo', color: context.textSecondary),
                  filled: true,
                  fillColor: context.bgCard,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style: const TextStyle(
                        fontFamily: 'Cairo', color: Colors.red, fontSize: 12)),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _submit,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.verified_rounded),
                  label: Text(
                    _saving ? 'جاري التقييد...' : 'حفظ وإصدار سند القبض',
                    style: const TextStyle(
                        fontFamily: 'Cairo', fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreditVoucherCard extends StatelessWidget {
  final CreditPaymentVoucher v;
  const _CreditVoucherCard({required this.v});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AccountantVoucherBadge(
                voucherNumber: v.voucherNumber,
                color: const Color(0xFF7C3AED),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  v.storeName,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
              ),
              Text(
                AccountantFormatters.money(v.amount),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                v.depositTarget == 'bank' ? '🏦 للبنك' : '💵 للصندوق',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  color: context.textSecondary,
                ),
              ),
              if (v.referenceNo != null && v.referenceNo!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  'مرجع: ${v.referenceNo}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    color: context.textSecondary,
                  ),
                ),
              ],
              const Spacer(),
              Text(
                AccountantFormatters.dateTime(v.createdAt),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10.5,
                  color: context.textHint,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
