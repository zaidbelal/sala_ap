import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../services/admin_service.dart';
import '../../widgets/orders/order_detail_sheet.dart';

class AdminReturnsPaginationState {
  final List<Map<String, dynamic>> returns;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final Object? error;

  const AdminReturnsPaginationState({
    required this.returns,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
  });

  AdminReturnsPaginationState copyWith({
    List<Map<String, dynamic>>? returns,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    Object? error,
  }) {
    return AdminReturnsPaginationState(
      returns: returns ?? this.returns,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: error,
    );
  }
}

class AdminReturnsPaginationNotifier
    extends StateNotifier<AdminReturnsPaginationState> {
  static const int _pageSize = 30;
  DocumentSnapshot? _lastDoc;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _liveSub;
  final Map<String, Map<String, dynamic>> _olderReturns = {};

  AdminReturnsPaginationNotifier()
      : super(const AdminReturnsPaginationState(returns: [], isLoading: true)) {
    loadInitial();
  }

  @override
  void dispose() {
    _liveSub?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> _sortDescending(
      Iterable<Map<String, dynamic>> items) {
    final list = items.toList();
    list.sort((a, b) => AppDateParser.parse(b['created_at'])
        .compareTo(AppDateParser.parse(a['created_at'])));
    return list;
  }

  void updateLocally(String returnId, String newStatus,
      {String? rejectionReason}) {
    if (_olderReturns.containsKey(returnId)) {
      _olderReturns[returnId] = {
        ..._olderReturns[returnId]!,
        'status': newStatus,
        if (rejectionReason != null) 'rejection_reason': rejectionReason,
      };
    }
    final updated = state.returns.map((r) {
      if (r['id']?.toString() == returnId) {
        return {
          ...r,
          'status': newStatus,
          if (rejectionReason != null) 'rejection_reason': rejectionReason,
        };
      }
      return r;
    }).toList();
    state = state.copyWith(returns: updated);
  }

  Future<void> loadInitial({bool silent = false}) async {
    if (!silent) {
      state = state.copyWith(isLoading: true, error: null);
    }
    await _liveSub?.cancel();
    _olderReturns.clear();
    _lastDoc = null;

    _liveSub = FirebaseFirestore.instance
        .collection('order_returns')
        .orderBy('created_at', descending: true)
        .limit(_pageSize)
        .snapshots(includeMetadataChanges: false)
        .listen(
      (snap) {
        if (!mounted) return;
        if (_olderReturns.isEmpty) {
          _lastDoc = snap.docs.isNotEmpty ? snap.docs.last : null;
        }
        final liveMap = {
          for (final d in snap.docs) d.id: {'id': d.id, ...d.data()}
        };
        final merged = <String, Map<String, dynamic>>{
          ..._olderReturns,
          ...liveMap,
        };
        state = state.copyWith(
          returns: _sortDescending(merged.values),
          isLoading: false,
          hasMore: _olderReturns.isEmpty
              ? snap.docs.length == _pageSize
              : state.hasMore,
        );
      },
      onError: (e) {
        if (!mounted) return;
        state = state.copyWith(isLoading: false, error: e);
      },
    );
  }

  Future<void> loadMore() async {
    if (state.isLoadingMore || !state.hasMore || _lastDoc == null) return;

    state = state.copyWith(isLoadingMore: true);
    try {
      final snap = await FirebaseFirestore.instance
          .collection('order_returns')
          .orderBy('created_at', descending: true)
          .startAfterDocument(_lastDoc!)
          .limit(_pageSize)
          .get();
      if (!mounted) return;
      _lastDoc = snap.docs.isNotEmpty ? snap.docs.last : null;
      for (final d in snap.docs) {
        _olderReturns[d.id] = {'id': d.id, ...d.data()};
      }

      final map = {for (final r in state.returns) r['id'].toString(): r};
      map.addAll(_olderReturns);

      state = state.copyWith(
        returns: _sortDescending(map.values),
        isLoadingMore: false,
        hasMore: snap.docs.length == _pageSize,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(isLoadingMore: false);
    }
  }
}

final adminReturnsPaginationProvider = StateNotifierProvider.autoDispose<
    AdminReturnsPaginationNotifier, AdminReturnsPaginationState>((ref) {
  return AdminReturnsPaginationNotifier();
});

class AdminReturnsTab extends ConsumerStatefulWidget {
  const AdminReturnsTab({super.key});

  @override
  ConsumerState<AdminReturnsTab> createState() => _AdminReturnsTabState();
}

class _AdminReturnsTabState extends ConsumerState<AdminReturnsTab> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _statusFilter = 'all'; // all, pending, accepted, rejected

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _filter(List<Map<String, dynamic>> raw) {
    return raw.where((r) {
      final st = r['status']?.toString() ?? 'pending';
      if (_statusFilter != 'all' && st != _statusFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final tokens = ArabicNormalizer.normalize(_searchQuery)
            .split(' ')
            .where((t) => t.isNotEmpty)
            .toList();
        final hay =
            '${r['store_name'] ?? ''} ${r['customer_name'] ?? r['merchant_name'] ?? ''} ${r['product_name'] ?? ''} ${r['return_number'] ?? r['invoice_number'] ?? ''} ${r['contact'] ?? ''}';
        if (!ArabicNormalizer.matches(hay, tokens)) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final paginationState = ref.watch(adminReturnsPaginationProvider);
    final notifier = ref.read(adminReturnsPaginationProvider.notifier);
    final filtered = _filter(paginationState.returns);

    return SafeArea(
      child: Column(
        children: [
          // ── العنوان ──
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('المرجوعات',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: context.textPrimary)),
                      Text(
                        'المحمل: ${paginationState.returns.length}  •  المعروض: ${filtered.length}',
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            color: context.textSecondary,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded,
                      color: AppColors.primary),
                  onPressed: () => notifier.loadInitial(),
                ),
              ],
            ),
          ),

          // ── البحث ──
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  color: context.textPrimary),
              decoration: InputDecoration(
                hintText: 'ابحث باسم المتجر، المنتج، أو رقم الفاتورة...',
                hintStyle: TextStyle(
                    fontFamily: 'Cairo', fontSize: 12, color: context.textHint),
                prefixIcon: Icon(Icons.search_rounded,
                    size: 20, color: context.textHint),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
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

          // ── فلاتر الحالة ──
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                for (final item in const [
                  ('all', 'الكل', AppColors.primary),
                  ('pending', 'قيد المراجعة', Colors.orange),
                  ('accepted', 'مقبول', Colors.green),
                  ('rejected', 'مرفوض', Colors.red),
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text(
                        item.$2,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _statusFilter == item.$1
                              ? Colors.white
                              : item.$3,
                        ),
                      ),
                      selected: _statusFilter == item.$1,
                      selectedColor: item.$3,
                      backgroundColor: item.$3.withValues(alpha: 0.1),
                      side: BorderSide(
                        color: _statusFilter == item.$1
                            ? item.$3
                            : item.$3.withValues(alpha: 0.3),
                      ),
                      showCheckmark: false,
                      onSelected: (_) =>
                          setState(() => _statusFilter = item.$1),
                    ),
                  ),
              ],
            ),
          ),

          // ── القائمة مع التصفح ──
          Expanded(
            child: paginationState.isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary))
                : paginationState.error != null
                    ? Center(
                        child: Text('خطأ: ${paginationState.error}',
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                color: context.textSecondary)))
                    : filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.assignment_return_outlined,
                                    size: 64, color: context.textHint),
                                const SizedBox(height: 12),
                                Text(
                                    paginationState.returns.isEmpty
                                        ? 'لا توجد مرجوعات'
                                        : 'لا توجد نتائج مطابقة للفلتر',
                                    style: TextStyle(
                                        fontFamily: 'Cairo',
                                        color: context.textSecondary)),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            color: AppColors.primary,
                            onRefresh: () async => notifier.loadInitial(),
                            child: ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: filtered.length +
                                  (paginationState.hasMore ? 1 : 0),
                              itemBuilder: (_, i) {
                                if (i == filtered.length) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 16),
                                    child: Center(
                                      child: TextButton.icon(
                                        onPressed: paginationState.isLoadingMore
                                            ? null
                                            : () => notifier.loadMore(),
                                        icon: paginationState.isLoadingMore
                                            ? const SizedBox(
                                                width: 16,
                                                height: 16,
                                                child:
                                                    CircularProgressIndicator(
                                                        strokeWidth: 2),
                                              )
                                            : const Icon(
                                                Icons.arrow_downward_rounded),
                                        label: const Text(
                                          'تحميل المزيد من المرجوعات',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return _ReturnCard(
                                  data: filtered[i],
                                  onStatusChanged: () => notifier.loadInitial(),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════
// بطاقة الإرجاع
// ════════════════════════════════════════
class _ReturnCard extends ConsumerWidget {
  final Map<String, dynamic> data;
  final VoidCallback onStatusChanged;
  const _ReturnCard({required this.data, required this.onStatusChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = data['status']?.toString() ?? 'pending';
    final productName = data['product_name']?.toString() ?? 'منتج';
    final qty = (data['quantity'] as num?)?.toInt() ?? 0;
    final refundAmt = (data['refund_amount'] as num?)?.toDouble() ?? 0.0;
    final reason = data['reason']?.toString() ?? '';
    final storeName = data['store_name']?.toString() ?? '';
    final contact = data['contact']?.toString() ?? '';
    final createdAt = data['created_at'] != null
        ? (data['created_at'] is Timestamp
            ? (data['created_at'] as Timestamp).toDate()
            : DateTime.tryParse(data['created_at'].toString()))
        : null;

    final orderId = data['order_id']?.toString() ?? '';
    final phone = contact;
    final serverRetNum =
        (data['return_number'] ?? data['invoice_number'])?.toString().trim() ??
            '';
    final invoiceNum = serverRetNum.isNotEmpty
        ? serverRetNum
        : (orderId.isNotEmpty && orderId.length >= 8
            ? orderId.substring(0, 8).toUpperCase()
            : orderId);
    final displayStore = storeName.isNotEmpty
        ? storeName
        : (contact.isNotEmpty ? 'هاتف: $contact' : 'عميل #$invoiceNum');
    final customerPersonName =
        (data['customer_name'] ?? data['merchant_name'] ?? '')
            .toString()
            .trim();
    final (statusLabel, statusColor) = switch (status) {
      'accepted' => ('مقبول ✓', Colors.green),
      'rejected' => ('مرفوض ✗', Colors.red),
      _ => ('قيد المراجعة', Colors.orange),
    };

    return GestureDetector(
      onTap: orderId.isEmpty
          ? null
          : () async {
              final order =
                  await ref.read(adminServiceProvider).getOrderById(orderId);
              if (!context.mounted || order == null) return;
              await showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => OrderDetailSheet(
                  order: order,
                  onStatusChanged: onStatusChanged,
                ),
              );
            },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: statusColor.withValues(alpha: 0.25)),
          boxShadow: [
            BoxShadow(
              color: context.shadowColor,
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── رأس ──
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.08),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.assignment_return_rounded,
                        color: statusColor, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayStore,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: context.textPrimary),
                        ),
                        if (customerPersonName.isNotEmpty &&
                            customerPersonName != displayStore)
                          Text(customerPersonName,
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  color: context.textSecondary)),
                        if (phone.isNotEmpty)
                          Text(phone,
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  color: context.textSecondary)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(statusLabel,
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusColor)),
                      ),
                      if (invoiceNum.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(invoiceNum,
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                color: context.textHint)),
                      ],
                      if (createdAt != null)
                        Text(
                          '${createdAt.day}/${createdAt.month}/${createdAt.year}',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: context.textHint),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // ── المنتج ──
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Row(
                children: [
                  Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          color: statusColor, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(productName,
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: context.textPrimary)),
                  ),
                  Builder(
                    builder: (context) {
                      final unitLabel =
                          data['unit_label']?.toString().trim() ?? 'كرتون';
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('$qty $unitLabel',
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: statusColor)),
                      );
                    },
                  ),
                ],
              ),
            ),
            if (refundAmt > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Row(
                  children: [
                    const Icon(Icons.payments_outlined,
                        size: 14, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Text(
                      'قيمة الاسترداد: ${refundAmt.toStringAsFixed(0)} ر.ي',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    const Spacer(),
                    if (orderId.isNotEmpty)
                      Text(
                        'اضغط لعرض الطلب الأصلي ↗',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10.5,
                          color: context.textHint,
                        ),
                      ),
                  ],
                ),
              ),
// ── السبب ──
          if (reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded,
                      size: 14, color: Colors.orange),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('سبب الإرجاع: $reason',
                        style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: Colors.orange,
                            fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          if (status == 'rejected' &&
              (data['rejection_reason']?.toString().trim().isNotEmpty ?? false))
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.cancel_outlined,
                      size: 14, color: Colors.red),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'سبب الرفض: ${data['rejection_reason']}',
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: Colors.red,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          // ── أزرار القبول / الرفض (للمعلقة فقط) ──
          if (status == 'pending')
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _confirmReject(
                          context, ref, data['id']?.toString() ?? ''),
                      icon: const Icon(Icons.close_rounded,
                          size: 16, color: Colors.red),
                      label: const Text('رفض',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.w700,
                              color: Colors.red)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.red),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _updateStatus(context, ref,
                          data['id']?.toString() ?? '', 'accepted'),
                      icon: const Icon(Icons.check_rounded,
                          size: 16, color: Colors.white),
                      label: const Text('قبول',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmReject(
      BuildContext context, WidgetRef ref, String returnId) async {
    // نجعل الـ Dialog كـ Stateful مستقل ليتحكم بنفسه بـ TextEditingController
    // ويتخلص منه بأمان بعد اكتمال إغلاق النافذة تماماً
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _RejectReasonDialog(),
    );

    if (result != null && context.mounted) {
      // نؤخر التحديث حتى ينتهي إغلاق نافذة الـ Dialog بالكامل
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          _updateStatus(
            context,
            ref,
            returnId,
            'rejected',
            rejectionReason: result.isNotEmpty ? result : null,
          );
        }
      });
    }
  }

  Future<void> _updateStatus(
      BuildContext context, WidgetRef ref, String returnId, String newStatus,
      {String? rejectionReason}) async {
    if (returnId.isEmpty) return;

    final previousStatus = data['status']?.toString() ?? 'pending';
    HapticFeedback.mediumImpact();

    final messenger = ScaffoldMessenger.of(context);

    ref.read(adminReturnsPaginationProvider.notifier).updateLocally(
          returnId,
          newStatus,
          rejectionReason: rejectionReason,
        );

    try {
      await ref.read(adminServiceProvider).updateReturnStatus(
            returnId,
            newStatus,
            rejectionReason: rejectionReason,
          );
      ref.read(adminServiceProvider).invalidateStatsCache();
      ref.invalidate(adminStatsProvider);
      ref.invalidate(adminTodayStatsProvider);
      messenger.clearSnackBars();
      messenger.showSnackBar(SnackBar(
        content: Text(
          newStatus == 'accepted'
              ? 'تم قبول الإرجاع بنجاح ✓'
              : 'تم رفض الإرجاع',
          style: const TextStyle(fontFamily: 'Cairo'),
        ),
        backgroundColor: newStatus == 'accepted' ? Colors.green : Colors.red,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ));
    } catch (e) {
      // في حال فشل الشبكة يتم استرجاع الحالة السابقة فوراً
      ref.read(adminReturnsPaginationProvider.notifier).updateLocally(
            returnId,
            previousStatus,
          );
      messenger.showSnackBar(SnackBar(
        content: Text('فشل الاتصال: $e',
            style: const TextStyle(fontFamily: 'Cairo')),
        backgroundColor: Colors.red,
      ));
    }
  }
}

class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog();

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  late final TextEditingController _reasonCtrl;

  @override
  void initState() {
    super.initState();
    _reasonCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose(); // يتخلص من المتحكم بأمان تام فقط بعد خروج النافذة
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        'رفض طلب الإرجاع',
        style: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w800,
          fontSize: 16,
          color: context.textPrimary,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'اكتب سبب الرفض ليظهر للتاجر في السجل والإشعار:',
            style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: context.textSecondary),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _reasonCtrl,
            maxLines: 2,
            textDirection: TextDirection.rtl,
            style: TextStyle(
                fontFamily: 'Cairo', fontSize: 13, color: context.textPrimary),
            decoration: InputDecoration(
              hintText:
                  'مثال: المنتج مستخدم / تلف سوء تخزين / مضت مهلة الإرجاع...',
              hintStyle: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: context.textHint,
              ),
              filled: true,
              fillColor: context.bgInput,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: context.borderColor),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            FocusScope.of(context).unfocus();
            Navigator.pop(context, null);
          },
          child: Text(
            'إلغاء',
            style: TextStyle(fontFamily: 'Cairo', color: context.textSecondary),
          ),
        ),
        ElevatedButton(
          onPressed: () {
            final reason = _reasonCtrl.text.trim();
            FocusScope.of(context).unfocus();
            Navigator.pop(context, reason);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text(
            'تأكيد الرفض',
            style: TextStyle(
              fontFamily: 'Cairo',
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
