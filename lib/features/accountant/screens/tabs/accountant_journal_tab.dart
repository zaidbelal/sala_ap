import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import '../../services/accountant_service.dart';
import '../../widgets/accountant_shared_widgets.dart';

class AccountantJournalTab extends ConsumerStatefulWidget {
  final AccountantDashboardData data;
  const AccountantJournalTab({super.key, required this.data});

  @override
  ConsumerState<AccountantJournalTab> createState() =>
      _AccountantJournalTabState();
}

class _AccountantJournalTabState extends ConsumerState<AccountantJournalTab> {
  String _typeFilter = 'all';
  String _query = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.data.journal.where((e) {
      if (_typeFilter != 'all' && e.entryType != _typeFilter) {
        if (_typeFilter == 'transfers' &&
            e.entryType != 'vault_to_bank' &&
            e.entryType != 'bank_to_vault' &&
            e.entryType != 'capital_injection') {
          return false;
        } else if (_typeFilter != 'transfers') {
          return false;
        }
      }
      if (_query.isNotEmpty) {
        final tokens = ArabicNormalizer.normalize(_query)
            .split(' ')
            .where((t) => t.isNotEmpty)
            .toList();
        final hay =
            '${e.voucherNumber} ${e.description} ${e.debitAccount} ${e.creditAccount} ${e.createdByName}';
        if (!ArabicNormalizer.matches(hay, tokens)) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _query = v.trim()),
            style: TextStyle(
                fontFamily: 'Cairo', fontSize: 13, color: context.textPrimary),
            decoration: InputDecoration(
              hintText: 'ابحث برقم القيد أو الحساب (مدين/دائن) أو البيان...',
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              for (final f in const [
                ('all', 'جميع القيود', AppColors.primary),
                ('driver_settlement', 'تصفية عُهد', Colors.orange),
                ('credit_payment', 'سداد آجل', Color(0xFF7C3AED)),
                ('expense', 'مصروفات', Colors.redAccent),
                ('transfers', 'تحويلات ورأس مال', Colors.indigo),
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
                        color: _typeFilter == f.$1 ? Colors.white : f.$3,
                      ),
                    ),
                    selected: _typeFilter == f.$1,
                    selectedColor: f.$3,
                    backgroundColor: f.$3.withValues(alpha: 0.1),
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _typeFilter = f.$1),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async => ref.invalidate(accountantDashboardProvider),
            child: entries.isEmpty
                ? const AccountantEmptyState(
                    icon: Icons.menu_book_rounded,
                    title: 'دفتر اليومية فارغ حالياً',
                    subtitle:
                        'تُقيد كل حركة مالية بنظام القيد المزدوج (مدين / دائن) بشكل آلي غير قابل للتعديل',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                    itemCount: entries.length,
                    itemBuilder: (_, i) => _JournalCard(entry: entries[i]),
                  ),
          ),
        ),
      ],
    );
  }
}

class _JournalCard extends StatelessWidget {
  final JournalEntryRecord entry;
  const _JournalCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    final badgeColor = switch (entry.entryType) {
      'driver_settlement' => Colors.orange[800]!,
      'credit_payment' => const Color(0xFF7C3AED),
      'expense' => Colors.redAccent,
      _ => Colors.indigo,
    };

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
                voucherNumber: entry.voucherNumber,
                color: badgeColor,
              ),
              const Spacer(),
              Text(
                AccountantFormatters.money(entry.amount),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                  color: badgeColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.bgInput,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text(
                      'مدين (+)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        entry.debitAccount,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Text(
                      'دائن (-)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0284C7),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        entry.creditAccount,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            entry.description,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              color: context.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'المحاسب: ${entry.createdByName}',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10.5,
                  color: context.textHint,
                ),
              ),
              const Spacer(),
              Text(
                AccountantFormatters.dateTime(entry.createdAt),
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
