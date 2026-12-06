import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import 'package:wissal/core/widgets/app_map.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_text_styles.dart';
import '../../services/admin_service.dart';
import '../../widgets/orders/order_detail_sheet.dart';
import '../../widgets/orders/order_widgets.dart';

// ══════════════════════════════════════════
// Providers
// ══════════════════════════════════════════
// جلب التجار بنظام التصفح على دفعات لتوفير استهلاك الفايربيز
final merchantsLoadingMoreProvider =
    StateProvider.autoDispose<bool>((ref) => false);

class MerchantsPaginationNotifier
    extends StateNotifier<AsyncValue<List<Map<String, dynamic>>>> {
  final Ref _ref;
  MerchantsPaginationNotifier(this._ref) : super(const AsyncValue.loading()) {
    loadInitial();
  }

  DocumentSnapshot? _lastDoc;
  bool _hasMore = true;
  static const int _pageSize = 30;
  int _requestGeneration = 0;
  String currentQuery = '';
  _Filter currentFilter = _Filter.all;
  bool get hasMore => _hasMore;
  Query<Map<String, dynamic>> _buildBaseQuery(_Filter filter) {
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance
        .collection('profiles')
        .where('role', isEqualTo: 'merchant');

    if (filter == _Filter.banned) {
      query = query.where('is_banned', isEqualTo: true);
    } else if (filter == _Filter.active) {
      query = query
          .where('is_active', isEqualTo: true)
          .where('is_banned', isEqualTo: false);
    } else if (filter == _Filter.inactive) {
      query = query
          .where('is_active', isEqualTo: false)
          .where('is_banned', isEqualTo: false);
    }
    return query.orderBy('created_at', descending: true);
  }

  Future<void> loadInitial(
      {String query = '', _Filter filter = _Filter.all}) async {
    if (!mounted) return;
    final gen = ++_requestGeneration;
    _lastDoc = null;
    currentQuery = query.trim();
    currentFilter = filter;
    state = const AsyncValue.loading();
    try {
      final fetchLimit = currentQuery.isNotEmpty ? 500 : _pageSize;
      final snap = await _buildBaseQuery(filter)
          .limit(fetchLimit)
          .get(const GetOptions(source: Source.serverAndCache));
      if (!mounted || gen != _requestGeneration) return;
      _lastDoc = snap.docs.isNotEmpty ? snap.docs.last : null;
      _hasMore = currentQuery.isEmpty && snap.docs.length == _pageSize;
      final list = snap.docs.map((doc) {
        final data = doc.data();
        return <String, dynamic>{'id': doc.id, ...data};
      }).toList();

      state = AsyncValue.data(list);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> loadMore() async {
    if (!_hasMore ||
        _ref.read(merchantsLoadingMoreProvider) ||
        _lastDoc == null) return;
    _ref.read(merchantsLoadingMoreProvider.notifier).state = true;

    try {
      final snap = await _buildBaseQuery(currentFilter)
          .startAfterDocument(_lastDoc!)
          .limit(_pageSize)
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(const Duration(seconds: 6));
      if (!mounted) return;
      _lastDoc = snap.docs.isNotEmpty ? snap.docs.last : null;
      _hasMore = snap.docs.length == _pageSize;

      final current = state.value ?? [];
      final more = snap.docs.map((doc) {
        final data = doc.data();
        return <String, dynamic>{'id': doc.id, ...data};
      }).toList();

      final Map<String, Map<String, dynamic>> mergedMap = {
        for (final item in current) item['id'] as String: item
      };
      for (final item in more) {
        mergedMap[item['id'] as String] = item;
      }

      state = AsyncValue.data(mergedMap.values.toList());
    } catch (e, st) {
      if (kDebugMode) debugPrint('Error loading more merchants: $e\n$st');
    } finally {
      _ref.read(merchantsLoadingMoreProvider.notifier).state = false;
    }
  }
}

final _merchantsProvider = StateNotifierProvider.autoDispose<
    MerchantsPaginationNotifier, AsyncValue<List<Map<String, dynamic>>>>((ref) {
  return MerchantsPaginationNotifier(ref);
});
final _staffUsersProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  return ref.read(adminServiceProvider).getStaffUsers();
});
final _merchantStatsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, merchantId) {
  return ref.read(adminServiceProvider).getMerchantStats(merchantId);
});

// ══════════════════════════════════════════
// الصفحة الرئيسية
// ══════════════════════════════════════════

class AdminMerchantsTab extends ConsumerStatefulWidget {
  const AdminMerchantsTab({super.key});

  @override
  ConsumerState<AdminMerchantsTab> createState() => _AdminMerchantsTabState();
}

class _AdminMerchantsTabState extends ConsumerState<AdminMerchantsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';
  _Filter _filter = _Filter.all;
  int _segment = 0; // 0: التجار، 1: السائقون والفريق
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refreshCurrent() {
    if (_segment == 0) {
      ref
          .read(_merchantsProvider.notifier)
          .loadInitial(query: _search, filter: _filter);
    } else {
      ref.invalidate(_staffUsersProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final merchantsAsync = ref.watch(_merchantsProvider);
    final staffAsync = ref.watch(_staffUsersProvider);

    return SafeArea(
      child: Column(
        children: [
          _buildHeader(),
          _buildSegmentToggle(),
          _buildSearchBar(),
          _buildFilterChips(),
          Expanded(
            child: _segment == 0
                ? merchantsAsync.when(
                    loading: () => const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.primary),
                    ),
                    error: (_, __) => _buildError(),
                    data: (merchants) => _buildList(merchants),
                  )
                : staffAsync.when(
                    loading: () => const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.primary),
                    ),
                    error: (_, __) => _buildError(),
                    data: (staff) => _buildStaffList(staff),
                  ),
          ),
        ],
      ),
    );
  }

  // ── الرأس ──
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _segment == 0 ? 'إدارة التجار' : 'السائقون والفريق',
              style: AppTextStyles.headlineMedium.copyWith(
                fontWeight: FontWeight.w800,
                color: context.textPrimary,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: _refreshCurrent,
            tooltip: 'تحديث',
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentToggle() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.borderColor),
        ),
        child: Row(
          children: [
            _SegmentTabBtn(
              label: 'التجار 🏪',
              selected: _segment == 0,
              onTap: () => setState(() => _segment = 0),
            ),
            _SegmentTabBtn(
              label: 'السائقون والفريق 🚚',
              selected: _segment == 1,
              onTap: () => setState(() => _segment = 1),
            ),
          ],
        ),
      ),
    );
  }

// ── شريط البحث ──
  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) {
          setState(() => _search = v);
          _searchDebounce?.cancel();
          _searchDebounce = Timer(const Duration(milliseconds: 300), () {
            if (!mounted || _segment != 0) return;
            ref
                .read(_merchantsProvider.notifier)
                .loadInitial(query: _search, filter: _filter);
          });
        },
        decoration: InputDecoration(
          hintText: _segment == 0
              ? 'بحث بالاسم، البقالة، أو الهاتف...'
              : 'بحث باسم السائق أو العضو أو الهاتف...',
          hintStyle: TextStyle(
              fontFamily: 'Cairo', color: context.textHint, fontSize: 13),
          prefixIcon:
              Icon(Icons.search_rounded, color: context.textHint, size: 20),
          suffixIcon: _searchCtrl.text.isNotEmpty
              ? GestureDetector(
                  onTap: () {
                    _searchDebounce?.cancel();
                    _searchCtrl.clear();
                    FocusScope.of(context).unfocus();
                    setState(() => _search = '');
                    if (_segment == 0) {
                      ref
                          .read(_merchantsProvider.notifier)
                          .loadInitial(query: '', filter: _filter);
                    }
                  },
                  child: Icon(Icons.close_rounded,
                      size: 18, color: context.textHint))
              : null,
          filled: true,
          fillColor: context.bgCard,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: context.borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: context.borderColor, width: 1),
          ),
        ),
        style: TextStyle(
            fontFamily: 'Cairo', fontSize: 13, color: context.textPrimary),
      ),
    );
  }

  void _selectFilter(_Filter next) {
    if (_filter == next) return;
    setState(() => _filter = next);
    if (_segment == 0) {
      ref
          .read(_merchantsProvider.notifier)
          .loadInitial(query: _search, filter: next);
    }
  }

  Widget _buildFilterChips() {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _FilterChip(
              label: 'الكل',
              filter: _Filter.all,
              current: _filter,
              onTap: () => _selectFilter(_Filter.all)),
          const SizedBox(width: 8),
          _FilterChip(
              label: 'مفعّل',
              filter: _Filter.active,
              current: _filter,
              onTap: () => _selectFilter(_Filter.active)),
          const SizedBox(width: 8),
          _FilterChip(
              label: 'معطّل',
              filter: _Filter.inactive,
              current: _filter,
              onTap: () => _selectFilter(_Filter.inactive)),
          const SizedBox(width: 8),
          _FilterChip(
              label: 'محظور',
              filter: _Filter.banned,
              current: _filter,
              onTap: () => _selectFilter(_Filter.banned)),
        ],
      ),
    );
  }

  Widget _buildStaffList(List<Map<String, dynamic>> staff) {
    final filtered = _applyFilters(staff);
    if (staff.isEmpty) {
      return _buildEmpty(
          'لا يوجد سائقون أو أعضاء فريق مسجلون', Icons.badge_outlined);
    }
    if (filtered.isEmpty) {
      return _buildEmpty('لا توجد نتائج مطابقة للبحث', Icons.search_off_rounded);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.indigo.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'عرض ${filtered.length} عضو / سائق',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.indigo,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async => ref.invalidate(_staffUsersProvider),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              itemCount: filtered.length,
              itemBuilder: (_, i) => _MerchantCard(
                merchant: filtered[i],
                onTap: () => _showMerchantDetails(context, ref, filtered[i]),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── قائمة التجار الموفرة لاستهلاك البيانات ──
  Widget _buildList(List<Map<String, dynamic>> merchants) {
    late final filtered = _applyFilters(merchants);
    final pagination = ref.watch(_merchantsProvider.notifier);
    final isLoadingMore = ref.watch(merchantsLoadingMoreProvider);

    if (merchants.isEmpty) {
      return _buildEmpty('لا يوجد تجار مسجلون', Icons.store_outlined);
    }
    if (filtered.isEmpty && !pagination.hasMore) {
      return _buildEmpty(
          _search.isNotEmpty
              ? 'لا نتائج لـ "$_search"'
              : 'لا يوجد في هذه الفئة',
          Icons.search_off_rounded);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'عرض ${filtered.length} تاجر',
                style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary),
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async => ref
                .read(_merchantsProvider.notifier)
                .loadInitial(query: _search, filter: _filter),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              itemCount: filtered.length + (pagination.hasMore ? 1 : 0),
              itemBuilder: (_, i) {
                if (i == filtered.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: TextButton.icon(
                        onPressed:
                            isLoadingMore ? null : () => pagination.loadMore(),
                        icon: isLoadingMore
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.arrow_downward_rounded),
                        label: Text(
                          _search.isEmpty
                              ? 'تحميل المزيد من التجار'
                              : 'البحث في المزيد من التجار',
                          style: const TextStyle(
                              fontFamily: 'Cairo', fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  );
                }
                return _MerchantCard(
                  merchant: filtered[i],
                  onTap: () => _showMerchantDetails(context, ref, filtered[i]),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  List<Map<String, dynamic>> _applyFilters(List<Map<String, dynamic>> all) {
    List<Map<String, dynamic>> result = all;

    // فلتر الحالة
    result = result.where((m) {
      final isBanned = m['is_banned'] as bool? ?? false;
      final isActive = m['is_active'] as bool? ?? false;
      return switch (_filter) {
        _Filter.all => true,
        _Filter.active => isActive && !isBanned,
        _Filter.inactive => !isActive && !isBanned,
        _Filter.banned => isBanned,
      };
    }).toList();

    if (_search.trim().isNotEmpty) {
      final normQuery = ArabicNormalizer.normalize(_search);
      result = result.where((m) {
        final name =
            ArabicNormalizer.normalize(m['full_name']?.toString() ?? '');
        final store =
            ArabicNormalizer.normalize(m['store_name']?.toString() ?? '');
        final phone = (m['phone_number']?.toString() ?? '');
        return name.contains(normQuery) ||
            store.contains(normQuery) ||
            phone.contains(_search.trim());
      }).toList();
    }
    return result;
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, size: 56, color: context.textHint),
          const SizedBox(height: 12),
          Text(
              _segment == 0
                  ? 'فشل تحميل التجار'
                  : 'فشل تحميل السائقين والفريق',
              style:
                  TextStyle(fontFamily: 'Cairo', color: context.textSecondary)),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _refreshCurrent,
            child: const Text('إعادة المحاولة',
                style:
                    TextStyle(fontFamily: 'Cairo', color: AppColors.primary)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(String msg, IconData icon) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64, color: context.textHint),
          const SizedBox(height: 12),
          Text(msg,
              style:
                  TextStyle(fontFamily: 'Cairo', color: context.textSecondary)),
        ],
      ),
    );
  }

  void _showMerchantDetails(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> merchant,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MerchantDetailsSheet(
        merchant: merchant,
        onRefresh: () {
          ref
              .read(_merchantsProvider.notifier)
              .loadInitial(query: _search, filter: _filter);
          ref.invalidate(_staffUsersProvider);
        },
      ),
    );
  }
}

class _SegmentTabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SegmentTabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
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
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? AppColors.primary : context.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════
// Enum الفلتر
// ══════════════════════════════════════════

enum _Filter { all, active, inactive, banned }

// ══════════════════════════════════════════
// شريحة الفلتر
// ══════════════════════════════════════════

class _FilterChip extends StatelessWidget {
  final String label;
  final _Filter filter;
  final _Filter current;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.filter,
    required this.current,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selected = filter == current;
    final color = switch (filter) {
      _Filter.active => AppColors.primary,
      _Filter.inactive => Colors.orange,
      _Filter.banned => Colors.red,
      _Filter.all => AppColors.primary,
    };

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color : context.bgCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? color : context.borderColor),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : context.textSecondary,
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════
// بطاقة التاجر
// ══════════════════════════════════════════
class _MerchantCard extends StatelessWidget {
  final Map<String, dynamic> merchant;
  final VoidCallback onTap;

  const _MerchantCard({required this.merchant, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isBanned = merchant['is_banned'] as bool? ?? false;
    final isActive = merchant['is_active'] as bool? ?? false;
    final role = merchant['role']?.toString() ?? 'merchant';
    final name = merchant['full_name'] ?? 'بدون اسم';
    final store = merchant['store_name'] as String? ?? '';
    final phone =
        (merchant['phone_number'] as String? ?? '').replaceFirst('+967', '0');
    final activeLoad = (merchant['active_orders_count'] as int?) ?? 0;
    final allowCredit = merchant['allow_credit'] == true;
    final creditLimit = (merchant['credit_limit'] as num?)?.toDouble() ?? 0.0;

    final lat = (merchant['latitude'] as num?)?.toDouble();
    final lng = (merchant['longitude'] as num?)?.toDouble();
    final hasLocation = lat != null && lng != null;

    final Color statusColor = isBanned
        ? Colors.red
        : isActive
            ? AppColors.primary
            : Colors.orange;
    final String statusLabel = isBanned
        ? 'محظور'
        : isActive
            ? 'مفعّل'
            : 'معطّل';
    final IconData statusIcon = isBanned
        ? Icons.block_rounded
        : isActive
            ? Icons.check_circle_rounded
            : Icons.pause_circle_rounded;
    final IconData roleAvatarIcon = switch (role) {
      'driver' => Icons.local_shipping_rounded,
      'admin' || 'super_admin' => Icons.admin_panel_settings_rounded,
      _ => Icons.store_rounded,
    };

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: BorderRadius.circular(18),
          border: isBanned
              ? Border.all(color: Colors.red.withValues(alpha: 0.3), width: 1.5)
              : Border.all(color: context.borderColor),
          boxShadow: [
            BoxShadow(
              color: context.shadowColor,
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(roleAvatarIcon, color: statusColor, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      store.isNotEmpty ? store : name,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: context.textPrimary,
                      ),
                    ),
                    if (store.isNotEmpty)
                      Text(
                        name,
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: context.textSecondary),
                      ),
                    Row(
                      children: [
                        Icon(Icons.phone_outlined,
                            size: 12, color: context.textHint),
                        const SizedBox(width: 4),
                        Text(
                          phone,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: context.textSecondary),
                        ),
                      ],
                    ),
                    if (hasLocation)
                      Row(
                        children: [
                          Icon(Icons.location_on_outlined,
                              size: 12, color: context.textHint),
                          const SizedBox(width: 4),
                          Text(
                            '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}',
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: context.textHint),
                          ),
                        ],
                      ),
                    if (role == 'driver') ...[
                      const SizedBox(height: 4),
                      Text(
                        activeLoad > 0
                            ? '🚚 $activeLoad طلب قيد التوصيل حالياً'
                            : '🚚 سائق توصيل • متفرغ',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.indigo,
                        ),
                      ),
                    ] else if (role == 'merchant' && allowCredit) ...[
                      const SizedBox(height: 4),
                      Text(
                        '💳 آجل مفعّل (سقف: ${creditLimit.toStringAsFixed(0)} ر.ي)',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0284C7),
                        ),
                      ),
                    ] else if (role != 'merchant') ...[
                      const SizedBox(height: 4),
                      Text(
                        '👑 صلاحية: $role',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF6A1B9A),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 11, color: statusColor),
                    const SizedBox(width: 3),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── شارة إحصائية صغيرة ──
class StatBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const StatBadge({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color),
        ),
        Text(
          label,
          style: TextStyle(
              fontFamily: 'Cairo', fontSize: 9, color: Colors.grey[400]),
        ),
      ],
    );
  }
}

// ══════════════════════════════════════════
// ورقة تفاصيل التاجر الكاملة
// ══════════════════════════════════════════

class _MerchantDetailsSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> merchant;
  final VoidCallback onRefresh;

  const _MerchantDetailsSheet({
    required this.merchant,
    required this.onRefresh,
  });

  @override
  ConsumerState<_MerchantDetailsSheet> createState() =>
      _MerchantDetailsSheetState();
}

class _MerchantDetailsSheetState extends ConsumerState<_MerchantDetailsSheet> {
  bool _isSendingNotif = false;
  bool _isBanning = false;
  bool _isChangingRole = false;
  late Future<List<Map<String, dynamic>>> _merchantOrdersFuture;

  @override
  void initState() {
    super.initState();
    _merchantOrdersFuture = ref
        .read(adminServiceProvider)
        .getMerchantOrders(widget.merchant['id'].toString());
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.merchant;
    final name = m['full_name'] ?? '';
    final store = m['store_name'] as String? ?? '';
    final phone =
        (m['phone_number'] as String? ?? '').replaceFirst('+967', '0');
    final isActive = m['is_active'] as bool? ?? false;
    final isBanned = m['is_banned'] as bool? ?? false;
    final lat = (m['latitude'] as num?)?.toDouble();
    final lng = (m['longitude'] as num?)?.toDouble();

    final rawCreatedAt = m['created_at'];
    final createdAt = rawCreatedAt is Timestamp
        ? rawCreatedAt.toDate()
        : DateTime.tryParse(rawCreatedAt?.toString() ?? '');

    final statsAsync = ref.watch(_merchantStatsProvider(m['id'].toString()));

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, controller) => Container(
        decoration: BoxDecoration(
          color: context.bgPage,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            // ── المقبض ──
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 0),
              decoration: BoxDecoration(
                color: context.borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            Expanded(
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  // ── بطاقة هوية التاجر ──
                  _buildIdentityCard(name, store, phone, isActive, isBanned,
                      lat, lng, createdAt),

                  if ((m['role']?.toString() ?? 'merchant') == 'merchant') ...[
                    const SizedBox(height: 12),
                    _buildCreditLimitCard(),
                  ],

                  const SizedBox(height: 12),

                  // ── بطاقة الإحصائيات ──
                  statsAsync.when(
                    loading: () => const _LoadingCard(),
                    error: (_, __) => const SizedBox.shrink(),
                    data: (stats) => _buildStatsCard(stats),
                  ),

                  const SizedBox(height: 12),

                  // ── آخر الطلبات ──
                  _buildOrdersSection(),

                  const SizedBox(height: 12),

                  // ── أزرار الإجراءات ──
                  _buildActions(isBanned, isActive),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // بطاقة هوية التاجر
  Widget _buildIdentityCard(
    String name,
    String store,
    String phone,
    bool isActive,
    bool isBanned,
    double? lat,
    double? lng,
    DateTime? createdAt,
  ) {
    final statusColor = isBanned
        ? Colors.red
        : isActive
            ? AppColors.primary
            : Colors.orange;
    final statusLabel = isBanned
        ? 'محظور'
        : isActive
            ? 'مفعّل'
            : 'معطّل';
    final role = widget.merchant['role']?.toString() ?? 'merchant';
    final roleIcon = switch (role) {
      'driver' => Icons.local_shipping_rounded,
      'admin' || 'super_admin' => Icons.admin_panel_settings_rounded,
      _ => Icons.store_rounded,
    };

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
              color: context.shadowColor,
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(roleIcon, color: statusColor, size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      store.isNotEmpty ? store : name,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                    if (store.isNotEmpty)
                      Text(name,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: context.textSecondary)),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: context.borderColor),
          const SizedBox(height: 14),

          // التفاصيل + أزرار التواصل المباشر
          Row(
            children: [
              Expanded(
                child: _InfoRow(
                  icon: Icons.phone_rounded,
                  label: 'رقم الهاتف',
                  value: phone.isNotEmpty ? phone : '—',
                ),
              ),
              if (phone.isNotEmpty) ...[
                IconButton(
                  tooltip: 'اتصال',
                  icon: const Icon(Icons.call_rounded,
                      color: AppColors.primary, size: 20),
                  onPressed: () => AdminContactActions.call(context, phone),
                ),
                IconButton(
                  tooltip: 'واتساب',
                  icon: const Icon(Icons.chat_rounded,
                      color: Color(0xFF16A34A), size: 20),
                  onPressed: () => AdminContactActions.whatsApp(
                    context,
                    phone,
                    message: 'السلام عليكم، إدارة تطبيق وصًال',
                  ),
                ),
                IconButton(
                  tooltip: 'نسخ',
                  icon: Icon(Icons.copy_rounded,
                      color: context.textSecondary, size: 18),
                  onPressed: () => AdminContactActions.copy(context, phone),
                ),
              ],
            ],
          ),
          if (lat != null && lng != null) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => _showMapSheet(context, lat, lng, name),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_rounded,
                        color: AppColors.primary, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('الموقع الجغرافي',
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 10,
                                  color: context.textSecondary)),
                          Text(
                            '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                            style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text('🗺️ عرض',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: Colors.white,
                              fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (createdAt != null) ...[
            const SizedBox(height: 10),
            _InfoRow(
              icon: Icons.calendar_today_rounded,
              label: 'تاريخ التسجيل',
              value: '${createdAt.day}/${createdAt.month}/${createdAt.year}',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCreditLimitCard() {
    final allowCredit = widget.merchant['allow_credit'] == true;
    final limit = (widget.merchant['credit_limit'] as num?)?.toDouble() ?? 0.0;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (allowCredit ? const Color(0xFF0284C7) : Colors.grey)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.credit_score_rounded,
              color: allowCredit ? const Color(0xFF0284C7) : context.textHint,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'صلاحية الدفع الآجل وسقف الدين',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
                Text(
                  allowCredit
                      ? 'مفعّل • الحد الأقصى: ${limit.toStringAsFixed(0)} ر.ي'
                      : 'مغلق (الدفع النقدي / التحويل فقط)',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: allowCredit
                        ? const Color(0xFF0284C7)
                        : context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _showCreditLimitDialog(allowCredit, limit),
            child: const Text('تعديل',
                style: TextStyle(
                    fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Future<void> _showCreditLimitDialog(
      bool currentAllow, double currentLimit) async {
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CreditLimitDialog(
        initialAllow: currentAllow,
        initialLimit: currentLimit,
      ),
    );
    if (res == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final newAllow = res['allow'] as bool;
    final newLimit = res['limit'] as double;
    try {
      await ref.read(adminServiceProvider).setMerchantCreditLimit(
            widget.merchant['id'].toString(),
            allowCredit: newAllow,
            creditLimit: newLimit,
          );
      if (mounted) {
        setState(() {
          widget.merchant['allow_credit'] = newAllow;
          widget.merchant['credit_limit'] = newLimit;
        });
        widget.onRefresh();
        _showSnackSafe(messenger, '✅ تم تحديث سقف الآجل بنجاح',
            AppColors.primary);
      }
    } catch (e) {
      if (mounted) {
        _showSnackSafe(messenger, '❌ $e', Colors.red);
      }
    }
  }

// بطاقة الإحصائيات
  Widget _buildStatsCard(Map<String, dynamic> stats) {
    final revenue = (stats['total_revenue'] as num?)?.toDouble() ?? 0.0;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
              color: context.shadowColor,
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'إحصائيات التاجر',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: context.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _BigStatCard(
                  icon: Icons.receipt_long_rounded,
                  label: 'إجمالي الطلبات',
                  value: '${stats['total_orders']}',
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _BigStatCard(
                  icon: Icons.check_circle_rounded,
                  label: 'طلبات مُسلَّمة',
                  value: '${stats['delivered_orders']}',
                  color: const Color(0xFF1565C0),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _BigStatCard(
                  icon: Icons.cancel_rounded,
                  label: 'طلبات ملغاة',
                  value: '${stats['cancelled_orders']}',
                  color: Colors.orange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // إجمالي الإيراد
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.primary.withValues(alpha: 0.08),
                  AppColors.primary.withValues(alpha: 0.03),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border:
                  Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
            ),
            child: Row(
              children: [
                const Icon(Icons.monetization_on_rounded,
                    color: AppColors.primary, size: 28),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إجمالي الإيراد من هذا التاجر',
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: Colors.grey[600]),
                    ),
                    Text(
                      '${revenue.toStringAsFixed(2)} ر.ي',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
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

  // آخر الطلبات
  Widget _buildOrdersSection() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
              color: context.shadowColor,
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'آخر الطلبات',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: context.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _merchantOrdersFuture,
            builder: (_, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(
                        color: AppColors.primary, strokeWidth: 2),
                  ),
                );
              }
              final orders = snap.data ?? [];
              if (orders.isEmpty) {
                return Text('لا توجد طلبات بعد',
                    style: TextStyle(
                        fontFamily: 'Cairo', color: context.textHint));
              }
              return Column(
                children: orders
                    .map((o) => _OrderRow(
                          order: o,
                          onTap: () async {
                            final orderId = o['id']?.toString() ?? '';
                            if (orderId.isEmpty) return;
                            final full = await ref
                                .read(adminServiceProvider)
                                .getOrderById(orderId);
                            if (!mounted || full == null) return;
                            await showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => OrderDetailSheet(
                                order: full,
                                onStatusChanged: () {
                                  setState(() {
                                    _merchantOrdersFuture = ref
                                        .read(adminServiceProvider)
                                        .getMerchantOrders(
                                            widget.merchant['id'].toString());
                                  });
                                },
                              ),
                            );
                          },
                        ))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  // أزرار الإجراءات
  Widget _buildActions(bool isBanned, bool isActive) {
    final currentRole = widget.merchant['role'] as String? ?? 'merchant';

    return Column(
      children: [
        // زر إرسال إشعار
        _ActionButton(
          icon: Icons.notifications_active_rounded,
          label: 'إرسال إشعار خاص',
          color: const Color(0xFF1565C0),
          isLoading: _isSendingNotif,
          onTap: () => _showSendNotificationDialog(),
        ),
        const SizedBox(height: 10),

        // ── زر تغيير الدور ──
        _ActionButton(
          icon: Icons.manage_accounts_rounded,
          label: _roleLabel(currentRole),
          color: const Color(0xFF6A1B9A),
          isLoading: _isChangingRole,
          onTap: () => _showRoleDialog(currentRole),
        ),
        const SizedBox(height: 10),

        // زر تفعيل/تعطيل
        if (!isBanned)
          _ActionButton(
            icon: isActive
                ? Icons.pause_circle_outline_rounded
                : Icons.play_circle_outline_rounded,
            label: isActive ? 'تعطيل الحساب' : 'تفعيل الحساب',
            color: isActive ? Colors.orange : AppColors.primary,
            onTap: () => _toggleStatus(isActive),
          ),

        if (!isBanned) const SizedBox(height: 10),

        // زر الحظر / رفع الحظر
        _ActionButton(
          icon: isBanned ? Icons.lock_open_rounded : Icons.block_rounded,
          label: isBanned ? 'رفع الحظر عن التاجر' : 'حظر التاجر نهائياً',
          color: isBanned ? AppColors.primary : Colors.red,
          isLoading: _isBanning,
          onTap: () => isBanned ? _confirmUnban() : _confirmBan(),
        ),
      ],
    );
  }

  // ── تسمية الدور الحالي ──
  String _roleLabel(String role) => switch (role) {
        'driver' => '🚚 الدور الحالي: سائق — تغيير',
        'accountant' => '💼 الدور الحالي: محاسب مالي — تغيير',
        'admin' => '👑 الدور الحالي: مدير — تغيير',
        'user' => '👤 الدور الحالي: مستخدم — تغيير',
        _ => '🏪 الدور الحالي: تاجر — تغيير',
      };

  // ── حوارات التأكيد ──

  void _showSendNotificationDialog() {
    showDialog(
      context: context,
      builder: (ctx) => _MerchantNotificationDialog(
        merchantName: widget.merchant['full_name'] ?? '',
        onSend: (title, body) async {
          setState(() => _isSendingNotif = true);
          final messenger = ScaffoldMessenger.of(context);
          try {
            await ref.read(adminServiceProvider).sendNotificationToMerchant(
                  merchantId: widget.merchant['id'].toString(),
                  title: title,
                  body: body,
                );
            if (mounted) {
              _showSnackSafe(
                  messenger, '✅ تم إرسال الإشعار بنجاح', AppColors.primary);
            }
          } catch (_) {
            if (mounted) {
              _showSnackSafe(messenger, '❌ فشل إرسال الإشعار', Colors.red);
            }
          } finally {
            if (mounted) setState(() => _isSendingNotif = false);
          }
        },
      ),
    );
  }

  bool _isTogglingStatus = false;

  Future<void> _toggleStatus(bool isActive) async {
    if (_isTogglingStatus) return;
    _isTogglingStatus = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminServiceProvider).toggleMerchantStatus(
            widget.merchant['id'].toString(),
            !isActive,
          );
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _showSnackSafe(
        messenger,
        isActive ? '⏸ تم تعطيل حساب التاجر' : '✅ تم تفعيل حساب التاجر',
        isActive ? Colors.orange : AppColors.primary,
      );
    } catch (_) {
      if (mounted) _showSnackSafe(messenger, '❌ فشلت العملية', Colors.red);
    } finally {
      _isTogglingStatus = false;
    }
  }

  void _confirmBan() {
    final name = widget.merchant['full_name'] ?? 'هذا التاجر';
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          '⚠️ تأكيد الحظر',
          style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: ctx.textPrimary),
          textAlign: TextAlign.right,
        ),
        content: Text(
          'هل أنت متأكد من حظر "$name" نهائياً من التطبيق؟\n\nلن يتمكن من الدخول بعد ذلك.',
          style: TextStyle(
              fontFamily: 'Cairo', fontSize: 13, color: ctx.textSecondary),
          textAlign: TextAlign.right,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('حظر نهائياً',
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        _banMerchant();
      }
    });
  }

  void _confirmUnban() {
    final name = widget.merchant['full_name'] ?? 'هذا التاجر';
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'رفع الحظر',
          style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: ctx.textPrimary),
          textAlign: TextAlign.right,
        ),
        content: Text(
          'هل تريد رفع الحظر عن "$name" وإعادة تفعيل حسابه؟',
          style: TextStyle(
              fontFamily: 'Cairo', fontSize: 13, color: ctx.textSecondary),
          textAlign: TextAlign.right,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('رفع الحظر',
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        _unbanMerchant();
      }
    });
  }

  Future<void> _banMerchant() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isBanning = true);
    try {
      await ref
          .read(adminServiceProvider)
          .banMerchant(widget.merchant['id'].toString());
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _showSnackSafe(messenger, '🚫 تم حظر التاجر نهائياً', Colors.red);
    } catch (_) {
      if (mounted) _showSnackSafe(messenger, '❌ فشلت عملية الحظر', Colors.red);
    } finally {
      if (mounted) setState(() => _isBanning = false);
    }
  }

  Future<void> _unbanMerchant() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isBanning = true);
    try {
      await ref
          .read(adminServiceProvider)
          .unbanMerchant(widget.merchant['id'].toString());
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _showSnackSafe(messenger, '✅ تم رفع الحظر عن التاجر', AppColors.primary);
    } catch (_) {
      if (mounted) _showSnackSafe(messenger, '❌ فشلت العملية', Colors.red);
    } finally {
      if (mounted) setState(() => _isBanning = false);
    }
  }

  void _showRoleDialog(String currentRole) {
    final roles = [
      {'value': 'merchant', 'label': 'تاجر 🏪', 'color': AppColors.primary},
      {'value': 'driver', 'label': 'سائق 🚚', 'color': Colors.blue},
      {
        'value': 'accountant',
        'label': 'محاسب مالي 💼',
        'color': const Color(0xFF0F766E)
      },
      {'value': 'admin', 'label': 'مدير 👑', 'color': const Color(0xFF6A1B9A)},
    ];

    showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
        decoration: BoxDecoration(
          color: ctx.bgCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: ctx.borderColor,
                  borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 18),
            Text(
              'تغيير دور المستخدم',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: ctx.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              widget.merchant['full_name'] ?? '',
              style: TextStyle(
                  fontFamily: 'Cairo', fontSize: 13, color: ctx.textSecondary),
            ),
            const SizedBox(height: 20),
            ...roles.map((r) {
              final isSelected = r['value'] == currentRole;
              final color = r['color'] as Color;
              return GestureDetector(
                onTap: isSelected
                    ? null
                    : () {
                        Navigator.pop(ctx, r['value'] as String);
                      },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? color.withValues(alpha: 0.1)
                        : ctx.bgInput,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? color : ctx.borderColor,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(r['label'] as String,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 15,
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: isSelected ? color : ctx.textPrimary)),
                      const Spacer(),
                      if (isSelected)
                        Icon(Icons.check_circle_rounded,
                            color: color, size: 20),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    ).then((newRole) {
      if (newRole != null && mounted) {
        _changeRole(newRole);
      }
    });
  }

  Future<void> _changeRole(String newRole) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isChangingRole = true);
    try {
      await ref
          .read(adminServiceProvider)
          .changeUserRole(widget.merchant['id'].toString(), newRole);

      widget.onRefresh();

      final roleAr = switch (newRole) {
        'driver' => 'سائق',
        'accountant' => 'محاسب مالي',
        'user' => 'مستخدم عادي',
        'admin' => 'مدير',
        _ => 'تاجر',
      };

      if (mounted) {
        _showSnackSafe(
            messenger, '✅ تم تغيير الدور إلى $roleAr', const Color(0xFF6A1B9A));
        widget.merchant['role'] = newRole;
        if (newRole == 'driver' || newRole == 'accountant') {
          widget.merchant['is_active'] = true;
          widget.merchant['is_banned'] = false;
        }
        setState(() {});
      }
    } catch (_) {
      if (mounted) _showSnackSafe(messenger, '❌ فشل تغيير الدور', Colors.red);
    } finally {
      if (mounted) setState(() => _isChangingRole = false);
    }
  }

  void _showSnackSafe(
      ScaffoldMessengerState messenger, String msg, Color color) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(msg,
            style: const TextStyle(fontFamily: 'Cairo', color: Colors.white)),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void _showMapSheet(
    BuildContext context,
    double lat,
    double lng,
    String name,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => _MerchantMapSheet(
        lat: lat,
        lng: lng,
        merchantName: name,
      ),
    );
  }
}
// ══════════════════════════════════════════
// Widgets مساعدة
// ══════════════════════════════════════════

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(
            '$label: ',
            style: TextStyle(
                fontFamily: 'Cairo', fontSize: 13, color: Colors.grey[500]),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: context.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BigStatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _BigStatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          Text(
            label,
            style: TextStyle(
                fontFamily: 'Cairo', fontSize: 10, color: Colors.grey[500]),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  final Map<String, dynamic> order;
  final VoidCallback? onTap;
  const _OrderRow({required this.order, this.onTap});

  String _statusLabel(String s) => switch (s) {
        'pending' => 'معلق',
        'confirmed' || 'accepted' => 'مقبول',
        'preparing' => 'قيد التحضير',
        'shipped' || 'on_the_way' => 'في الطريق',
        'delivered' => 'مُسلَّم',
        'cancelled' => 'ملغي',
        'rejected' => 'مرفوض',
        'returned' => 'مُرجَع',
        'return_requested' => 'طلب إرجاع',
        _ => s,
      };

  Color _statusColor(String s) => switch (s) {
        'pending' => const Color(0xFFF59E0B),
        'confirmed' || 'accepted' => const Color(0xFF3B82F6),
        'preparing' => const Color(0xFF3B82F6),
        'shipped' || 'on_the_way' => const Color(0xFF8B5CF6),
        'delivered' => AppColors.primary,
        'cancelled' || 'rejected' => const Color(0xFFEF4444),
        'returned' => const Color(0xFFEA580C),
        'return_requested' => const Color(0xFFF59E0B),
        _ => Colors.grey,
      };
  @override
  Widget build(BuildContext context) {
    final status = order['status'] as String? ?? '';
    final total = (order['total'] as num?)?.toStringAsFixed(0) ??
        (order['total_amount'] as num?)?.toStringAsFixed(0) ??
        '0';
    final orderNumber =
        (order['order_number'] ?? order['invoice_number'])?.toString() ?? '';
    final color = _statusColor(status);

    final rawDate = order['created_at'];
    final date = rawDate is Timestamp
        ? rawDate.toDate()
        : DateTime.tryParse(rawDate?.toString() ?? '');

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: context.bgInput,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.25), width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    orderNumber.isNotEmpty
                        ? '#$orderNumber • ${_statusLabel(status)}'
                        : _statusLabel(status),
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: context.textPrimary),
                  ),
                  if (date != null)
                    Text(
                      '${date.day}/${date.month}/${date.year}',
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10.5,
                          color: context.textSecondary),
                    ),
                ],
              ),
            ),
            Text(
              (order['is_returned'] == true || status == 'returned')
                  ? '-$total ر.ي'
                  : '$total ر.ي',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_left_rounded,
                  size: 16, color: context.textHint),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool isLoading;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: isLoading ? null : onTap,
        icon: isLoading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 2))
            : Icon(icon, size: 18, color: Colors.white),
        label: Text(
          label,
          style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: Colors.white),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          disabledBackgroundColor: color.withValues(alpha: 0.5),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 80,
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Center(
        child:
            CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2),
      ),
    );
  }
}

// ══════════════════════════════════════════
// شيت خريطة موقع التاجر
// ══════════════════════════════════════════
class _MerchantMapSheet extends StatelessWidget {
  final double lat;
  final double lng;
  final String merchantName;

  const _MerchantMapSheet({
    required this.lat,
    required this.lng,
    required this.merchantName,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.82,
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(28),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.storefront_rounded,
                  color: AppColors.primary,
                ),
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
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: AppMap(
              initialLocation: LatLng(lat, lng),
              defaultCenter: LatLng(lat, lng),
              initialZoom: 16,
              title: 'موقع التاجر',
              markerLabel: merchantName,
              allowPick: false,
              showSearch: false,
              showCurrentLocation: true,
              style: AppMapStyle.terrain,
            ),
          ),
        ],
      ),
    );
  }
}

class _CreditLimitDialog extends StatefulWidget {
  final bool initialAllow;
  final double initialLimit;
  const _CreditLimitDialog({
    required this.initialAllow,
    required this.initialLimit,
  });

  @override
  State<_CreditLimitDialog> createState() => _CreditLimitDialogState();
}

class _CreditLimitDialogState extends State<_CreditLimitDialog> {
  late bool _allow;
  late final TextEditingController _limitCtrl;

  @override
  void initState() {
    super.initState();
    _allow = widget.initialAllow;
    _limitCtrl = TextEditingController(
      text: widget.initialLimit > 0
          ? widget.initialLimit.toStringAsFixed(0)
          : '',
    );
  }

  @override
  void dispose() {
    _limitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'سقف الدفع الآجل للتاجر',
        style: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w800,
          fontSize: 16,
          color: context.textPrimary,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'السماح بالطلب الآجل',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: context.textPrimary,
              ),
            ),
            value: _allow,
            activeThumbColor: AppColors.primary,
            onChanged: (v) => setState(() => _allow = v),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _limitCtrl,
            enabled: _allow,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
            decoration: InputDecoration(
              labelText: 'الحد الأقصى للدين (ر.ي)',
              hintText: 'مثال: 500000',
              labelStyle: TextStyle(
                  fontFamily: 'Cairo', color: context.textSecondary),
              filled: true,
              fillColor: context.bgInput,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: context.borderColor),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('إلغاء',
              style: TextStyle(
                  fontFamily: 'Cairo', color: context.textSecondary)),
        ),
        ElevatedButton(
          onPressed: () {
            final parsed =
                double.tryParse(_limitCtrl.text.trim().replaceAll(',', '')) ??
                    0.0;
            Navigator.pop(context, {
              'allow': _allow,
              'limit': _allow ? parsed.clamp(0.0, 999999999.0) : 0.0,
            });
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: const Text('حفظ',
              style: TextStyle(
                  fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _MerchantNotificationDialog extends StatefulWidget {
  final String merchantName;
  final Future<void> Function(String title, String body) onSend;

  const _MerchantNotificationDialog({
    required this.merchantName,
    required this.onSend,
  });

  @override
  State<_MerchantNotificationDialog> createState() =>
      _MerchantNotificationDialogState();
}

class _MerchantNotificationDialogState
    extends State<_MerchantNotificationDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _bodyCtrl;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController();
    _bodyCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'إرسال إشعار للتاجر',
        style: TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w800,
            fontSize: 16,
            color: context.textPrimary),
        textAlign: TextAlign.right,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _titleCtrl,
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(
              hintText: 'عنوان الإشعار',
              hintStyle:
                  TextStyle(fontFamily: 'Cairo', color: context.textHint),
              filled: true,
              fillColor: context.bgInput,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.borderColor)),
            ),
            style: TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _bodyCtrl,
            textDirection: TextDirection.rtl,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'نص الرسالة',
              hintStyle:
                  TextStyle(fontFamily: 'Cairo', color: context.textHint),
              filled: true,
              fillColor: context.bgInput,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.borderColor)),
            ),
            style: TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('إلغاء',
              style:
                  TextStyle(fontFamily: 'Cairo', color: context.textSecondary)),
        ),
        ElevatedButton(
          onPressed: () {
            final title = _titleCtrl.text.trim();
            final body = _bodyCtrl.text.trim();
            if (title.isEmpty || body.isEmpty) return;
            Navigator.pop(context);
            widget.onSend(title, body);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1565C0),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: const Text('إرسال',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
        ),
      ],
    );
  }
}
