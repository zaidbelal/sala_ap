import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_radius.dart';
import '../../../../../core/constants/app_text_styles.dart';
import '../../../../../core/constants/app_adaptive_colors.dart';
import '../../../../../core/services/catalog_service.dart';
import '../../../../../core/services/realtime_hub.dart';
import '../../../categories/services/categories_service.dart';
import '../../../categories/widgets/category_card.dart';
import '../../../cart/providers/cart_provider.dart';
import '../../../cart/screens/cart_screen.dart';
import '../../widgets/merchant_search_bar.dart';
import '../../../widgets/search_results_view.dart';
import '../../../notifications/notifications_screen.dart';
import '../../../barcode/barcode_scanner_screen.dart';
import '../../../../../core/models/product_unit.dart';
import '../../../products/services/products_service.dart';
import '../../../products/screens/products_screen.dart';
import '../../../products/widgets/product_details_sheet.dart';
import '../../../ledger/screens/ledger_home_screen.dart';

final _searchQueryProvider = StateProvider.autoDispose<String>((ref) => '');

class HomeTab extends ConsumerStatefulWidget {
  const HomeTab({super.key});

  @override
  ConsumerState<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends ConsumerState<HomeTab> {
  final _searchController = TextEditingController();
  bool _isSearching = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

// ══ تحديث الصفحة عند السحب أو الضغط على رسالة الإنترنت ══
  Future<void> _handleRefresh() async {
    ref.invalidate(categoriesProvider);
    try {
      await ref.read(categoriesProvider.notifier).refresh();
    } catch (_) {}
  }

  void _onSearchChanged(String value) {
    setState(() => _isSearching = value.isNotEmpty);
    ref.read(_searchQueryProvider.notifier).state = value;
  }

  void _clearAndExit() {
    _searchController.clear();
    ref.read(_searchQueryProvider.notifier).state = '';
    setState(() => _isSearching = false);
    FocusScope.of(context).unfocus();
  }

  void _openCart() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CartScreen()),
    );
  }

  void _openNotifications() {
    Navigator.of(context)
        .push(
          MaterialPageRoute(builder: (_) => const NotificationsScreen()),
        )
        .then((_) {}); // unreadCountProvider يتحدث تلقائياً
  }

  @override
  Widget build(BuildContext context) {
    final searchQuery = ref.watch(_searchQueryProvider);
    final categoriesAsyncRaw = ref.watch(categoriesProvider);
    final categoriesAsync = categoriesAsyncRaw.whenData((list) =>
        list.map((m) => CategoryModel.fromMap(m)).toList()
          ..sort((a, b) => (a.sortOrder ?? 999).compareTo(b.sortOrder ?? 999)));
    final unreadCount = ref.watch(unreadCountProvider);

    return PopScope(
      canPop: !_isSearching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSearching) {
          _clearAndExit();
        }
      },
      child: Scaffold(
        backgroundColor: context.bgPage,
        body: SafeArea(
          child: Stack(
            children: [
              RefreshIndicator(
                onRefresh: _handleRefresh,
                color: const Color(0xFF2ECC71),
                backgroundColor: context.bgHeader,
                strokeWidth: 2.5,
                displacement: 60,
                child: CustomScrollView(
                  slivers: [
                    // ══ Header ══
                    SliverToBoxAdapter(
                      child: RepaintBoundary(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                          child: Row(
                            children: [
                              // ── الترحيب ──
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'مرحباً 👋',
                                      style:
                                          AppTextStyles.headlineMedium.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: context.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      'ماذا تريد اليوم؟',
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        color: Colors.grey[500],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // ── زر الإشعارات ──
                              GestureDetector(
                                onTap: _openNotifications,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: context.bgCard,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.07),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        unreadCount > 0
                                            ? Icons.notifications_rounded
                                            : Icons.notifications_outlined,
                                        color: unreadCount > 0
                                            ? AppColors.primary
                                            : Colors.grey[400],
                                        size: 22,
                                      ),
                                    ),
                                    if (unreadCount > 0)
                                      Positioned(
                                        top: -3,
                                        left: -3,
                                        child: AnimatedSwitcher(
                                          duration:
                                              const Duration(milliseconds: 300),
                                          transitionBuilder: (child, anim) =>
                                              ScaleTransition(
                                                  scale: anim, child: child),
                                          child: Container(
                                            key: ValueKey(unreadCount),
                                            padding: const EdgeInsets.all(4),
                                            decoration: const BoxDecoration(
                                              color: Colors.red,
                                              shape: BoxShape.circle,
                                            ),
                                            constraints: const BoxConstraints(
                                                minWidth: 18, minHeight: 18),
                                            child: Text(
                                              unreadCount > 99
                                                  ? '99+'
                                                  : '$unreadCount',
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 9,
                                                fontWeight: FontWeight.w800,
                                                fontFamily: 'Cairo',
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),

                              const SizedBox(width: 10),

                              // ── زر السلة ──
                              // 🚀 Consumer معزول للسلة فقط
                              Consumer(
                                builder: (_, ref, __) {
                                  final cartCount =
                                      ref.watch(cartCountProvider);
                                  return GestureDetector(
                                    onTap: _openCart,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: context.bgCard,
                                            shape: BoxShape.circle,
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black
                                                    .withValues(alpha: 0.07),
                                                blurRadius: 10,
                                                offset: const Offset(0, 3),
                                              ),
                                            ],
                                          ),
                                          child: const Icon(
                                            Icons.shopping_cart_rounded,
                                            color: AppColors.primary,
                                            size: 22,
                                          ),
                                        ),
                                        if (cartCount > 0)
                                          Positioned(
                                            top: -3,
                                            left: -3,
                                            child: AnimatedSwitcher(
                                              duration: const Duration(
                                                  milliseconds: 300),
                                              transitionBuilder:
                                                  (child, anim) =>
                                                      ScaleTransition(
                                                          scale: anim,
                                                          child: child),
                                              child: Container(
                                                key: ValueKey(cartCount),
                                                padding:
                                                    const EdgeInsets.all(4),
                                                decoration: const BoxDecoration(
                                                  color: Colors.red,
                                                  shape: BoxShape.circle,
                                                ),
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 18,
                                                        minHeight: 18),
                                                child: Text(
                                                  '$cartCount',
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                    fontFamily: 'Cairo',
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox.shrink()),
                    // ══ خانة البحث مع زر مسح الباركود ══
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                        child: MerchantSearchBar(
                          controller: _searchController,
                          onChanged: _onSearchChanged,
                          onClearAndExit: _clearAndExit,
                          onScanBarcode: () async {
                            HapticFeedback.mediumImpact();
                            final matchedProductMap =
                                await Navigator.push<Map<String, dynamic>>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const BarcodeScannerScreen(
                                    findProductMode: true),
                              ),
                            );
                            if (matchedProductMap != null && context.mounted) {
                              final productModel =
                                  ProductModel.fromMap(matchedProductMap);
                              final scannedCode =
                                  matchedProductMap['_scanned_barcode']
                                      ?.toString()
                                      .trim();
                              ProductVariant? matchedVariant;
                              ProductUnit? matchedUnit;
                              if (scannedCode != null &&
                                  scannedCode.isNotEmpty) {
                                final scannedVars =
                                    BarcodeTools.variants(scannedCode).toSet();
                                bool matchesCode(String? code) {
                                  final c = code?.trim() ?? '';
                                  if (c.isEmpty) return false;
                                  return BarcodeTools.variants(c)
                                      .any(scannedVars.contains);
                                }

                                if (productModel.hasVariants) {
                                  for (final v
                                      in productModel.allVariantsWithBase) {
                                    if (matchesCode(v.barcode)) {
                                      matchedVariant = v;
                                      break;
                                    }
                                    final uMatch = v.units
                                        .where((u) => matchesCode(u.barcode))
                                        .firstOrNull;
                                    if (uMatch != null) {
                                      matchedVariant = v;
                                      matchedUnit = uMatch;
                                      break;
                                    }
                                  }
                                }
                                matchedUnit ??= productModel.units
                                    .where((u) => matchesCode(u.barcode))
                                    .firstOrNull;
                              }
                              showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (_) => ProductDetailsSheet(
                                  product: productModel,
                                  initialVariant: matchedVariant,
                                  initialUnit: matchedUnit,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                    // ══ بانر الإشعارات إذا وُجدت ══
                    if (unreadCount > 0 && !_isSearching)
                      SliverToBoxAdapter(
                        child: GestureDetector(
                          onTap: _openNotifications,
                          child: Container(
                            margin: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color:
                                      AppColors.primary.withValues(alpha: 0.2)),
                            ),
                            child: Row(children: [
                              const Icon(Icons.notifications_active_rounded,
                                  size: 18, color: AppColors.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'لديك $unreadCount إشعار جديد',
                                  style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary),
                                ),
                              ),
                              const Icon(Icons.arrow_forward_ios_rounded,
                                  size: 13, color: AppColors.primary),
                            ]),
                          ),
                        ),
                      ),
// ══ نتائج البحث أو الأصناف ══
                    if (_isSearching)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                          child: SearchResultsView(query: searchQuery),
                        ),
                      )
                    else ...[
                      // ══ كارت دفتر الديون وسجل الحسابات ══
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                HapticFeedback.mediumImpact();
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const LedgerHomeScreen()),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF1E3C72), Color(0xFF2A5298)],
                                    begin: Alignment.topRight,
                                    end: Alignment.bottomLeft,
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF1E3C72).withValues(alpha: 0.25),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.15),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.menu_book_rounded,
                                        color: Colors.white,
                                        size: 26,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    const Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'دفتر الديون وسجل الزبائن 📒',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                              color: Colors.white,
                                            ),
                                          ),
                                          SizedBox(height: 2),
                                          Text(
                                            'تسجيل بالباركود والحبة • سداد كاش • كشف PDF',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 11,
                                              color: Colors.white70,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.arrow_forward_ios_rounded,
                                      color: Colors.white70,
                                      size: 14,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // عنوان الأصناف
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                          child: Row(
                            children: [
                              Container(
                                width: 4,
                                height: 20,
                                decoration: const BoxDecoration(
                                  gradient: AppColors.primaryGradient,
                                  borderRadius: AppRadius.circleAll,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'الأصناف',
                                style: AppTextStyles.titleLarge.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: context.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              categoriesAsync.when(
                                data: (cats) => Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary
                                        .withValues(alpha: 0.1),
                                    borderRadius: AppRadius.circleAll,
                                  ),
                                  child: Text(
                                    '${cats.length} صنف',
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                loading: () => const SizedBox.shrink(),
                                error: (_, __) => const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // شبكة الأصناف
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: categoriesAsync.when(
                          loading: () => const SliverToBoxAdapter(
                            child: _CategoriesSkeleton(),
                          ),
                          error: (_, __) => SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 40),
                              child: Center(
                                child: Column(
                                  children: [
                                    Icon(Icons.wifi_off_rounded,
                                        size: 44, color: context.iconSecondary),
                                    const SizedBox(height: 10),
                                    Text(
                                      'تعذّر تحميل الأصناف',
                                      style: AppTextStyles.bodyMedium.copyWith(
                                          color: context.textSecondary),
                                    ),
                                    const SizedBox(height: 10),
                                    TextButton.icon(
                                      onPressed: () =>
                                          ref.invalidate(categoriesProvider),
                                      icon: const Icon(Icons.refresh_rounded,
                                          size: 18),
                                      label: const Text('إعادة المحاولة',
                                          style:
                                              TextStyle(fontFamily: 'Cairo')),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          data: (categories) {
                            if (categories.isEmpty) {
                              return SliverToBoxAdapter(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 60),
                                  child: Column(
                                    children: [
                                      Icon(Icons.category_outlined,
                                          size: 64, color: Colors.grey[300]),
                                      const SizedBox(height: 12),
                                      Text(
                                        'لا توجد أصناف بعد',
                                        style: AppTextStyles.bodyMedium
                                            .copyWith(color: Colors.grey[400]),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }
                            return SliverGrid(
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final cat = categories[index];
                                  return CategoryCard(
                                    category: cat,
                                    onTap: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => ProductsScreen(
                                            categoryId: cat.id,
                                            categoryName: cat.name,
                                          ),
                                        ),
                                      );
                                    },
                                  );
                                },
                                childCount: categories.length,
                              ),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: 0.85,
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    const SliverToBoxAdapter(child: SizedBox(height: 100)),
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

// ══════════════════════════════════════════
// Skeleton تحميل الأصناف
// ══════════════════════════════════════════
class _CategoriesSkeleton extends StatefulWidget {
  const _CategoriesSkeleton();

  @override
  State<_CategoriesSkeleton> createState() => _CategoriesSkeletonState();
}

class _CategoriesSkeletonState extends State<_CategoriesSkeleton>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.85,
      ),
      itemCount: 9,
      itemBuilder: (_, __) => FadeTransition(
        opacity: Tween<double>(begin: 0.4, end: 1.0).animate(_c),
        child: Container(
          decoration: BoxDecoration(
            color: context.bgInput,
            borderRadius: AppRadius.lgAll,
          ),
        ),
      ),
    );
  }
}
