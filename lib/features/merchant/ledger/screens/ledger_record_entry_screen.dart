import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_adaptive_colors.dart';
import '../../../../core/utils/arabic_normalizer.dart';
import '../models/ledger_customer.dart';
import '../models/ledger_item.dart';
import '../services/ledger_service.dart';
import '../widgets/barcode_debt_scanner_sheet.dart';
import '../widgets/credit_limit_indicator.dart';

/// ═══════════════════════════════════════════════════════════════════
/// شاشة تسجيل الدين والعمليات المالية في الدفتر — تصميم عصري عالمي POS 100/100
/// ═══════════════════════════════════════════════════════════════════
class LedgerRecordEntryScreen extends StatefulWidget {
  final LedgerCustomer customer;
  final String initialType; // 'debt' or 'payment'

  const LedgerRecordEntryScreen({
    super.key,
    required this.customer,
    this.initialType = 'debt',
  });

  @override
  State<LedgerRecordEntryScreen> createState() =>
      _LedgerRecordEntryScreenState();
}

enum _DebtInputMode {
  quickAmount, // إدخال سريع لمبلغ الدين
  itemized, // فاتورة أصناف تفصيلية بالباركود أو يدوياً
}

class _LedgerRecordEntryScreenState extends State<LedgerRecordEntryScreen> {
  late String _type; // 'debt' or 'payment'
  _DebtInputMode _debtMode = _DebtInputMode.quickAmount;

  final List<LedgerItem> _items = [];
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;

  // اقتراحات الملاحظات السريعة
  static const _quickNotes = [
    'مشتريات بقالة',
    'ألبان وأجبان',
    'خضار وفواكه',
    'كرتون ماء ومشروبات',
    'مواد نظافة',
    'رصيد وشحن',
    'حساب سابق',
  ];

  // أزرار المبالغ السريعة
  static const _quickAmounts = [200, 500, 1000, 2000, 5000, 10000];

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  /// احتساب إجمالي العملية
  double get _totalAmount {
    if (_type == 'payment' || _debtMode == _DebtInputMode.quickAmount) {
      final raw =
          ArabicNormalizer.normalizeDigits(_amountController.text).trim();
      return double.tryParse(raw) ?? 0.0;
    }
    return _items.fold(0.0, (sum, item) => sum + item.subtotal);
  }

  /// إضافة مبلغ سريع
  void _addQuickAmount(int val) {
    HapticFeedback.selectionClick();
    final current = double.tryParse(
            ArabicNormalizer.normalizeDigits(_amountController.text).trim()) ??
        0.0;
    final updated = current + val;
    setState(() {
      _amountController.text = updated.toStringAsFixed(0);
      _errorMessage = null;
    });
  }

  /// تصفير المبلغ
  void _clearAmount() {
    HapticFeedback.selectionClick();
    setState(() {
      _amountController.clear();
      _errorMessage = null;
    });
  }

  /// فتح ماسح الباركود الذكي
  void _openBarcodeScanner() {
    HapticFeedback.lightImpact();
    BarcodeDebtScannerSheet.show(
      context,
      initialItemsCount: _items.length,
      initialItemsTotal: _totalAmount,
      onItemAdded: (item) {
        setState(() {
          final existingIndex = _items.indexWhere((existing) =>
              existing.productId == item.productId &&
              existing.unitLabel == item.unitLabel &&
              (existing.unitPrice - item.unitPrice).abs() < 0.01);
          if (existingIndex >= 0) {
            final old = _items[existingIndex];
            final newQty = old.quantity + item.quantity;
            _items[existingIndex] = LedgerItem(
              productId: old.productId,
              name: old.name,
              quantity: newQty,
              unitLabel: old.unitLabel,
              unitPrice: old.unitPrice,
              subtotal: old.unitPrice * newQty,
              cartonCapacity: old.cartonCapacity,
              barcode: old.barcode ?? item.barcode,
            );
          } else {
            _items.add(item);
          }
          _errorMessage = null;
        });
      },
    );
  }

  /// زيادة أو إنقاص كمية الصنف في القائمة التفصيلية
  void _updateItemQuantity(int index, double delta) {
    HapticFeedback.selectionClick();
    setState(() {
      final item = _items[index];
      final newQty = (item.quantity + delta);
      if (newQty <= 0) {
        _items.removeAt(index);
      } else {
        _items[index] = LedgerItem(
          productId: item.productId,
          name: item.name,
          quantity: newQty,
          unitLabel: item.unitLabel,
          unitPrice: item.unitPrice,
          subtotal: item.unitPrice * newQty,
          cartonCapacity: item.cartonCapacity,
          barcode: item.barcode,
        );
      }
    });
  }

  /// فتح واجهة إضافة صنف يدوي سفلية عصرية (Modern BottomSheet)
  void _showAddManualItemSheet() {
    HapticFeedback.lightImpact();
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    double quantity = 1.0;
    String selectedUnit = 'حبة';

    final availableUnits = ['حبة', 'باكت', 'كرتون', 'كيس', 'كيلو'];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final isDark = modalCtx.isDark;
            return Container(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 20,
                top: 16,
                left: 20,
                right: 20,
              ),
              decoration: BoxDecoration(
                color: modalCtx.bgCard,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // مقبض السحب
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.grey[700] : Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // عنوان النافذة
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.edit_note_rounded,
                              color: AppColors.primary, size: 22),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'إضافة صنف يدوي للفاتورة',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: modalCtx.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // اسم الصنف
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      style: TextStyle(
                          fontFamily: 'Cairo', color: modalCtx.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'اسم الصنف أو البيان *',
                        labelStyle: TextStyle(
                            fontFamily: 'Cairo',
                            color: modalCtx.textSecondary),
                        hintText: 'مثال: حليب ممتاز، علبة جبن...',
                        hintStyle: TextStyle(
                            fontFamily: 'Cairo', color: modalCtx.textHint),
                        prefixIcon: const Icon(Icons.shopping_bag_outlined,
                            size: 20),
                        filled: true,
                        fillColor: modalCtx.bgInput,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // السعر والوحدة
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: modalCtx.textPrimary,
                            ),
                            decoration: InputDecoration(
                              labelText: 'سعر الوحدة (ريال) *',
                              labelStyle: TextStyle(
                                  fontFamily: 'Cairo',
                                  color: modalCtx.textSecondary),
                              prefixIcon: const Icon(
                                  Icons.monetization_on_outlined,
                                  size: 20),
                              suffixText: 'ر.ي',
                              filled: true,
                              fillColor: modalCtx.bgInput,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        // اختيار الوحدة
                        Expanded(
                          flex: 2,
                          child: Container(
                            height: 58,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: modalCtx.bgInput,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: selectedUnit,
                                isExpanded: true,
                                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: modalCtx.textPrimary,
                                ),
                                dropdownColor: modalCtx.bgCard,
                                items: availableUnits.map((u) {
                                  return DropdownMenuItem(
                                    value: u,
                                    child: Text(u),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setModalState(() => selectedUnit = val);
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // عداد الكمية
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'الكمية:',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: modalCtx.textPrimary,
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: modalCtx.bgInput,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_rounded,
                                    color: Colors.red),
                                onPressed: () {
                                  if (quantity > 1) {
                                    setModalState(() => quantity -= 1);
                                  }
                                },
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                child: Text(
                                  quantity.toStringAsFixed(0),
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: modalCtx.textPrimary,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_rounded,
                                    color: AppColors.primary),
                                onPressed: () {
                                  setModalState(() => quantity += 1);
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),

                    // زر الإدراج
                    SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          final name = nameCtrl.text.trim();
                          final price = double.tryParse(
                                  ArabicNormalizer.normalizeDigits(
                                          priceCtrl.text)
                                      .trim()) ??
                              0.0;
                          if (name.isEmpty || price <= 0 || quantity <= 0) {
                            return;
                          }

                          setState(() {
                            _items.add(
                              LedgerItem(
                                productId:
                                    'manual_${DateTime.now().millisecondsSinceEpoch}',
                                name: name,
                                quantity: quantity,
                                unitLabel: selectedUnit,
                                unitPrice: price,
                                subtotal: price * quantity,
                              ),
                            );
                            _errorMessage = null;
                          });
                          Navigator.pop(ctx);
                        },
                        icon: const Icon(Icons.add_shopping_cart_rounded,
                            size: 20),
                        label: const Text(
                          'إدراج في الفاتورة',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      nameCtrl.dispose();
      priceCtrl.dispose();
    });
  }

  /// تأكيد وترحيل القيد للدفتر سحابياً
  Future<void> _submitTransaction() async {
    final total = _totalAmount;
    if (total <= 0) {
      setState(() => _errorMessage =
          'يرجى إدخال مبلغ صحيح أو إضافة أصناف للفاتورة أكبر من الصفر');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      HapticFeedback.mediumImpact();
      final hasItems = _type == 'debt' &&
          _debtMode == _DebtInputMode.itemized &&
          _items.isNotEmpty;

      await LedgerService.recordTransaction(
        customerId: widget.customer.id,
        type: _type,
        amount: total,
        notes: _notesController.text.trim(),
        items: hasItems ? _items : null,
      );

      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _type == 'debt'
                        ? 'تم ترحيل دين بمبلغ ${total.toStringAsFixed(0)} ريال بنجاح'
                        : 'تم تسجيل سداد نقدي بمبلغ ${total.toStringAsFixed(0)} ريال بنجاح',
                    style: const TextStyle(
                        fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            backgroundColor: _type == 'debt'
                ? const Color(0xFFE74C3C)
                : const Color(0xFF27AE60),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final err = e.toString().toLowerCase();
        final msg = (err.contains('network') ||
                err.contains('timeout') ||
                err.contains('socket') ||
                err.contains('unavailable'))
            ? 'تعذر الاتصال بالخادم، تحقق من الإنترنت وحاول مجدداً'
            : 'تعذر حفظ القيد في السيرفر حالياً، يرجى المحاولة مجدداً';
        setState(() {
          _isLoading = false;
          _errorMessage = msg;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _totalAmount;
    final projectedBalance = _type == 'debt'
        ? widget.customer.currentBalance + total
        : widget.customer.currentBalance - total;
    final isProjectedOverLimit = widget.customer.creditLimit > 0 &&
        _type == 'debt' &&
        projectedBalance > widget.customer.creditLimit;

    final primaryThemeColor =
        _type == 'debt' ? const Color(0xFFE74C3C) : const Color(0xFF27AE60);

    return Scaffold(
      backgroundColor: context.bgPage,
      appBar: AppBar(
        title: Text(
          _type == 'debt' ? 'تسجيل دين مشتريات' : 'تسجيل سداد نقدي',
          style: const TextStyle(
              fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: context.bgHeader,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── بطاقة العميل الراقية ──
                  _buildCustomerHeroCard(context),

                  const SizedBox(height: 14),

                  // ── محوّل النوع (دين / سداد) ──
                  _buildTypeSegmentedControl(context),

                  const SizedBox(height: 16),

                  if (_type == 'debt') ...[
                    // ── التبديل بين طريقة إدخال الدين (مبلغ مباشر / أصناف) ──
                    _buildDebtModeSelector(context),

                    const SizedBox(height: 16),

                    if (_debtMode == _DebtInputMode.quickAmount)
                      _buildQuickAmountSection(context)
                    else
                      _buildItemizedSection(context),
                  ] else ...[
                    // ── واجهة السداد النقدي ──
                    _buildPaymentInputSection(context),
                  ],

                  const SizedBox(height: 16),

                  // ── حقل الملاحظات والبيان ──
                  _buildNotesField(context),

                  const SizedBox(height: 16),

                  // ── بطاقة الأثر المالي اللحظي ──
                  _buildFinancialImpactCard(
                    context,
                    total: total,
                    projectedBalance: projectedBalance,
                    isProjectedOverLimit: isProjectedOverLimit,
                    themeColor: primaryThemeColor,
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: Colors.red.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              color: Colors.red, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.red,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // ── شريط الزر السفلي الثابت الفاخر ──
          _buildBottomActionBar(context,
              total: total, themeColor: primaryThemeColor),
        ],
      ),
    );
  }

  /// بطاقة العميل الرئيسية بتصميم فخم ومعلومات واضحة
  Widget _buildCustomerHeroCard(BuildContext context) {
    final initials = widget.customer.name.trim().isNotEmpty
        ? widget.customer.name.trim().substring(0, 1)
        : '؟';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              // Avatar
              CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                child: Text(
                  initials,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Name and phone
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.customer.name,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: context.textPrimary,
                      ),
                    ),
                    if (widget.customer.phone.isNotEmpty)
                      Row(
                        children: [
                          Icon(Icons.phone_outlined,
                              size: 13, color: context.textSecondary),
                          const SizedBox(width: 4),
                          Text(
                            widget.customer.phone,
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
              ),
              // Current Balance Capsule
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: widget.customer.currentBalance > 0
                      ? const Color(0xFFE74C3C).withValues(alpha: 0.1)
                      : const Color(0xFF27AE60).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.customer.currentBalance > 0
                          ? Icons.arrow_upward_rounded
                          : Icons.check_circle_rounded,
                      size: 14,
                      color: widget.customer.currentBalance > 0
                          ? const Color(0xFFE74C3C)
                          : const Color(0xFF27AE60),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${widget.customer.currentBalance.toStringAsFixed(0)} ر.ي',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: widget.customer.currentBalance > 0
                            ? const Color(0xFFE74C3C)
                            : const Color(0xFF27AE60),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (widget.customer.creditLimit > 0) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            CreditLimitIndicator(customer: widget.customer),
          ],
        ],
      ),
    );
  }

  /// محوّل نوع القيد (دين مشتريات / سداد نقدي)
  Widget _buildTypeSegmentedControl(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.bgInput,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _type = 'debt');
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _type == 'debt' ? context.bgCard : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _type == 'debt'
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          )
                        ]
                      : null,
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_circle_outline_rounded,
                        size: 17,
                        color: _type == 'debt'
                            ? const Color(0xFFE74C3C)
                            : context.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      'تسجيل دين مشتريات (+)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: _type == 'debt'
                            ? const Color(0xFFE74C3C)
                            : context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _type = 'payment');
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color:
                      _type == 'payment' ? context.bgCard : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _type == 'payment'
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          )
                        ]
                      : null,
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_circle_outline_rounded,
                        size: 17,
                        color: _type == 'payment'
                            ? const Color(0xFF27AE60)
                            : context.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      'سداد دفعة نقدية (-)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: _type == 'payment'
                            ? const Color(0xFF27AE60)
                            : context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// محدد نمط إدخال الدين (مبلغ مباشر أو أصناف تفصيلية)
  Widget _buildDebtModeSelector(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _debtMode = _DebtInputMode.quickAmount);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                color: _debtMode == _DebtInputMode.quickAmount
                    ? AppColors.primary.withValues(alpha: 0.12)
                    : context.bgCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _debtMode == _DebtInputMode.quickAmount
                      ? AppColors.primary
                      : context.borderColor,
                  width: _debtMode == _DebtInputMode.quickAmount ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: 18,
                    color: _debtMode == _DebtInputMode.quickAmount
                        ? AppColors.primary
                        : context.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'مبلغ مباشر وسريع',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: _debtMode == _DebtInputMode.quickAmount
                          ? AppColors.primary
                          : context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _debtMode = _DebtInputMode.itemized);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                color: _debtMode == _DebtInputMode.itemized
                    ? AppColors.primary.withValues(alpha: 0.12)
                    : context.bgCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _debtMode == _DebtInputMode.itemized
                      ? AppColors.primary
                      : context.borderColor,
                  width: _debtMode == _DebtInputMode.itemized ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.receipt_long_rounded,
                    size: 18,
                    color: _debtMode == _DebtInputMode.itemized
                        ? AppColors.primary
                        : context.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'فاتورة أصناف بالباركود',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: _debtMode == _DebtInputMode.itemized
                          ? AppColors.primary
                          : context.textSecondary,
                    ),
                  ),
                  if (_items.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    CircleAvatar(
                      radius: 10,
                      backgroundColor: AppColors.primary,
                      child: Text(
                        _items.length.toString(),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// قسم إدخال المبلغ المباشر السريع (Hero Input + Quick Amounts)
  Widget _buildQuickAmountSection(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: context.shadowColor.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'المبلغ المطلوب تسجيله:',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: context.textSecondary,
            ),
          ),
          const SizedBox(height: 10),

          // حقل المبلغ المباشر
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: context.bgInput,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFE74C3C).withValues(alpha: 0.25),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _amountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFFE74C3C),
                    ),
                    decoration: const InputDecoration(
                      hintText: '0',
                      hintStyle: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        color: Colors.grey,
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE74C3C).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'ريال يمني',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Color(0xFFE74C3C),
                    ),
                  ),
                ),
                if (_amountController.text.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.backspace_outlined,
                        size: 20, color: Colors.grey),
                    onPressed: _clearAmount,
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // شرائح المبالغ السريعة
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickAmounts.map((amt) {
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _addQuickAmount(amt),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: context.bgInput,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.borderColor),
                  ),
                  child: Text(
                    '+${amt.toString()}',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: context.textPrimary,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 12),

          // مقترحات البيان السريع
          Text(
            'بيان سريع بنقرة زر:',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: context.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _quickNotes.map((note) {
                return Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ActionChip(
                    label: Text(
                      note,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: context.textPrimary,
                      ),
                    ),
                    backgroundColor: context.bgInput,
                    side: BorderSide(color: context.borderColor),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() => _notesController.text = note);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  /// قسم فاتورة الأصناف التفصيلية (Itemized Section)
  Widget _buildItemizedSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // زر مسح الباركود وزر الإضافة اليدوية
        Row(
          children: [
            Expanded(
              flex: 3,
              child: SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _openBarcodeScanner,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 22),
                  label: const Text(
                    'مسح باركود الأصناف',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _showAddManualItemSheet,
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text(
                    'صنف يدوي',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.textPrimary,
                    side: BorderSide(color: context.borderColor, width: 1.5),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // قائمة الأصناف المضافة
        if (_items.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            decoration: BoxDecoration(
              color: context.bgCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.inventory_2_outlined,
                      size: 38, color: AppColors.primary),
                ),
                const SizedBox(height: 12),
                Text(
                  'فاتورة الأصناف فارغة',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: context.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'امسح الباركود بكاميرا الهاتف أو أضف يدوياً لإدراج المنتجات بالحبة أو الباكت',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: context.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          )
        else ...[
          // شريط إحصاء الأصناف
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'الأصناف المضافة (${_items.length}):',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: context.textPrimary,
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() => _items.clear());
                },
                icon: const Icon(Icons.delete_sweep_outlined,
                    size: 18, color: Colors.red),
                label: const Text(
                  'مسح الكل',
                  style: TextStyle(
                      fontFamily: 'Cairo', fontSize: 12, color: Colors.red),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = _items[index];
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.bgCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.borderColor),
                ),
                child: Row(
                  children: [
                    // أيقونة المنتج
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.shopping_bag_outlined,
                          color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(width: 10),

                    // تفاصيل الصنف
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: context.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: context.bgInput,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  item.unitLabel,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    color: context.textSecondary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${item.unitPrice.toStringAsFixed(0)} ر.ي',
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
                    ),

                    // عداد الكمية التفاعلي
                    Container(
                      decoration: BoxDecoration(
                        color: context.bgInput,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_rounded, size: 16),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 28, minHeight: 28),
                            onPressed: () => _updateItemQuantity(index, -1),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              item.quantity.toStringAsFixed(0),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: context.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_rounded, size: 16),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 28, minHeight: 28),
                            onPressed: () => _updateItemQuantity(index, 1),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 10),

                    // الإجمالي الجزئي
                    Text(
                      '${item.subtotal.toStringAsFixed(0)} ر.ي',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: Color(0xFFE74C3C),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  /// واجهة السداد النقدي
  Widget _buildPaymentInputSection(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'مبلغ الدفعة المسددة نقداً:',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: context.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: context.bgInput,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFF27AE60).withValues(alpha: 0.3),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _amountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF27AE60),
                    ),
                    decoration: const InputDecoration(
                      hintText: '0',
                      hintStyle: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        color: Colors.grey,
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF27AE60).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'سداد نقدي',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Color(0xFF27AE60),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // زر تسديد الرصيد كاملاً
          if (widget.customer.currentBalance > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _amountController.text =
                        widget.customer.currentBalance.toStringAsFixed(0);
                  });
                },
                icon: const Icon(Icons.done_all_rounded, size: 16),
                label: Text(
                  'تسديد كامل الرصيد (${widget.customer.currentBalance.toStringAsFixed(0)} ر.ي)',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: Color(0xFF27AE60),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// حقل الملاحظات لتوثيق الحركة
  Widget _buildNotesField(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: TextField(
        controller: _notesController,
        style: TextStyle(fontFamily: 'Cairo', color: context.textPrimary),
        decoration: InputDecoration(
          icon: Icon(Icons.sticky_note_2_outlined,
              size: 20, color: context.textSecondary),
          hintText: 'ملاحظة إضافية للتوثيق في كشف الحساب...',
          hintStyle:
              TextStyle(fontFamily: 'Cairo', color: context.textHint),
          border: InputBorder.none,
        ),
      ),
    );
  }

  /// بطاقة الأثر المالي اللحظي الشفافة
  Widget _buildFinancialImpactCard(
    BuildContext context, {
    required double total,
    required double projectedBalance,
    required bool isProjectedOverLimit,
    required Color themeColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'الرصيد السابق:',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  color: context.textSecondary,
                ),
              ),
              Text(
                '${widget.customer.currentBalance.toStringAsFixed(0)} ر.ي',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: context.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _type == 'debt' ? 'قيمة الدين الجديد:' : 'المبلغ المسدد:',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  color: context.textSecondary,
                ),
              ),
              Text(
                '${_type == 'debt' ? '+' : '-'}${total.toStringAsFixed(0)} ر.ي',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: themeColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'الرصيد المستحق بعد القيد:',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: context.textPrimary,
                ),
              ),
              Text(
                '${projectedBalance.toStringAsFixed(0)} ر.ي',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  color: projectedBalance > 0
                      ? const Color(0xFFE74C3C)
                      : const Color(0xFF27AE60),
                ),
              ),
            ],
          ),
          if (isProjectedOverLimit) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFE74C3C).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: Color(0xFFE74C3C), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'تنبيه: سيتجاوز سقف الائتمان (${widget.customer.creditLimit.toStringAsFixed(0)} ر.ي)',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFC0392B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// شريط الزر السفلي العريض لتأكيد العملية
  Widget _buildBottomActionBar(
    BuildContext context, {
    required double total,
    required Color themeColor,
  }) {
    return Container(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.of(context).padding.bottom + 12,
      ),
      decoration: BoxDecoration(
        color: context.bgCard,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
        border: Border(top: BorderSide(color: context.borderColor)),
      ),
      child: SizedBox(
        height: 52,
        child: ElevatedButton(
          onPressed: _isLoading ? null : _submitTransaction,
          style: ElevatedButton.styleFrom(
            backgroundColor: themeColor,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            elevation: 0,
          ),
          child: _isLoading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _type == 'debt'
                          ? Icons.archive_outlined
                          : Icons.payments_outlined,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _type == 'debt'
                          ? 'ترحيل وتأكيد الدين (${total.toStringAsFixed(0)} ر.ي)'
                          : 'تأكيد السداد النقدي (${total.toStringAsFixed(0)} ر.ي)',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
