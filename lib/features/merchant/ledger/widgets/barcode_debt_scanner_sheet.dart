import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_adaptive_colors.dart';
import '../../../../core/services/local_storage.dart';
import '../../../../core/utils/arabic_normalizer.dart';
import '../../products/services/products_service.dart';
import '../../barcode/barcode_scanner_screen.dart';
import '../models/ledger_item.dart';
import '../services/ledger_service.dart';

/// ═══════════════════════════════════════════════════════════════════
/// ماسح باركود الدفتر الذكي — تجربة POS سوبرماركت احترافية متكاملة
/// ═══════════════════════════════════════════════════════════════════
class BarcodeDebtScannerSheet extends StatefulWidget {
  final Function(LedgerItem item) onItemAdded;
  final int initialItemsCount;
  final double initialItemsTotal;

  const BarcodeDebtScannerSheet({
    super.key,
    required this.onItemAdded,
    this.initialItemsCount = 0,
    this.initialItemsTotal = 0.0,
  });

  static Future<void> show(
    BuildContext context, {
    required Function(LedgerItem item) onItemAdded,
    int initialItemsCount = 0,
    double initialItemsTotal = 0.0,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      backgroundColor: Colors.black,
      builder: (_) => BarcodeDebtScannerSheet(
        onItemAdded: onItemAdded,
        initialItemsCount: initialItemsCount,
        initialItemsTotal: initialItemsTotal,
      ),
    );
  }

  @override
  State<BarcodeDebtScannerSheet> createState() => _BarcodeDebtScannerSheetState();
}

class _BarcodeDebtScannerSheetState extends State<BarcodeDebtScannerSheet>
    with SingleTickerProviderStateMixin {
  late final MobileScannerController _scannerController;
  late final AnimationController _laserAnimController;
  late final Animation<double> _laserAnimation;

  bool _isTorchOn = false;
  bool _isFrontCamera = false;
  bool _isProcessing = false;
  bool _isScanningPaused = false;

  // إحصائيات الجلسة الحالية
  int _sessionItemsCount = 0;
  double _sessionItemsTotal = 0.0;
  String? _floatingToastMessage;
  Timer? _floatingToastTimer;

  // حالة المنتج المفحوص حالياً
  ProductModel? _matchedProduct;
  bool _isCustomProduct = false;
  bool _isSavedMerchantProduct = false;
  String? _scannedBarcode;
  bool _isFirstTimePrice = true;
  double _storedRetailPrice = 0.0;
  double _unitPrice = 0.0;
  double _quantity = 1.0;
  bool _saveForFuture = true;
  bool _isEditingPrice = false;
  bool _isEditingName = false;
  String _selectedUnitLabel = 'حبة';
  double _selectedUnitMultiplier = 1.0;
  double _pieceBasePrice = 0.0;
  double _baseWholesalePiecePrice = 0.0;

  final _priceController = TextEditingController();
  final _customNameController = TextEditingController();
  final _quantityController = TextEditingController(text: '1');

  @override
  void initState() {
    super.initState();
    _sessionItemsCount = widget.initialItemsCount;
    _sessionItemsTotal = widget.initialItemsTotal;

    _scannerController = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      facing: CameraFacing.back,
      torchEnabled: false,
    );

    _laserAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _laserAnimation = Tween<double>(begin: 0.1, end: 0.9).animate(
      CurvedAnimation(parent: _laserAnimController, curve: Curves.easeInOut),
    );

    BarcodeIndexManager.instance.ensureInitialized();
  }

  @override
  void dispose() {
    _floatingToastTimer?.cancel();
    _laserAnimController.dispose();
    _scannerController.dispose();
    _priceController.dispose();
    _customNameController.dispose();
    _quantityController.dispose();
    super.dispose();
  }

  void _showFloatingToast(String msg) {
    _floatingToastTimer?.cancel();
    setState(() => _floatingToastMessage = msg);
    _floatingToastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _floatingToastMessage = null);
    });
  }

  Barcode? _pickBestBarcode(BarcodeCapture capture) {
    final list = capture.barcodes
        .where((b) => (b.rawValue ?? '').trim().isNotEmpty)
        .toList();
    if (list.isEmpty) return null;
    if (list.length == 1) return list.first;
    final size = capture.size;
    if (size.width <= 0 || size.height <= 0) return list.first;

    double distSq(Barcode b) {
      final c = b.corners;
      if (c.isEmpty) return double.infinity;
      var sx = 0.0, sy = 0.0;
      for (final p in c) {
        sx += p.dx;
        sy += p.dy;
      }
      final cx = sx / c.length / size.width - 0.5;
      final cy = sy / c.length / size.height - 0.5;
      return cx * cx + cy * cy;
    }

    list.sort((a, b) => distSq(a).compareTo(distSq(b)));
    return list.first;
  }

  /// 🔊 معالجة اكتشاف الباركود اللحظية مع الصوت الموحد والتسعير الذكي
  Future<void> _handleBarcodeDetected(BarcodeCapture capture) async {
    if (_isProcessing || _isScanningPaused || _matchedProduct != null || _scannedBarcode != null) {
      return;
    }

    final rawBarcode = _pickBestBarcode(capture)?.rawValue?.trim();
    if (rawBarcode == null || rawBarcode.isEmpty) return;

    final cleanCode = BarcodeScannerScreen.cleanBarcode(rawBarcode);
    if (cleanCode.isEmpty) return;

    setState(() {
      _isProcessing = true;
      _isScanningPaused = true;
    });

    SupermarketSoundHelper.playSupermarketBeep();
    HapticFeedback.mediumImpact();

    final merchantId = AppStorage.userId ?? '';

    // 1. البحث الشامل في الكتالوج (الفهرس الموحد 0ms + كاش الرام + فايرستور السحابي)
    final product = await LedgerService.findProductByBarcodeAsync(cleanCode);

    if (product != null) {
      final capacity = (product.itemsPerCarton != null && product.itemsPerCarton! > 0)
          ? product.itemsPerCarton!
          : 1;
      _baseWholesalePiecePrice = product.price / capacity;

      // فحص هل سُجل سعر حبة مسبقاً لهذا التاجر
      final storedPrice = await LedgerService.getStoredRetailPrice(merchantId, product.id);

      if (storedPrice != null && storedPrice > 0) {
        _isFirstTimePrice = false;
        _storedRetailPrice = storedPrice;
        _unitPrice = storedPrice;
        _isEditingPrice = false;
      } else {
        _isFirstTimePrice = true;
        _storedRetailPrice = 0.0;
        _unitPrice = LedgerService.calculateDefaultPiecePrice(product);
        _isEditingPrice = true;
      }

      _matchedProduct = product;
      _isCustomProduct = false;
      _isSavedMerchantProduct = false;
      _scannedBarcode = cleanCode;
      _selectedUnitLabel = 'حبة';
      _selectedUnitMultiplier = 1.0;
      _pieceBasePrice = _unitPrice;
      _priceController.text = _unitPrice.toStringAsFixed(0);
      _quantity = 1.0;
      _quantityController.text = '1';
      _isEditingName = false;
    } else {
      // 2. صنف غير مسجل في الكتالوج العام — فحص دفتر وأصناف التاجر المحفوظة مسبقاً
      final customData = await LedgerService.getCustomProduct(merchantId, cleanCode);

      if (customData != null) {
        // ✅ تم التعرف المباشر على صنف سبق للتاجر تسميته وتسعيره!
        final savedName = customData['name']?.toString() ?? '';
        final savedPrice = (customData['price'] as num?)?.toDouble() ?? 0.0;

        _matchedProduct = null;
        _isCustomProduct = true;
        _isSavedMerchantProduct = true;
        _scannedBarcode = cleanCode;
        _customNameController.text = savedName;
        _storedRetailPrice = savedPrice;
        _unitPrice = savedPrice;
        _pieceBasePrice = savedPrice;
        _selectedUnitMultiplier = 1.0;
        _priceController.text = savedPrice.toStringAsFixed(0);
        _isFirstTimePrice = false;
        _isEditingPrice = false;
        _isEditingName = false;
        _baseWholesalePiecePrice = 0.0;
        _selectedUnitLabel = 'حبة';
        _quantity = 1.0;
        _quantityController.text = '1';
      } else {
        // ✨ صنف جديد تماماً لم يسبق تسجيله — يتيح للتاجر كتابة الاسم وتحديد السعر
        _matchedProduct = null;
        _isCustomProduct = true;
        _isSavedMerchantProduct = false;
        _scannedBarcode = cleanCode;
        _customNameController.clear();
        _priceController.clear();
        _storedRetailPrice = 0.0;
        _unitPrice = 0.0;
        _pieceBasePrice = 0.0;
        _selectedUnitMultiplier = 1.0;
        _isFirstTimePrice = true;
        _isEditingPrice = true;
        _isEditingName = true;
        _baseWholesalePiecePrice = 0.0;
        _selectedUnitLabel = 'حبة';
        _quantity = 1.0;
        _quantityController.text = '1';
      }
    }

    if (mounted) {
      setState(() => _isProcessing = false);
    }
  }

  /// تطبيق نسبة ربح سريعة لاقتراح السعر
  void _applyQuickMargin(double marginPercent) {
    if (_baseWholesalePiecePrice <= 0) return;
    double suggested = _baseWholesalePiecePrice * (1 + marginPercent);
    if (suggested > 100) {
      suggested = (suggested / 50).ceil() * 50.0;
    } else {
      suggested = double.parse(suggested.toStringAsFixed(0));
    }
    setState(() {
      _pieceBasePrice = suggested;
      final safeMult =
          _selectedUnitMultiplier > 0 ? _selectedUnitMultiplier : 1.0;
      _unitPrice = suggested * safeMult;
      _priceController.text = _unitPrice.toStringAsFixed(0);
    });
    HapticFeedback.selectionClick();
  }

  /// إضافة سريعة لمبلغ السعر
  void _addQuickPrice(double delta) {
    double current = double.tryParse(
            ArabicNormalizer.normalizeDigits(_priceController.text).trim()) ??
        _unitPrice;
    current += delta;
    if (current < 0) current = 0;
    setState(() {
      _unitPrice = current;
      final safeMult =
          _selectedUnitMultiplier > 0 ? _selectedUnitMultiplier : 1.0;
      _pieceBasePrice = current / safeMult;
      _priceController.text = current.toStringAsFixed(0);
    });
    HapticFeedback.selectionClick();
  }

  /// تغيير الوحدة (حبة / درزن / كرتون)
  void _selectUnit(String label, double priceMultiplier) {
    setState(() {
      if (_pieceBasePrice <= 0) {
        final typed = double.tryParse(
                ArabicNormalizer.normalizeDigits(_priceController.text).trim()) ??
            _unitPrice;
        final safeDivisor =
            _selectedUnitMultiplier > 0 ? _selectedUnitMultiplier : 1.0;
        _pieceBasePrice =
            _storedRetailPrice > 0 ? _storedRetailPrice : (typed / safeDivisor);
      }
      _selectedUnitLabel = label;
      _selectedUnitMultiplier = priceMultiplier;
      _unitPrice = _pieceBasePrice * priceMultiplier;
      _priceController.text = _unitPrice.toStringAsFixed(0);
    });
    HapticFeedback.selectionClick();
  }

  /// تغيير الكمية
  void _updateQuantity(double newQty) {
    if (newQty < 1) return;
    setState(() {
      _quantity = newQty;
      _quantityController.text = newQty.toStringAsFixed(0);
    });
    HapticFeedback.selectionClick();
  }

  /// تأكيد الصنف وإضافته إما مع المتابعة السريعة أو الإنهاء
  Future<void> _confirmAndAddItem({required bool continueScanning}) async {
    final merchantId = AppStorage.userId ?? '';
    final parsedPrice = double.tryParse(
            ArabicNormalizer.normalizeDigits(_priceController.text).trim()) ??
        _unitPrice;

    if (parsedPrice <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال سعر بيع صحيح أكبر من صفر',
              style: TextStyle(fontFamily: 'Cairo')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final name = _matchedProduct?.name ?? _customNameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى كتابة اسم الصنف أولاً ليتم حفظه والتعرف عليه',
              style: TextStyle(fontFamily: 'Cairo')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    // حفظ السعر والصنف للاستخدام المستقبلي الدائم
    if (_saveForFuture) {
      final piecePriceToSave = _selectedUnitMultiplier > 1.0
          ? (_pieceBasePrice > 0
              ? _pieceBasePrice
              : (parsedPrice / _selectedUnitMultiplier))
          : parsedPrice;
      if (_matchedProduct != null && merchantId.isNotEmpty) {
        await LedgerService.saveRetailPrice(
          merchantId: merchantId,
          productId: _matchedProduct!.id,
          price: piecePriceToSave,
        );
      } else if (_scannedBarcode != null) {
        await LedgerService.saveCustomProduct(
          merchantId: merchantId,
          barcode: _scannedBarcode!,
          name: name,
          price: piecePriceToSave,
        );
      }
    }

    final subtotal = parsedPrice * _quantity;
    final item = LedgerItem(
      productId: _matchedProduct?.id ??
          'custom_${_scannedBarcode ?? DateTime.now().millisecondsSinceEpoch}',
      name: name,
      quantity: _quantity,
      unitLabel: _selectedUnitLabel,
      unitPrice: parsedPrice,
      subtotal: subtotal,
      cartonCapacity: _matchedProduct?.itemsPerCarton ?? 1,
      barcode: _scannedBarcode,
    );

    widget.onItemAdded(item);
    HapticFeedback.lightImpact();

    _sessionItemsCount += 1;
    _sessionItemsTotal += subtotal;

    if (!continueScanning) {
      Navigator.pop(context);
      return;
    }

    // متابعة المسح المتتابع فوراً دون إغلاق الكاميرا
    final addedName = name;
    final addedQty = _quantity.toStringAsFixed(0);
    setState(() {
      _matchedProduct = null;
      _isCustomProduct = false;
      _isSavedMerchantProduct = false;
      _scannedBarcode = null;
      _priceController.clear();
      _customNameController.clear();
      _quantity = 1.0;
      _quantityController.text = '1';
      _selectedUnitLabel = 'حبة';
      _selectedUnitMultiplier = 1.0;
      _pieceBasePrice = 0.0;
      _isEditingPrice = false;
      _isEditingName = false;
      _isScanningPaused = false;
      _isProcessing = false;
    });

    _showFloatingToast('✅ أُضيف ($addedName × $addedQty) — وجّه للصنف التالي');
  }

  void _cancelCurrentProduct() {
    setState(() {
      _matchedProduct = null;
      _isCustomProduct = false;
      _isSavedMerchantProduct = false;
      _scannedBarcode = null;
      _priceController.clear();
      _customNameController.clear();
      _quantity = 1.0;
      _quantityController.text = '1';
      _selectedUnitLabel = 'حبة';
      _selectedUnitMultiplier = 1.0;
      _pieceBasePrice = 0.0;
      _isEditingPrice = false;
      _isEditingName = false;
      _isScanningPaused = false;
      _isProcessing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isProductSelected = _matchedProduct != null || _scannedBarcode != null;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final mediaQuery = MediaQuery.of(context);
            final rawBottomInset = mediaQuery.viewInsets.bottom;
            final consumedBottomPadding =
                (mediaQuery.viewPadding.bottom - rawBottomInset)
                    .clamp(0.0, mediaQuery.viewPadding.bottom);
            final bottomInset =
                (rawBottomInset - consumedBottomPadding)
                    .clamp(0.0, constraints.maxHeight);
            final availableHeight = (constraints.maxHeight - bottomInset)
                .clamp(140.0, constraints.maxHeight);
            final sheetMaxHeight = bottomInset > 0
                ? (availableHeight - 8).clamp(140.0, availableHeight)
                : constraints.maxHeight * 0.86;

            return Stack(
              children: [
                // 1. الكاميرا في الخلفية تظل نشطة ومستمرة
                Positioned.fill(
                  child: MobileScanner(
                    controller: _scannerController,
                    onDetect: _handleBarcodeDetected,
                    errorBuilder: (ctx, error, child) {
                      final isPerm = error.errorCode ==
                          MobileScannerErrorCode.permissionDenied;
                      return Container(
                        color: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.videocam_off_rounded,
                                color: Colors.redAccent,
                                size: 46,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              isPerm
                                  ? 'لم يتم منح إذن الكاميرا.\nفعّله من إعدادات الهاتف ثم أعد المحاولة.'
                                  : 'تعذّر تشغيل الكاميرا، يرجى المحاولة مرة أخرى.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                height: 1.7,
                              ),
                            ),
                            const SizedBox(height: 20),
                            ElevatedButton.icon(
                              onPressed: () => _scannerController.start(),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text(
                                'إعادة المحاولة',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF27AE60),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                // 2. إطار الاستهداف وشعاع الليزر عند عدم اختيار منتج
                if (!isProductSelected) _buildLaserScannerOverlay(context),

                // 3. مؤشر معالجة سريعة
                if (_isProcessing && !isProductSelected)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.5),
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: Color(0xFF27AE60)),
                            SizedBox(height: 12),
                            Text(
                              'جارٍ البحث والتعرف على الصنف...',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // 4. الشريط العلوي العائم (فلاش، كاميرا، إغلاق، عنوان)
                Positioned(
                  top: 12,
                  left: 16,
                  right: 16,
                  child: _buildTopControlBar(context),
                ),

                // 5. رسالة النجاح الطافية عند الإضافة المتتابعة
                if (_floatingToastMessage != null)
                  Positioned(
                    top: 76,
                    left: 20,
                    right: 20,
                    child: _buildFloatingToastBanner(),
                  ),

                // 6. شريط ملخص الجلسة السفلية (عندما لا تكون بطاقة المنتج مفتوحة)
                if (!isProductSelected)
                  Positioned(
                    bottom: 20,
                    left: 16,
                    right: 16,
                    child: _buildSessionSummaryBar(context),
                  ),

                // 7. بطاقة تفاصيل المنتج والتسعير المنسدلة الاحترافية عند التقاط الباركود
                if (isProductSelected)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: bottomInset,
                    child: _buildProductPricingBottomSheet(
                      context,
                      maxHeight: sheetMaxHeight,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// الشريط العلوي العائم
  Widget _buildTopControlBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)],
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            tooltip: 'إغلاق الماسح',
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Row(
                  children: [
                    Icon(Icons.qr_code_scanner_rounded, color: Color(0xFF27AE60), size: 16),
                    SizedBox(width: 6),
                    Text(
                      'ماسح باركود الدفتر الذكي',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                Text(
                  _matchedProduct != null
                      ? 'تم التعرف على صنف معتمد'
                      : (_isSavedMerchantProduct
                          ? 'صنف محفوظ في متجرك'
                          : 'وجّه الكاميرا نحو باركود الصنف'),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              _isTorchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
              color: _isTorchOn ? Colors.amberAccent : Colors.white70,
            ),
            onPressed: () {
              _scannerController.toggleTorch();
              setState(() => _isTorchOn = !_isTorchOn);
            },
          ),
          IconButton(
            icon: const Icon(Icons.flip_camera_ios_rounded, color: Colors.white70),
            onPressed: () {
              _scannerController.switchCamera();
              setState(() => _isFrontCamera = !_isFrontCamera);
            },
          ),
        ],
      ),
    );
  }

  /// إطار الاستهداف مع شعاع الليزر المتحرك
  Widget _buildLaserScannerOverlay(BuildContext context) {
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 275,
            height: 195,
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF27AE60), width: 2.5),
              borderRadius: BorderRadius.circular(22),
              color: Colors.black.withValues(alpha: 0.15),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF27AE60).withValues(alpha: 0.28),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
          // خط الليزر المتحرك
          AnimatedBuilder(
            animation: _laserAnimation,
            builder: (context, child) {
              return Positioned(
                top: 25 + (145 * _laserAnimation.value),
                child: Container(
                  width: 255,
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.redAccent.withValues(alpha: 0.85),
                        blurRadius: 10,
                        spreadRadius: 1.5,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  /// توست عائم يؤكد إضافة الصنف فوراً
  Widget _buildFloatingToastBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1B8E3D),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 12)],
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Colors.white, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _floatingToastMessage!,
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// شريط ملخص الجلسة السفلية المستمر
  Widget _buildSessionSummaryBar(BuildContext context) {
    if (_sessionItemsCount == 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white12),
        ),
        child: const Text(
          '💡 امسح أي صنف بالباركود وسيتم التعرف عليه أو حفظه لدفترك فوراً',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cairo', color: Colors.white70, fontSize: 12),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF27AE60), width: 1.5),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF27AE60).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.shopping_cart_rounded, color: Color(0xFF27AE60)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'الأصناف المقيدة: $_sessionItemsCount',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                Text(
                  'المجموع: ${_sessionItemsTotal.toStringAsFixed(0)} ريال',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Color(0xFF2ECC71),
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('إنهاء والعودة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF27AE60),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  /// بطاقة تحديد السعر والكمية المنسدلة الاحترافية
  Widget _buildProductPricingBottomSheet(
    BuildContext context, {
    required double maxHeight,
  }) {
    final currentParsedPrice = double.tryParse(
            ArabicNormalizer.normalizeDigits(_priceController.text).trim()) ??
        _unitPrice;
    final currentSubtotal = currentParsedPrice * _quantity;

    return Container(
      constraints: BoxConstraints(
        maxHeight: maxHeight,
      ),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 25, spreadRadius: 4),
        ],
      ),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // مقبض السحب وشارات الحالة
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.qr_code_rounded, size: 14, color: Colors.grey),
                          const SizedBox(width: 4),
                          Text(
                            _scannedBarcode ?? '',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildStatusPill(),
                  ],
                ),
                IconButton(
                  onPressed: _cancelCurrentProduct,
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'مسح غيره',
                ),
              ],
            ),

            const SizedBox(height: 12),

            // معلومات المنتج (الصورة والاسم)
            _buildProductHeaderSection(context),

            const SizedBox(height: 12),

            // شريط حالة السعر (معتمد / أول مرة / مسجل بمتجرك)
            _buildPriceStatusHeader(context),

            const SizedBox(height: 12),

            // قسم السعر وحقل الإدخال
            _buildPriceSection(context),

            const SizedBox(height: 14),

            // اختيار الوحدة (حبة / درزن / كرتون) إذا وجدت وحدات
            if (_matchedProduct != null) _buildUnitSelector(context),

            const SizedBox(height: 14),

            // تحديد الكمية (+ / - وشرائح سريعة)
            _buildQuantitySelector(context),

            const SizedBox(height: 10),

            // خيار حفظ السعر أو الصنف الدائم
            CheckboxListTile(
              value: _saveForFuture,
              onChanged: (val) => setState(() => _saveForFuture = val ?? true),
              title: Text(
                _isCustomProduct
                    ? 'حفظ هذا الصنف في متجرك ليتعرف عليه مستقبلاً ⚡'
                    : 'حفظ هذا السعر كـ سعر افتراضي للمرات القادمة',
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.w600),
              ),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
              activeColor: const Color(0xFF27AE60),
            ),

            const SizedBox(height: 8),

            // شريط الإجمالي لهذا الصنف
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF27AE60).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF27AE60).withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'الإجمالي لهذا الصنف:',
                    style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  Text(
                    '${currentSubtotal.toStringAsFixed(0)} ريال',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w900,
                      fontSize: 20,
                      color: Color(0xFF27AE60),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // أزرار الإضافة والمتابعة السريعة
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: ElevatedButton.icon(
                    onPressed: () => _confirmAndAddItem(continueScanning: true),
                    icon: const Icon(Icons.add_shopping_cart_rounded, size: 20),
                    label: const Text(
                      'إضافة ومسح التالي',
                      style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF27AE60),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    onPressed: () => _confirmAndAddItem(continueScanning: false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      side: const BorderSide(color: Color(0xFF27AE60), width: 1.5),
                    ),
                    child: const Text(
                      'إضافة وإنهاء',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF27AE60),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// شارة حالة التعرف على الصنف
  Widget _buildStatusPill() {
    if (_matchedProduct != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF27AE60).withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Row(
          children: [
            Icon(Icons.verified_rounded, size: 14, color: Color(0xFF27AE60)),
            SizedBox(width: 4),
            Text(
              'صنف معتمد',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: Color(0xFF27AE60),
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    } else if (_isSavedMerchantProduct) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.blue.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Row(
          children: [
            Icon(Icons.bolt_rounded, size: 14, color: Colors.blue),
            SizedBox(width: 4),
            Text(
              'مسجل بمتجرك',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: Colors.blue,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Row(
          children: [
            Icon(Icons.stars_rounded, size: 14, color: Colors.amber),
            SizedBox(width: 4),
            Text(
              'صنف جديد',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: Colors.amber,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }
  }

  /// قسم عرض اسم المنتج وبياناته
  Widget _buildProductHeaderSection(BuildContext context) {
    if (_matchedProduct != null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 64,
              height: 64,
              color: Colors.grey.withValues(alpha: 0.12),
              child: _matchedProduct?.imageUrl != null &&
                      _matchedProduct!.imageUrl!.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: _matchedProduct!.imageUrl!,
                      fit: BoxFit.cover,
                      placeholder: (_, __) =>
                          const Icon(Icons.inventory_2_rounded, color: Colors.grey),
                      errorWidget: (_, __, ___) =>
                          const Icon(Icons.inventory_2_rounded, color: Colors.grey),
                    )
                  : const Icon(Icons.inventory_2_rounded, size: 34, color: AppColors.primary),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _matchedProduct!.name,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (_baseWholesalePiecePrice > 0)
                  Text(
                    'تكلفة الجملة للحبة: ~${_baseWholesalePiecePrice.toStringAsFixed(0)} ريال',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      color: Colors.grey[600],
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    // إذا كان صنف مخصص (مسجل بمتجرك أو جديد)
    if (_isSavedMerchantProduct && !_isEditingName) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: Colors.blue.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.storefront_rounded, size: 30, color: Colors.blue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _customNameController.text,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_note_rounded, size: 20),
                      tooltip: 'تعديل الاسم',
                      onPressed: () => setState(() => _isEditingName = true),
                    ),
                  ],
                ),
                const Text(
                  'صنف محفوظ مسبقاً في دفتر متجرك',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
        ],
      );
    }

    // إدخال اسم صنف جديد أو تعديله
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: Colors.amber.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.drive_file_rename_outline_rounded, size: 30, color: Colors.amber),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: _customNameController,
            autofocus: true,
            style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 15),
            decoration: InputDecoration(
              labelText: 'اسم المنتج بالكامل *',
              labelStyle: const TextStyle(fontFamily: 'Cairo'),
              hintText: 'مثال: بسكويت أبو ولد أحمر / صابون لوكس',
              hintStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 13, color: Colors.grey),
              prefixIcon: const Icon(Icons.label_outline_rounded, color: Colors.amber),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Colors.amber, width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  /// شريط حالة التسعير (أول مرة أو معتمد أو مسجل)
  Widget _buildPriceStatusHeader(BuildContext context) {
    if (_isSavedMerchantProduct && !_isFirstTimePrice) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.blue.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.blue.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(Icons.bolt_rounded, color: Colors.blue, size: 18),
                const SizedBox(width: 6),
                Text(
                  'السعر المحفوظ بمتجرك: ${_storedRetailPrice.toStringAsFixed(0)} ريال',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Colors.blue,
                  ),
                ),
              ],
            ),
            InkWell(
              onTap: () => setState(() => _isEditingPrice = !_isEditingPrice),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  _isEditingPrice ? 'إلغاء التعديل' : '✏️ تغيير السعر',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: Colors.blue,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_isFirstTimePrice) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.stars_rounded, color: Colors.amber, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _isCustomProduct
                    ? '✨ صنف غير مسجل مسبقاً — حدد سعره واسمه ليحفظ لدفترك'
                    : '✨ أول مرة تمسح هذا الصنف — حدد سعر البيع للزبائن',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Colors.amber,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF27AE60).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF27AE60).withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_rounded, color: Color(0xFF27AE60), size: 18),
              const SizedBox(width: 6),
              Text(
                'السعر المعتمد: ${_storedRetailPrice.toStringAsFixed(0)} ريال',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF27AE60),
                ),
              ),
            ],
          ),
          InkWell(
            onTap: () => setState(() => _isEditingPrice = !_isEditingPrice),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                _isEditingPrice ? 'إلغاء التعديل' : '✏️ تغيير السعر',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// قسم السعر مع حقل الإدخال والشرائح السريعة
  Widget _buildPriceSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isEditingPrice || _isFirstTimePrice) ...[
          TextField(
            controller: _priceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                  RegExp(r'^[\d\u0660-\u0669\u06F0-\u06F9]+\.?[\d\u0660-\u0669\u06F0-\u06F9]{0,2}')),
            ],
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w900,
              fontSize: 20,
              color: Color(0xFF27AE60),
            ),
            decoration: InputDecoration(
              labelText: 'سعر بيع الحبة (ريال) *',
              labelStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
              prefixIcon: const Icon(Icons.sell_rounded, color: Color(0xFF27AE60)),
              suffixText: 'ريال',
              suffixStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFF27AE60), width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            onChanged: (val) {
              final parsed = double.tryParse(ArabicNormalizer.normalizeDigits(val).trim());
              if (parsed != null && parsed > 0) {
                setState(() {
                  _unitPrice = parsed;
                  final safeMult =
                      _selectedUnitMultiplier > 0 ? _selectedUnitMultiplier : 1.0;
                  _pieceBasePrice = parsed / safeMult;
                });
              }
            },
          ),
          const SizedBox(height: 8),
          // شرائح التسعير السريعة
          if (_baseWholesalePiecePrice > 0) ...[
            Row(
              children: [
                const Text(
                  'اقتراح ربح:',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: Colors.grey),
                ),
                const SizedBox(width: 8),
                _buildMarginChip('+10%', 0.10),
                const SizedBox(width: 4),
                _buildMarginChip('+15%', 0.15),
                const SizedBox(width: 4),
                _buildMarginChip('+20%', 0.20),
                const SizedBox(width: 4),
                _buildMarginChip('+25%', 0.25),
              ],
            ),
          ] else ...[
            Row(
              children: [
                const Text(
                  'زيادة سريعة:',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: Colors.grey),
                ),
                const SizedBox(width: 6),
                _buildQuickPriceAddChip('+50', 50),
                const SizedBox(width: 4),
                _buildQuickPriceAddChip('+100', 100),
                const SizedBox(width: 4),
                _buildQuickPriceAddChip('+250', 250),
                const SizedBox(width: 4),
                _buildQuickPriceAddChip('+500', 500),
              ],
            ),
          ],
        ] else ...[
          // عند اعتماد السعر المحفوظ دون تعديل
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.grey.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'سعر بيع $_selectedUnitLabel:',
                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14),
                ),
                Text(
                  '${_unitPrice.toStringAsFixed(0)} ريال',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                    color: Color(0xFF27AE60),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMarginChip(String label, double percent) {
    return InkWell(
      onTap: () => _applyQuickMargin(percent),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.grey.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.25)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Color(0xFF27AE60),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickPriceAddChip(String label, double amount) {
    return InkWell(
      onTap: () => _addQuickPrice(amount),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.grey.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.25)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Color(0xFF27AE60),
          ),
        ),
      ),
    );
  }

  /// محدد الوحدة (حبة / كرتون / درزن)
  Widget _buildUnitSelector(BuildContext context) {
    final units = <Widget>[];

    final isPieceSelected = _selectedUnitLabel == 'حبة';
    units.add(
      ChoiceChip(
        label: const Text('حبة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
        selected: isPieceSelected,
        selectedColor: const Color(0xFF27AE60).withValues(alpha: 0.25),
        onSelected: (_) => _selectUnit('حبة', 1.0),
      ),
    );

    if (_matchedProduct!.itemsPerCarton != null && _matchedProduct!.itemsPerCarton! > 1) {
      final capacity = _matchedProduct!.itemsPerCarton!;
      final isCartonSelected = _selectedUnitLabel == 'كرتون';
      units.add(const SizedBox(width: 6));
      units.add(
        ChoiceChip(
          label: Text('كرتون ($capacity حبة)',
              style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
          selected: isCartonSelected,
          selectedColor: const Color(0xFF27AE60).withValues(alpha: 0.25),
          onSelected: (_) => _selectUnit('كرتون', capacity.toDouble()),
        ),
      );
    }

    final isDozenSelected = _selectedUnitLabel == 'درزن';
    units.add(const SizedBox(width: 6));
    units.add(
      ChoiceChip(
        label: const Text('درزن (12)', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
        selected: isDozenSelected,
        selectedColor: const Color(0xFF27AE60).withValues(alpha: 0.25),
        onSelected: (_) => _selectUnit('درزن', 12.0),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'وحدة البيع:',
          style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: units),
        ),
      ],
    );
  }

  /// محدد الكمية السريعة
  Widget _buildQuantitySelector(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'الكمية ($_selectedUnitLabel):',
              style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
            ),
            Row(
              children: [
                IconButton(
                  onPressed: _quantity > 1 ? () => _updateQuantity(_quantity - 1) : null,
                  icon: const Icon(Icons.remove_circle_outline_rounded, size: 26),
                  color: Colors.redAccent,
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
                  ),
                  child: Text(
                    _quantity.toStringAsFixed(0),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _updateQuantity(_quantity + 1),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 26),
                  color: const Color(0xFF27AE60),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _buildQuickQtyBtn(1),
            const SizedBox(width: 6),
            _buildQuickQtyBtn(2),
            const SizedBox(width: 6),
            _buildQuickQtyBtn(3),
            const SizedBox(width: 6),
            _buildQuickQtyBtn(5),
            const SizedBox(width: 6),
            _buildQuickQtyBtn(10),
            const SizedBox(width: 6),
            _buildQuickQtyBtn(12),
          ],
        ),
      ],
    );
  }

  Widget _buildQuickQtyBtn(double qty) {
    final isCurrent = _quantity == qty;
    return InkWell(
      onTap: () => _updateQuantity(qty),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isCurrent
              ? const Color(0xFF27AE60)
              : Colors.grey.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          qty.toStringAsFixed(0),
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: isCurrent ? Colors.white : Colors.black87,
          ),
        ),
      ),
    );
  }
}
