import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import '../../services/accountant_service.dart';
import '../../widgets/accountant_shared_widgets.dart';

class AccountantTreasuryTab extends ConsumerWidget {
  final AccountantDashboardData data;
  final VoidCallback onGoToCustody;
  final VoidCallback onGoToReceivables;
  final VoidCallback onGoToExpenses;
  final VoidCallback onOpenExpenseModal;
  final VoidCallback onOpenTransferModal;

  const AccountantTreasuryTab({
    super.key,
    required this.data,
    required this.onGoToCustody,
    required this.onGoToReceivables,
    required this.onGoToExpenses,
    required this.onOpenExpenseModal,
    required this.onOpenTransferModal,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = data.summary;
    final unsettledDrivers =
        data.driverAccounts.where((d) => d.hasPendingCustody).length;
    final debtorsCount =
        data.merchantReceivables.where((m) => m.outstandingBalance > 0).length;
    final overLimitCount =
        data.merchantReceivables.where((m) => m.isOverLimit).length;
    final totalDeliveredSales = s.deliveredCashTotal + s.deliveredDeferredTotal;
    final cashRatio = totalDeliveredSales > 0
        ? (s.deliveredCashTotal / totalDeliveredSales).clamp(0.0, 1.0)
        : 0.0;

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () async => ref.invalidate(accountantDashboardProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
        children: [
          // ── البطاقة البنكية الرئيسية للخزينة والسيولة ──
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF134E4A), Color(0xFF065F46)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.25),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.account_balance_rounded,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'المركز المالي للخزينة والسيولة',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: const Color(0xFF34D399)
                                .withValues(alpha: 0.5)),
                      ),
                      child: const Text(
                        'مدقق ذرياً 🔒',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF6EE7B7),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'إجمالي السيولة الفعلية المتاحة',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: Colors.white60,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  AccountantFormatters.money(s.totalLiquidity),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _VaultSplitCol(
                          label: 'الصندوق النقدي',
                          value: AccountantFormatters.money(s.cashVaultBalance),
                          icon: Icons.point_of_sale_rounded,
                          color: const Color(0xFF34D399),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 36,
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: _VaultSplitCol(
                            label: 'الحساب البنكي',
                            value: AccountantFormatters.money(s.bankBalance),
                            icon: Icons.account_balance_wallet_rounded,
                            color: const Color(0xFF38BDF8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // ── إجراءات مالية سريعة بنكية ──
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.bgCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'عمليات الخزينة السريعة',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _QuickBankBtn(
                      label: 'استلام عهدة',
                      icon: Icons.delivery_dining_rounded,
                      color: Colors.amber[800]!,
                      onTap: onGoToCustody,
                    ),
                    const SizedBox(width: 8),
                    _QuickBankBtn(
                      label: 'سند قبض آجل',
                      icon: Icons.payments_rounded,
                      color: const Color(0xFF0284C7),
                      onTap: onGoToReceivables,
                    ),
                    const SizedBox(width: 8),
                    _QuickBankBtn(
                      label: 'صرف مصروف',
                      icon: Icons.receipt_long_rounded,
                      color: Colors.redAccent,
                      onTap: onOpenExpenseModal,
                    ),
                    const SizedBox(width: 8),
                    _QuickBankBtn(
                      label: 'ترحيل بنكي',
                      icon: Icons.swap_horiz_rounded,
                      color: Colors.indigo,
                      onTap: onOpenTransferModal,
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // ── شبكة مؤشرات الرقابة (العهد والذمم) ──
          Row(
            children: [
              Expanded(
                child: AccountantKpiTile(
                  title: 'عُهد بيد السائقين',
                  value: AccountantFormatters.money(s.pendingDriverCustody),
                  subtitle: '$unsettledDrivers سائق لم يصفِّ بعد',
                  icon: Icons.local_shipping_rounded,
                  color: s.pendingDriverCustody > 0
                      ? Colors.orange[800]!
                      : AppColors.primary,
                  onTap: onGoToCustody,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AccountantKpiTile(
                  title: 'ذمم مدينة (آجل)',
                  value: AccountantFormatters.money(s.pendingReceivables),
                  subtitle: overLimitCount > 0
                      ? '$overLimitCount تاجر متجاوز السقف ⚠️'
                      : '$debtorsCount تاجر عليه رصيد',
                  icon: Icons.credit_card_rounded,
                  color: overLimitCount > 0
                      ? Colors.redAccent
                      : const Color(0xFF7C3AED),
                  onTap: onGoToReceivables,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: AccountantKpiTile(
                  title: 'عُهد تم توريدها',
                  value: AccountantFormatters.money(s.totalCustodySettled),
                  subtitle: s.totalShortages > 0
                      ? 'فروقات عجز: ${AccountantFormatters.money(s.totalShortages)}'
                      : 'بدون عجز مسجل ✓',
                  icon: Icons.verified_rounded,
                  color: AppColors.primary,
                  onTap: onGoToCustody,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AccountantKpiTile(
                  title: 'المصروفات التشغيلية',
                  value: AccountantFormatters.money(s.totalExpenses),
                  subtitle: 'أجور توصيل: ${AccountantFormatters.money(s.totalDriverFeesPaid)}',
                  icon: Icons.trending_down_rounded,
                  color: Colors.deepOrange,
                  onTap: onGoToExpenses,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // ── قائمة الدخل والربحية (Income Statement) ──
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.bgCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.analytics_rounded,
                        color: AppColors.primary, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'قائمة الدخل والأرباح (ملخص تنفيذي)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _StatementRow(
                  label: 'صافي المبيعات التراكمي',
                  value: AccountantFormatters.money(s.accumulatedRevenue),
                  color: context.textPrimary,
                ),
                _StatementRow(
                  label: 'إجمالي المرتجعات المسوّاة',
                  value: '- ${AccountantFormatters.money(s.accumulatedReturns)}',
                  color: Colors.deepOrange,
                ),
                _StatementRow(
                  label: 'إجمالي ربح المبيعات (قبل المصاريف)',
                  value: AccountantFormatters.money(s.accumulatedProfit),
                  color: const Color(0xFF0284C7),
                ),
                _StatementRow(
                  label: 'يخصم: المصروفات التشغيلية المسجلة',
                  value: '- ${AccountantFormatters.money(s.totalExpenses)}',
                  color: Colors.redAccent,
                ),
                Divider(height: 18, color: context.borderColor),
                Row(
                  children: [
                    Text(
                      'صافي الدخل التشغيلي بعد المصروفات',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      AccountantFormatters.money(s.netOperatingProfit),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: s.netOperatingProfit >= 0
                            ? AppColors.primary
                            : Colors.red,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // ── توزيع المبيعات المسلمة (كاش vs آجل) ──
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.bgCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'هيكل التحصيل (نقدي COD مقابل الآجل)',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: cashRatio,
                    minHeight: 10,
                    backgroundColor: const Color(0xFF7C3AED).withValues(alpha: 0.2),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(AppColors.primary),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'نقدي: ${AccountantFormatters.money(s.deliveredCashTotal)} (${(cashRatio * 100).toStringAsFixed(0)}%)',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    Text(
                      'آجل: ${AccountantFormatters.money(s.deliveredDeferredTotal)} (${((1 - cashRatio) * 100).toStringAsFixed(0)}%)',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF7C3AED),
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

class _VaultSplitCol extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _VaultSplitCol({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: Colors.white70,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _QuickBankBtn extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickBankBtn({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Column(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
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

class _StatementRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatementRow({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: context.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
