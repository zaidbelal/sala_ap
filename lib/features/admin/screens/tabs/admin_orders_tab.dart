import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_text_styles.dart';
import '../../services/admin_service.dart';
import '../../widgets/orders/order_card.dart';
import '../../widgets/orders/order_widgets.dart';

const int _adminOrdersPageSize = 30;

// مزود استماع سحابي مفلتر ومرتب زمنياً في الخادم لضمان جلب أحدث الطلبات بدفعات خفيفة وسريعة
final adminOrdersLimitProvider =
    StateProvider.autoDispose.family<int, String>((ref, key) => _adminOrdersPageSize);
final adminOrdersRealtimeProvider = StreamProvider.autoDispose
    .family<List<AdminOrder>, List<String>?>((ref, statuses) {
  final limit =
      ref.watch(adminOrdersLimitProvider(statuses?.join(',') ?? 'all'));

  Query<Map<String, dynamic>> query =
      FirebaseFirestore.instance.collection('orders');

  // الاستعلام السحابي الصافي عبر الفهرس المركب (status ASC, created_at DESC)
  if (statuses != null && statuses.isNotEmpty) {
    if (statuses.length == 1) {
      query = query.where('status', isEqualTo: statuses.first);
    } else {
      query = query.where('status', whereIn: statuses);
    }
  }

  return query
      .orderBy('created_at', descending: true)
      .limit(limit)
      .snapshots(includeMetadataChanges: false)
      .map((snap) => snap.docs
          .map((d) => AdminOrder.fromMap({'id': d.id, ...d.data()}))
          .toList());
});

class AdminOrdersTab extends ConsumerStatefulWidget {
  final ValueListenable<int>? tabIndexNotifier;
  const AdminOrdersTab({super.key, this.tabIndexNotifier});

  @override
  ConsumerState<AdminOrdersTab> createState() => _AdminOrdersTabState();
}

class _AdminOrdersTabState extends ConsumerState<AdminOrdersTab>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _searchQuery = '';
  String _paymentFilter = 'all'; // all, cash, transfer, credit
  String _dateFilter = 'all'; // all, today, week
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};
  bool _batchBusy = false;

  static const _tabs = [
    (label: 'الكل', statuses: null, color: AppColors.primary),
    (label: 'معلق', statuses: ['pending'], color: Colors.orange),
    (
      label: 'مقبول وتحضير',
      statuses: ['accepted', 'confirmed', 'preparing'],
      color: Colors.blue
    ),
    (
      label: 'في الطريق',
      statuses: ['shipped', 'on_the_way'],
      color: Colors.indigo
    ),
    (label: 'مُسلّم', statuses: ['delivered'], color: Color(0xFF10B981)),
    (
      label: 'ملغي ومرفوض',
      statuses: ['cancelled', 'rejected'],
      color: Colors.red
    ),
    (label: 'مُرتجع', statuses: ['returned'], color: Colors.deepOrange),
    (
      label: 'طلب إرجاع',
      statuses: ['return_requested'],
      color: Colors.deepOrange
    ),
  ];

  @override
  void initState() {
    super.initState();
    final initialIdx =
        (widget.tabIndexNotifier?.value ?? 0).clamp(0, _tabs.length - 1);
    _tabController =
        TabController(length: _tabs.length, vsync: this, initialIndex: initialIdx);
    widget.tabIndexNotifier?.addListener(_onExternalTabRequest);
  }

  @override
  void didUpdateWidget(covariant AdminOrdersTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabIndexNotifier != widget.tabIndexNotifier) {
      oldWidget.tabIndexNotifier?.removeListener(_onExternalTabRequest);
      widget.tabIndexNotifier?.addListener(_onExternalTabRequest);
    }
  }

  void _onExternalTabRequest() {
    final target = widget.tabIndexNotifier?.value ?? 0;
    if (target >= 0 && target < _tabs.length && _tabController.index != target) {
      _tabController.animateTo(target);
    }
  }

  @override
  void dispose() {
    widget.tabIndexNotifier?.removeListener(_onExternalTabRequest);
    _debounce?.cancel();
    _searchCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _searchQuery = val.trim());
    });
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedIds.clear();
    });
  }

  void _toggleOrderSelect(String id) {
    setState(() {
      if (!_selectionMode) _selectionMode = true;
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  List<AdminOrder> _applyFilters(List<AdminOrder> raw) {
    final nowYemen = DateTime.now().toUtc().add(const Duration(hours: 3));
    final startTodayUtc = DateTime.utc(nowYemen.year, nowYemen.month, nowYemen.day)
        .subtract(const Duration(hours: 3));
    final startWeekUtc = startTodayUtc.subtract(const Duration(days: 6));

    return raw.where((o) {
      if (_paymentFilter != 'all') {
        final pm = o.paymentMethod.toLowerCase().trim();
        if (_paymentFilter == 'credit') {
          if (pm != 'credit' && pm != 'deferred') return false;
        } else if (pm != _paymentFilter) {
          return false;
        }
      }
      if (_dateFilter == 'today' && o.createdAt.isBefore(startTodayUtc)) {
        return false;
      }
      if (_dateFilter == 'week' && o.createdAt.isBefore(startWeekUtc)) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final tokens = ArabicNormalizer.normalize(_searchQuery)
            .split(' ')
            .where((t) => t.isNotEmpty)
            .toList();
        final hay =
            '${o.storeName ?? ''} ${o.merchantName} ${o.orderNumber ?? o.id} ${o.phoneNumber ?? ''} ${o.driverName ?? ''}';
        if (!ArabicNormalizer.matches(hay, tokens)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _batchPrepare() async {
    if (_selectedIds.isEmpty || _batchBusy) return;
    final ok = await showAdminConfirmDialog(
      context,
      title: 'بدء تجهيز المحدد',
      body:
          'سيتم نقل ${_selectedIds.length} طلبات إلى حالة "جاري التجهيز". هل تريد المتابعة؟',
      confirmColor: Colors.blue,
      confirmLabel: 'بدء التجهيز',
    );
    if (!ok || !mounted) return;
    await _runBatchUpdate(
      (service, id) => service.updateOrderStatus(id, 'preparing'),
      successLabel: 'تم تحديث الطلبات إلى جاري التجهيز',
    );
  }

  Future<void> _batchAssignDriver() async {
    if (_selectedIds.isEmpty || _batchBusy) return;
    final service = ref.read(adminServiceProvider);
    final driver = await showAdminDriverPickerSheet(context, service);
    if (driver == null || !mounted) return;
    final dId = driver['id']?.toString() ?? '';
    final dName = (driver['full_name'] ?? driver['name'] ?? 'سائق').toString();
    await _runBatchUpdate(
      (s, id) =>
          s.updateOrderStatus(id, 'shipped', driverId: dId, driverName: dName),
      successLabel: 'تم إسناد الطلبات المحددة إلى السائق $dName',
    );
  }

  Future<void> _runBatchUpdate(
    Future<bool> Function(AdminService s, String id) op, {
    required String successLabel,
  }) async {
    setState(() => _batchBusy = true);
    final service = ref.read(adminServiceProvider);
    int succeeded = 0;
    int failed = 0;
    for (final id in _selectedIds.toList()) {
      try {
        await op(service, id);
        succeeded++;
      } catch (_) {
        failed++;
      }
    }
    service.invalidateStatsCache();
    ref.invalidate(adminStatsProvider);
    ref.invalidate(adminTodayStatsProvider);
    if (!mounted) return;
    setState(() {
      _batchBusy = false;
      _selectionMode = false;
      _selectedIds.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failed == 0
              ? '$successLabel ($succeeded طلب)'
              : 'تم تنفيذ $succeeded وفشل $failed طلبات',
          style: const TextStyle(fontFamily: 'Cairo'),
        ),
        backgroundColor: failed == 0 ? AppColors.primary : Colors.orange,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Text(
                  'إدارة الطلبات',
                  style: AppTextStyles.headlineMedium.copyWith(
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _toggleSelectionMode,
                  icon: Icon(
                    _selectionMode
                        ? Icons.close_rounded
                        : Icons.checklist_rounded,
                    size: 18,
                    color: _selectionMode ? Colors.red : AppColors.primary,
                  ),
                  label: Text(
                    _selectionMode ? 'إلغاء التحديد' : 'تحديد متعدد',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _selectionMode ? Colors.red : AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.bolt_rounded, size: 14, color: Colors.green),
                      SizedBox(width: 4),
                      Text(
                        'مباشر',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.green,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // شريط البحث والفلاتر السريعة
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: _onSearchChanged,
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        color: context.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'ابحث برقم الطلب، المتجر، الهاتف أو السائق...',
                      hintStyle: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: context.textHint),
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
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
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
              ],
            ),
          ),

          // فلاتر الدفع والتاريخ
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                _FilterMiniChip(
                  label: _paymentFilter == 'all'
                      ? 'الدفع: الكل'
                      : 'الدفع: ${OrderStatusHelper.payment(_paymentFilter)}',
                  active: _paymentFilter != 'all',
                  onTap: () {
                    const cycle = ['all', 'cash', 'transfer', 'credit'];
                    final next =
                        cycle[(cycle.indexOf(_paymentFilter) + 1) % cycle.length];
                    setState(() => _paymentFilter = next);
                  },
                ),
                const SizedBox(width: 8),
                _FilterMiniChip(
                  label: switch (_dateFilter) {
                    'today' => 'الفترة: اليوم',
                    'week' => 'الفترة: الأسبوع',
                    _ => 'الفترة: الكل',
                  },
                  active: _dateFilter != 'all',
                  onTap: () {
                    const cycle = ['all', 'today', 'week'];
                    final next =
                        cycle[(cycle.indexOf(_dateFilter) + 1) % cycle.length];
                    setState(() => _dateFilter = next);
                  },
                ),
                if (_paymentFilter != 'all' ||
                    _dateFilter != 'all' ||
                    _searchQuery.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _searchQuery = '';
                        _paymentFilter = 'all';
                        _dateFilter = 'all';
                      });
                    },
                    child: const Text('مسح الفلاتر',
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w700)),
                  ),
                ],
              ],
            ),
          ),

          SizedBox(
            height: 40,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _tabs.length,
              itemBuilder: (context, i) {
                final tab = _tabs[i];
                final chipColor = tab.color;
                return AnimatedBuilder(
                  animation: _tabController,
                  builder: (_, __) {
                    final sel = _tabController.index == i;
                    return GestureDetector(
                      onTap: () => _tabController.animateTo(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: sel
                              ? chipColor
                              : chipColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: sel
                                ? chipColor
                                : chipColor.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          tab.label,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: sel ? Colors.white : chipColor,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: _tabs
                  .map((t) => _OrdersList(
                        statuses: t.statuses,
                        filterFn: _applyFilters,
                        selectionMode: _selectionMode,
                        selectedIds: _selectedIds,
                        onToggleSelect: _toggleOrderSelect,
                      ))
                  .toList(),
            ),
          ),
          if (_selectionMode && _selectedIds.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: context.bgHeader,
                border: Border(top: BorderSide(color: context.borderColor)),
                boxShadow: [
                  BoxShadow(
                    color: context.shadowColor,
                    blurRadius: 12,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Text(
                    'المحدد: ${_selectedIds.length}',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w800,
                      color: context.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  if (_batchBusy)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  else ...[
                    OutlinedButton.icon(
                      onPressed: _batchPrepare,
                      icon: const Icon(Icons.inventory_2_rounded, size: 16),
                      label: const Text('تجهيز',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _batchAssignDriver,
                      icon: const Icon(Icons.local_shipping_rounded, size: 16),
                      label: const Text('إسناد لسائق',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.indigo,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterMiniChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _FilterMiniChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? AppColors.primary.withValues(alpha: 0.12)
              : context.bgCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? AppColors.primary : context.borderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active ? AppColors.primary : context.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.swap_vert_rounded,
                size: 14,
                color: active ? AppColors.primary : context.textHint),
          ],
        ),
      ),
    );
  }
}

class _OrdersList extends ConsumerWidget {
  final List<String>? statuses;
  final List<AdminOrder> Function(List<AdminOrder>) filterFn;
  final bool selectionMode;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggleSelect;

  const _OrdersList({
    this.statuses,
    required this.filterFn,
    required this.selectionMode,
    required this.selectedIds,
    required this.onToggleSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(adminOrdersRealtimeProvider(statuses));

    return ordersAsync.when(
      loading: () => const Center(
        child:
            CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2),
      ),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded,
                color: Colors.red, size: 36),
            const SizedBox(height: 8),
            Text(
              'تعذر جلب الطلبات لحظياً: $e',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: context.textSecondary),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () =>
                  ref.invalidate(adminOrdersRealtimeProvider(statuses)),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('إعادة المحاولة',
                  style: TextStyle(fontFamily: 'Cairo')),
            ),
          ],
        ),
      ),
      data: (rawOrders) {
        final orders = filterFn(rawOrders);
        if (orders.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.receipt_long_outlined,
                    size: 72, color: context.textHint),
                const SizedBox(height: 16),
                Text(
                  rawOrders.isEmpty
                      ? 'لا توجد طلبات في هذا القسم حالياً'
                      : 'لا توجد طلبات مطابقة للبحث أو الفلتر',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          );
        }

        final limitKey = statuses?.join(',') ?? 'all';
        final currentLimit = ref.watch(adminOrdersLimitProvider(limitKey));
        final canLoadMore = rawOrders.length >= currentLimit;
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
          itemCount: orders.length + (canLoadMore ? 1 : 0),
          itemBuilder: (_, i) {
            if (i == orders.length) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: TextButton.icon(
                    onPressed: () => ref
                        .read(adminOrdersLimitProvider(limitKey).notifier)
                        .state += _adminOrdersPageSize,
                    icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                    label: const Text('تحميل المزيد من الطلبات',
                        style: TextStyle(
                            fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
                  ),
                ),
              );
            }
            final o = orders[i];
            return OrderCard(
              order: o,
              selectable: selectionMode,
              selected: selectedIds.contains(o.id),
              onToggleSelect: () => onToggleSelect(o.id),
              onStatusChanged: () {
                ref.read(adminServiceProvider).invalidateStatsCache();
                ref.invalidate(adminStatsProvider);
                ref.invalidate(adminTodayStatsProvider);
              },
            );
          },
        );
      },
    );
  }
}
