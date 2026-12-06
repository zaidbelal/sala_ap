import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import '../../../core/services/local_storage.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';

enum DriverStatsPeriod { today, week, all }

final driverStatsPeriodProvider =
    StateProvider.autoDispose<DriverStatsPeriod>((ref) => DriverStatsPeriod.today);

// ══════════════════════════════════════════════════════════
//  Provider — إحصائيات السائق والعهدة النقدية حسب الفترة
// ══════════════════════════════════════════════════════════
final driverStatsProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final driverId = AppStorage.userId ?? '';
  if (driverId.isEmpty) return {};

  final period = ref.watch(driverStatsPeriodProvider);
  final now = DateTime.now();
  final yemenOffset = const Duration(hours: 3);
  final nowYemen = now.toUtc().add(yemenOffset);
  final startOfTodayUtc =
      DateTime.utc(nowYemen.year, nowYemen.month, nowYemen.day)
          .subtract(yemenOffset);
  final startOfWeekUtc = startOfTodayUtc.subtract(const Duration(days: 6));

  try {
    final db = FirebaseFirestore.instance;
    final baseQuery =
        db.collection('orders').where('driver_id', isEqualTo: driverId);

    if (period == DriverStatsPeriod.all) {
      final counts = await Future.wait([
        baseQuery.count().get(),
        baseQuery.where('status', isEqualTo: 'delivered').count().get(),
        baseQuery.where('status', isEqualTo: 'cancelled').count().get(),
        baseQuery.where('status', isEqualTo: 'rejected').count().get(),
        baseQuery.where('status', isEqualTo: 'returned').count().get(),
      ]);

      final total = counts[0].count ?? 0;
      final delivered = counts[1].count ?? 0;
      final cancelled = (counts[2].count ?? 0) +
          (counts[3].count ?? 0) +
          (counts[4].count ?? 0);
      final pending = (total - delivered - cancelled).clamp(0, total);

      double totalEarnings = 0.0;
      double totalCashCod = 0.0;
      const pageSize = 500;
      DocumentSnapshot? cursor;
      bool hasMore = true;
      while (hasMore) {
        var q =
            baseQuery.where('status', isEqualTo: 'delivered').limit(pageSize);
        if (cursor != null) q = q.startAfterDocument(cursor);
        final page = await q.get();
        for (final d in page.docs) {
          final data = d.data();
          totalEarnings += (data['delivery_fee'] as num?)?.toDouble() ?? 0.0;
          final pay = (data['payment_method'] ?? 'cash').toString().toLowerCase();
          if (pay == 'cash') {
            totalCashCod += (data['total_amount'] as num?)?.toDouble() ??
                (data['total'] as num?)?.toDouble() ??
                0.0;
          }
        }
        hasMore = page.docs.length == pageSize;
        cursor = page.docs.isNotEmpty ? page.docs.last : null;
        if (cursor == null) hasMore = false;
      }

      return {
        'total': total,
        'delivered': delivered,
        'cancelled': cancelled,
        'pending': pending,
        'earnings': totalEarnings,
        'cash_cod': totalCashCod,
      };
    }

    // فلترة اليوم أو الأسبوع عبر أحدث الطلبات المرتبطة بالسائق
    final cutoffUtc =
        period == DriverStatsPeriod.today ? startOfTodayUtc : startOfWeekUtc;
    final snap = await baseQuery
        .orderBy('created_at', descending: true)
        .limit(500)
        .get();

    int total = 0;
    int delivered = 0;
    int cancelled = 0;
    int pending = 0;
    double earnings = 0.0;
    double cashCod = 0.0;

    for (final doc in snap.docs) {
      final data = doc.data();
      final status = (data['status'] ?? '').toString().toLowerCase();
      final refDate = AppDateParser.parse(
        status == 'delivered'
            ? (data['delivered_at'] ?? data['created_at'])
            : data['created_at'],
      ).toUtc();
      if (refDate.isBefore(cutoffUtc)) continue;

      total++;
      if (status == 'delivered') {
        delivered++;
        earnings += (data['delivery_fee'] as num?)?.toDouble() ?? 0.0;
        final pay = (data['payment_method'] ?? 'cash').toString().toLowerCase();
        if (pay == 'cash') {
          cashCod += (data['total_amount'] as num?)?.toDouble() ??
              (data['total'] as num?)?.toDouble() ??
              0.0;
        }
      } else if (status == 'cancelled' ||
          status == 'rejected' ||
          status == 'returned') {
        cancelled++;
      } else {
        pending++;
      }
    }

    return {
      'total': total,
      'delivered': delivered,
      'cancelled': cancelled,
      'pending': pending,
      'earnings': earnings,
      'cash_cod': cashCod,
    };
  } catch (e, st) {
    if (kDebugMode) debugPrint('❌ driverStatsProvider error: $e\n$st');
    rethrow;
  }
});

// ══════════════════════════════════════════════════════════
//  الشاشة الرئيسية
// ══════════════════════════════════════════════════════════
class DriverStatsScreen extends ConsumerWidget {
  const DriverStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(driverStatsProvider);
    final period = ref.watch(driverStatsPeriodProvider);

    return Scaffold(
      backgroundColor: context.bgPage,
      appBar: AppBar(
        title: Text(
          'الإحصائيات والعهدة النقدية',
          style: TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
            fontSize: 17,
            color: context.textPrimary,
          ),
        ),
        backgroundColor: context.bgHeader,
        elevation: 0,
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: _PeriodSelector(
              selected: period,
              onChanged: (p) =>
                  ref.read(driverStatsPeriodProvider.notifier).state = p,
            ),
          ),
          Expanded(
            child: statsAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
              error: (_, __) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.wifi_off_rounded,
                          size: 48, color: Colors.red),
                      const SizedBox(height: 12),
                      Text(
                        'تعذّر تحميل الإحصائيات',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'تحقق من اتصال الإنترنت ثم أعد المحاولة',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: context.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: () => ref.invalidate(driverStatsProvider),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('إعادة المحاولة',
                            style: TextStyle(fontFamily: 'Cairo')),
                      ),
                    ],
                  ),
                ),
              ),
              data: (stats) {
                if (stats.isEmpty) {
                  return Center(
                    child: Text(
                      'لا توجد بيانات بعد',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        color: context.textSecondary,
                      ),
                    ),
                  );
                }
                final periodTitle = switch (period) {
                  DriverStatsPeriod.today => 'أرباح اليوم',
                  DriverStatsPeriod.week => 'أرباح آخر 7 أيام',
                  DriverStatsPeriod.all => 'إجمالي الأرباح',
                };
                final codTitle = switch (period) {
                  DriverStatsPeriod.today => 'العهدة النقدية اليوم (كاش محصّل)',
                  DriverStatsPeriod.week => 'العهدة النقدية خلال الأسبوع',
                  DriverStatsPeriod.all => 'إجمالي الكاش المحصّل',
                };

                return RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: () => ref.refresh(driverStatsProvider.future),
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _EarningsCard(
                        title: periodTitle,
                        earnings:
                            (stats['earnings'] as num?)?.toDouble() ?? 0.0,
                      ),
                      const SizedBox(height: 12),
                      _CodWalletCard(
                        title: codTitle,
                        amount: (stats['cash_cod'] as num?)?.toDouble() ?? 0.0,
                      ),
                      const SizedBox(height: 16),

                      // ── شبكة الإحصائيات ───────────────────────────
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 1.4,
                        children: [
                          _StatCard(
                            label: 'إجمالي الطلبات',
                            value: '${stats['total'] ?? 0}',
                            icon: Icons.list_alt_rounded,
                            color: const Color(0xFF6366F1),
                          ),
                          _StatCard(
                            label: 'تم التوصيل',
                            value: '${stats['delivered'] ?? 0}',
                            icon: Icons.check_circle_rounded,
                            color: const Color(0xFF22C55E),
                          ),
                          _StatCard(
                            label: 'قيد التنفيذ',
                            value: '${stats['pending'] ?? 0}',
                            icon: Icons.pending_rounded,
                            color: const Color(0xFFF59E0B),
                          ),
                          _StatCard(
                            label: 'ملغاة',
                            value: '${stats['cancelled'] ?? 0}',
                            icon: Icons.cancel_rounded,
                            color: const Color(0xFFEF4444),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // ── نسبة الإنجاز ──────────────────────────────
                      _CompletionRate(
                        delivered: (stats['delivered'] as num?)?.toInt() ?? 0,
                        total: (stats['total'] as num?)?.toInt() ?? 0,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════
//  Widgets مساعدة
// ══════════════════════════════════════════════════════════

class _PeriodSelector extends StatelessWidget {
  final DriverStatsPeriod selected;
  final ValueChanged<DriverStatsPeriod> onChanged;
  const _PeriodSelector({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final items = const [
      (DriverStatsPeriod.today, 'اليوم'),
      (DriverStatsPeriod.week, 'هذا الأسبوع'),
      (DriverStatsPeriod.all, 'الكل'),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        children: items.map((entry) {
          final isSel = entry.$1 == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(entry.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: isSel ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  entry.$2,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isSel ? Colors.white : context.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _EarningsCard extends StatelessWidget {
  final String title;
  final double earnings;
  const _EarningsCard({required this.title, required this.earnings});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_wallet_rounded,
                  color: Colors.white70, size: 20),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  color: Colors.white70,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${earnings.toStringAsFixed(0)} ر.ي',
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _CodWalletCard extends StatelessWidget {
  final String title;
  final double amount;
  const _CodWalletCard({required this.title, required this.amount});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.payments_rounded,
                color: Colors.amber, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${amount.toStringAsFixed(0)} ر.ي',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: context.textPrimary,
                  ),
                ),
                Text(
                  'مطلوب توريدها للصندوق بعد تسليم الطلبات النقدية',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10,
                    color: context.textHint,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: context.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompletionRate extends StatelessWidget {
  final int delivered;
  final int total;

  const _CompletionRate({required this.delivered, required this.total});

  @override
  Widget build(BuildContext context) {
    final rate = total == 0 ? 0.0 : delivered / total;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'نسبة الإنجاز',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: context.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 12,
              backgroundColor: context.bgInput,
              valueColor: const AlwaysStoppedAnimation(Color(0xFF22C55E)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${(rate * 100).toStringAsFixed(1)}%',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              color: Color(0xFF22C55E),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
