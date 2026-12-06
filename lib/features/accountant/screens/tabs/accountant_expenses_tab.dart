import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import '../../services/accountant_service.dart';
import '../../widgets/accountant_shared_widgets.dart';

Future<bool?> showTreasuryMovementSheet(
  BuildContext context, {
  String initialType = 'expense',
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _TreasuryMovementSheet(initialType: initialType),
  );
}

class AccountantExpensesTab extends ConsumerStatefulWidget {
  final AccountantDashboardData data;
  const AccountantExpensesTab({super.key, required this.data});

  @override
  ConsumerState<AccountantExpensesTab> createState() =>
      _AccountantExpensesTabState();
}

class _AccountantExpensesTabState extends ConsumerState<AccountantExpensesTab> {
  String _filter = 'all'; // all, expense, transfers, capital

  @override
  Widget build(BuildContext context) {
    final items = widget.data.movements.where((m) {
      if (_filter == 'expense') return m.entryType == 'expense';
      if (_filter == 'transfers') {
        return m.entryType == 'vault_to_bank' || m.entryType == 'bank_to_vault';
      }
      if (_filter == 'capital') return m.entryType == 'capital_injection';
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final ok = await showTreasuryMovementSheet(context,
                        initialType: 'expense');
                    if (ok == true && mounted) {
                      ref.invalidate(accountantDashboardProvider);
                    }
                  },
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: const Text('صرف مصروف',
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final ok = await showTreasuryMovementSheet(context,
                        initialType: 'vault_to_bank');
                    if (ok == true && mounted) {
                      ref.invalidate(accountantDashboardProvider);
                    }
                  },
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text('ترحيل / رأس مال',
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              for (final f in const [
                ('all', 'الكل', AppColors.primary),
                ('expense', 'مصروفات تشغيلية', Colors.redAccent),
                ('transfers', 'ترحيل بنكي', Colors.indigo),
                ('capital', 'رأس مال وافتتاحي', Color(0xFF0284C7)),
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
            child: items.isEmpty
                ? const AccountantEmptyState(
                    icon: Icons.receipt_long_rounded,
                    title: 'لا توجد سندات صرف أو تحويلات',
                    subtitle:
                        'يمكنك تسجيل المصروفات التشغيلية أو ترحيل النقدية بين الصندوق والبنك من الأعلى',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _MovementCard(v: items[i]),
                  ),
          ),
        ),
      ],
    );
  }
}

class _MovementCard extends StatelessWidget {
  final TreasuryMovementVoucher v;
  const _MovementCard({required this.v});

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (v.entryType) {
      'vault_to_bank' => (
          'إيداع من الصندوق للبنك',
          Colors.indigo,
          Icons.account_balance_rounded
        ),
      'bank_to_vault' => (
          'سحب من البنك للصندوق',
          const Color(0xFF0284C7),
          Icons.point_of_sale_rounded
        ),
      'capital_injection' => (
          'تغذية رأس المال / رصيد افتتاحي',
          AppColors.primary,
          Icons.add_card_rounded
        ),
      _ => (
          AccountantFormatters.expenseCategoryLabel(v.category),
          Colors.redAccent,
          AccountantFormatters.expenseCategoryIcon(v.category)
        ),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AccountantVoucherBadge(
                        voucherNumber: v.voucherNumber, color: color),
                    const Spacer(),
                    Text(
                      '${v.entryType == 'expense' ? '- ' : ''}${AccountantFormatters.money(v.amount)}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: color,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
                if (v.beneficiary != null && v.beneficiary!.isNotEmpty)
                  Text(
                    'المستفيد: ${v.beneficiary}',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      color: context.textSecondary,
                    ),
                  ),
                if (v.notes.isNotEmpty)
                  Text(
                    v.notes,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      color: context.textSecondary,
                    ),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      v.sourceAccount == 'bank' ? '🏦 البنك' : '💵 الصندوق',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10.5,
                        color: context.textHint,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'بواسطة: ${v.recordedByName}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10.5,
                        color: context.textHint,
                      ),
                    ),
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
          ),
        ],
      ),
    );
  }
}

class _TreasuryMovementSheet extends ConsumerStatefulWidget {
  final String initialType;
  const _TreasuryMovementSheet({required this.initialType});

  @override
  ConsumerState<_TreasuryMovementSheet> createState() =>
      _TreasuryMovementSheetState();
}

class _TreasuryMovementSheetState
    extends ConsumerState<_TreasuryMovementSheet> {
  late String _entryType;
  String _category = 'fuel';
  String _sourceAccount = 'cash_vault';
  final _amountCtrl = TextEditingController();
  final _beneficiaryCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _entryType = widget.initialType;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _beneficiaryCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amt = double.tryParse(
            ArabicNormalizer.normalizeDigits(_amountCtrl.text).trim()) ??
        0;
    if (amt <= 0) {
      setState(() => _error = 'أدخل مبلغاً أكبر من صفر');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(accountantServiceProvider)
          .recordTreasuryMovement(
            entryType: _entryType,
            amount: amt,
            sourceAccount: _sourceAccount,
            category: _entryType == 'expense'
                ? _category
                : (_entryType == 'capital_injection' ? 'capital' : 'transfer'),
            beneficiary: _beneficiaryCtrl.text,
            notes: _notesCtrl.text,
          );
      if (!mounted) return;
      final voucher = res['voucherNumber']?.toString() ?? '';
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ تم اعتماد السند $voucher بمبلغ ${AccountantFormatters.money(amt)}',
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
                'قيد حركة خزينة أو مصروف تشغيلي',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: context.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final t in const [
                    ('expense', 'صرف مصروف'),
                    ('vault_to_bank', 'ترحيل للبنك'),
                    ('bank_to_vault', 'سحب للصندوق'),
                    ('capital_injection', 'تغذية رأس مال'),
                  ])
                    ChoiceChip(
                      label: Text(
                        t.$2,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _entryType == t.$1
                              ? Colors.white
                              : context.textSecondary,
                        ),
                      ),
                      selected: _entryType == t.$1,
                      selectedColor: AppColors.primary,
                      backgroundColor: context.bgCard,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _entryType = t.$1),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_entryType == 'expense') ...[
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  dropdownColor: context.bgCard,
                  decoration: InputDecoration(
                    labelText: 'بند المصروف',
                    labelStyle: TextStyle(
                        fontFamily: 'Cairo', color: context.textSecondary),
                    filled: true,
                    fillColor: context.bgCard,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: context.borderColor),
                    ),
                  ),
                  items: const [
                    ('fuel', 'وقود ومواصلات'),
                    ('maintenance', 'صيانة سيارات ومعدات'),
                    ('salaries', 'رواتب وأجور'),
                    ('packaging', 'تغليف وتجهيز'),
                    ('rent', 'إيجار وفواتير'),
                    ('other', 'مصروفات تشغيلية أخرى'),
                  ]
                      .map((c) => DropdownMenuItem(
                            value: c.$1,
                            child: Text(c.$2,
                                style: const TextStyle(fontFamily: 'Cairo')),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _category = v);
                  },
                ),
                const SizedBox(height: 10),
              ],
              if (_entryType == 'expense' ||
                  _entryType == 'capital_injection') ...[
                Text(
                  _entryType == 'expense' ? 'الصرف من:' : 'الإيداع في:',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                DepositTargetToggle(
                  value: _sourceAccount,
                  onChanged: (v) => setState(() => _sourceAccount = v),
                ),
                const SizedBox(height: 10),
              ],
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
                  labelText: 'المبلغ (ر.ي)',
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
              if (_entryType == 'expense') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _beneficiaryCtrl,
                  style:
                      TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'الجهة المستفيدة / اسم المستلم (اختياري)',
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
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                style:
                    TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
                decoration: InputDecoration(
                  labelText: 'البيان / الملاحظات (اختياري)',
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
                    _saving ? 'جاري التنفيذ...' : 'اعتماد وترحيل القيد',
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
      ),
    );
  }
}
