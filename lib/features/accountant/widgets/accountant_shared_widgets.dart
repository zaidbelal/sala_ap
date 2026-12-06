import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';

class AccountantFormatters {
  AccountantFormatters._();

  static final NumberFormat _moneyFmt = NumberFormat('#,##0.##', 'en_US');
  static final DateFormat _dateTimeFmt = DateFormat('yyyy/MM/dd  hh:mm a', 'en_US');
  static final DateFormat _dateFmt = DateFormat('yyyy/MM/dd', 'en_US');

  static String money(double value, {bool withCurrency = true}) {
    final s = _moneyFmt.format(value);
    return withCurrency ? '$s ر.ي' : s;
  }

  static String dateTime(DateTime dt) => _dateTimeFmt.format(dt);
  static String date(DateTime dt) => _dateFmt.format(dt);

  static String expenseCategoryLabel(String cat) => switch (cat) {
        'fuel' => 'وقود ومواصلات',
        'maintenance' => 'صيانة سيارات ومعدات',
        'salaries' => 'رواتب وأجور',
        'packaging' => 'تغليف وتجهيز',
        'rent' => 'إيجار وفواتير',
        'transfer' => 'ترحيل بنكي',
        'capital' => 'رأس مال / رصيد افتتاحي',
        _ => 'مصروفات تشغيلية أخرى',
      };

  static IconData expenseCategoryIcon(String cat) => switch (cat) {
        'fuel' => Icons.local_gas_station_rounded,
        'maintenance' => Icons.build_rounded,
        'salaries' => Icons.groups_rounded,
        'packaging' => Icons.inventory_2_rounded,
        'rent' => Icons.home_work_rounded,
        'transfer' => Icons.swap_horiz_rounded,
        'capital' => Icons.account_balance_wallet_rounded,
        _ => Icons.receipt_long_rounded,
      };
}

class AccountantKpiTile extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String? subtitle;
  final VoidCallback? onTap;

  const AccountantKpiTile({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.borderColor),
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
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 18),
                ),
                const Spacer(),
                if (onTap != null)
                  Icon(Icons.arrow_back_ios_new_rounded,
                      size: 12, color: context.textHint),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: context.textSecondary,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10,
                  color: context.textHint,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AccountantVoucherBadge extends StatelessWidget {
  final String voucherNumber;
  final Color color;

  const AccountantVoucherBadge({
    super.key,
    required this.voucherNumber,
    this.color = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        voucherNumber,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class AccountantEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const AccountantEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 42, color: AppColors.primary),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: context.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: context.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DepositTargetToggle extends StatelessWidget {
  final String value; // 'cash_vault' | 'bank'
  final ValueChanged<String> onChanged;

  const DepositTargetToggle({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _TargetCard(
            label: 'الصندوق النقدي (الخزينة)',
            icon: Icons.point_of_sale_rounded,
            selected: value == 'cash_vault',
            color: AppColors.primary,
            onTap: () => onChanged('cash_vault'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TargetCard(
            label: 'الحساب البنكي',
            icon: Icons.account_balance_rounded,
            selected: value == 'bank',
            color: const Color(0xFF0284C7),
            onTap: () => onChanged('bank'),
          ),
        ),
      ],
    );
  }
}

class _TargetCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  const _TargetCard({
    required this.label,
    required this.icon,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.12) : context.bgInput,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? color : context.borderColor,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: selected ? color : context.textHint),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? color : context.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
