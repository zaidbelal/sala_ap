import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/services/app_cache.dart';
import '../../../../core/services/local_storage.dart';
import '../../../../core/utils/arabic_normalizer.dart';
import '../../barcode/barcode_scanner_screen.dart';
import '../../products/services/products_service.dart';
import '../models/ledger_customer.dart';
import '../models/ledger_entry.dart';
import '../models/ledger_item.dart';
import '../models/ledger_summary.dart';

class LedgerService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(region: 'us-central1');

  // ذاكرة تخزين مؤقتة محلية لأسعار التجزئة
  static final Map<String, double> _retailPriceCache = {};

  // ذاكرة تخزين للأصناف المخصصة غير المسجلة بالكتالوج (مربوطة بالباركود)
  static final Map<String, Map<String, dynamic>> _customProductsCache = {};

  /// جلب تدفق قائمة العملاء النشطين للتاجر
  static Stream<List<LedgerCustomer>> streamCustomers(String merchantId) {
    return _db
        .collection('merchant_customers')
        .where('merchant_id', isEqualTo: merchantId)
        .where('is_deleted', isEqualTo: false)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => LedgerCustomer.fromMap(doc.id, doc.data()))
          .toList();
      // ترتيب تنازلي حسب تاريخ آخر حركة أو التعديل
      list.sort((a, b) {
        final aTime = a.lastTransactionAt ?? a.updatedAt ?? DateTime(2000);
        final bTime = b.lastTransactionAt ?? b.updatedAt ?? DateTime(2000);
        return bTime.compareTo(aTime);
      });
      return list;
    });
  }

  /// جلب ملخص ديون السوق للتاجر
  static Stream<LedgerSummary> streamSummary(String merchantId) {
    return _db
        .collection('merchant_ledger_summaries')
        .doc(merchantId)
        .snapshots()
        .map((doc) {
      if (!doc.exists || doc.data() == null) {
        return LedgerSummary(merchantId: merchantId);
      }
      return LedgerSummary.fromMap(merchantId, doc.data()!);
    });
  }

  /// جلب تدفق بيانات عميل محدد لحظياً
  static Stream<LedgerCustomer?> streamCustomer(String customerId) {
    if (customerId.isEmpty) return Stream.value(null);
    return _db
        .collection('merchant_customers')
        .doc(customerId)
        .snapshots()
        .map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return LedgerCustomer.fromMap(doc.id, doc.data()!);
    });
  }

  /// جلب تدفق سجل الحركات لعميل محدد
  static Stream<List<LedgerEntry>> streamCustomerEntries(String merchantId, String customerId) {
    return _db
        .collection('merchant_ledger_entries')
        .where('merchant_id', isEqualTo: merchantId)
        .where('customer_id', isEqualTo: customerId)
        .snapshots()
        .map((snapshot) {
      final entries = snapshot.docs
          .map((doc) => LedgerEntry.fromMap(doc.id, doc.data()))
          .toList();
      entries.sort((a, b) {
        final aDate = a.createdAt ?? DateTime(2000);
        final bDate = b.createdAt ?? DateTime(2000);
        return bDate.compareTo(aDate);
      });
      return entries;
    });
  }

  /// تسجيل قيد مالي جديد (دين أو سداد دفعة نقدية) عبر Cloud Function الآمنة
  static Future<Map<String, dynamic>> recordTransaction({
    required String customerId,
    required String type, // 'debt' or 'payment'
    required double amount,
    String? notes,
    List<LedgerItem>? items,
    String? transactionId,
  }) async {
    final finalTxId = (transactionId != null && transactionId.trim().isNotEmpty)
        ? transactionId.trim()
        : 'ltx_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(999999)}';
    try {
      final callable = _functions.httpsCallable('recordLedgerTransaction');
      final result = await callable.call({
        'transactionId': finalTxId,
        'customerId': customerId,
        'type': type,
        'amount': amount,
        'notes': notes,
        'items': items?.map((i) => i.toMap()).toList(),
      });
      return Map<String, dynamic>.from(result.data as Map);
    } catch (e) {
      debugPrint('❌ Error in recordTransaction: $e');
      rethrow;
    }
  }

  /// إلغاء قيد مالي وعكس الحساب ذرياً
  static Future<Map<String, dynamic>> voidTransaction({
    required String customerId,
    required String entryId,
  }) async {
    try {
      final callable = _functions.httpsCallable('voidLedgerTransaction');
      final result = await callable.call({
        'customerId': customerId,
        'entryId': entryId,
      });
      return Map<String, dynamic>.from(result.data as Map);
    } catch (e) {
      debugPrint('❌ Error in voidTransaction: $e');
      rethrow;
    }
  }

  /// حفظ أو تعديل عميل في الدفتر
  static Future<String> saveCustomer({
    String? customerId,
    required String name,
    String? phone,
    double creditLimit = 0.0,
    String? notes,
  }) async {
    try {
      final callable = _functions.httpsCallable('saveLedgerCustomer');
      final result = await callable.call({
        if (customerId != null && customerId.isNotEmpty) 'customerId': customerId,
        'name': name,
        'phone': phone ?? '',
        'creditLimit': creditLimit,
        'notes': notes ?? '',
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      return data['customerId']?.toString() ?? '';
    } catch (e) {
      debugPrint('❌ Error in saveCustomer: $e');
      rethrow;
    }
  }

  /// حذف عميل من الدفتر
  static Future<void> deleteCustomer(String customerId) async {
    try {
      final callable = _functions.httpsCallable('deleteLedgerCustomer');
      await callable.call({'customerId': customerId});
    } catch (e) {
      debugPrint('❌ Error in deleteCustomer: $e');
      rethrow;
    }
  }

  /// مطابقة وتدقيق رصيد العميل
  static Future<double> reconcileCustomer(String customerId) async {
    try {
      final callable = _functions.httpsCallable('reconcileLedgerBalance');
      final result = await callable.call({'customerId': customerId});
      final data = Map<String, dynamic>.from(result.data as Map);
      return (data['balance'] as num?)?.toDouble() ?? 0.0;
    } catch (e) {
      debugPrint('❌ Error in reconcileCustomer: $e');
      rethrow;
    }
  }

  // ════════════════════════════════════════════════════════════
  // 🏷️ ذاكرة تسعير الحبة للبقالة (Retail Unit Pricing Memory)
  // ════════════════════════════════════════════════════════════

  /// جلب سعر بيع الحبة المخزن لهذا التاجر
  static Future<double?> getStoredRetailPrice(String merchantId, String productId) async {
    if (_retailPriceCache.containsKey(productId)) {
      return _retailPriceCache[productId];
    }
    try {
      final doc = await _db
          .collection('profiles')
          .doc(merchantId)
          .collection('retail_pricing')
          .doc(productId)
          .get();
      if (doc.exists && doc.data() != null) {
        final price = (doc.data()!['price'] as num?)?.toDouble();
        if (price != null && price > 0) {
          _retailPriceCache[productId] = price;
          return price;
        }
      }
    } catch (_) {}
    return null;
  }

  /// حفظ سعر بيع الحبة المخصص للتاجر لاستخدامه دائماً عند مسح الباركود
  static Future<void> saveRetailPrice({
    required String merchantId,
    required String productId,
    required double price,
  }) async {
    if (price <= 0) return;
    _retailPriceCache[productId] = price;
    try {
      await _db
          .collection('profiles')
          .doc(merchantId)
          .collection('retail_pricing')
          .doc(productId)
          .set({
        'price': price,
        'updated_at': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('❌ Error saving retail price: $e');
    }
  }

  /// البحث عن المنتج بالباركود واحتساب سعر الحبة الافتراضي
  static ProductModel? findProductByBarcode(String barcode) {
    final cleanCode = ArabicNormalizer.normalizeDigits(barcode).trim();
    if (cleanCode.isEmpty) return null;
    final noLeadingZeros = cleanCode.replaceFirst(RegExp(r'^0+'), '');

    bool matches(String? candidate) {
      if (candidate == null) return false;
      final norm = ArabicNormalizer.normalizeDigits(candidate).trim();
      if (norm.isEmpty) return false;
      return norm == cleanCode ||
          (noLeadingZeros.isNotEmpty &&
              norm.replaceFirst(RegExp(r'^0+'), '') == noLeadingZeros);
    }

    final cachedProducts = AppCache.instance.getAllCachedProducts();
    for (final raw in cachedProducts) {
      final p = ProductModel.fromMap(raw);
      if (matches(p.barcode)) return p;
      if (p.allBarcodes.any(matches)) return p;
      for (final u in p.units) {
        if (matches(u.barcode)) return p;
      }
      for (final v in p.variants) {
        if (matches(v.barcode)) return p;
        for (final vu in v.units) {
          if (matches(vu.barcode)) return p;
        }
      }
    }
    return null;
  }

  /// البحث الشامل والفوري عن المنتج بالباركود (فهرس الرام 0ms + الكاش + السحابة Firestore)
  static Future<ProductModel?> findProductByBarcodeAsync(String barcode) async {
    final cleanCode = ArabicNormalizer.normalizeDigits(barcode).trim();
    if (cleanCode.isEmpty) return null;

    // 1. فحص فوري بذاكرة الفهرس الموحد (0ms)
    final indexHit = BarcodeIndexManager.instance.find(cleanCode);
    if (indexHit != null) {
      return ProductModel.fromMap(indexHit);
    }

    // 2. فحص كاش المنتجات بالرام
    final memoryHit = findProductByBarcode(cleanCode);
    if (memoryHit != null) {
      BarcodeIndexManager.instance.indexProduct(memoryHit.toJson());
      return memoryHit;
    }

    // 3. فحص سحابي سريع مع Firestore
    final vars = BarcodeTools.variants(cleanCode);
    final col = _db.collection('products');
    Map<String, dynamic>? hit;

    try {
      for (var i = 0; i < vars.length; i += 10) {
        final chunk = vars.sublist(i, i + 10 > vars.length ? vars.length : i + 10);
        final snap = await col
            .where('all_barcodes', arrayContainsAny: chunk)
            .limit(10)
            .get(const GetOptions(source: Source.serverAndCache))
            .timeout(const Duration(seconds: 3));
        for (final doc in snap.docs) {
          final data = doc.data();
          if (data['is_deleted'] != true && data['is_active'] != false) {
            hit = {'id': doc.id, ...data};
            break;
          }
        }
        if (hit != null) break;
      }

      if (hit == null) {
        for (var i = 0; i < vars.length; i += 30) {
          final chunk = vars.sublist(i, i + 30 > vars.length ? vars.length : i + 30);
          final snap = await col
              .where('barcode', whereIn: chunk)
              .limit(10)
              .get(const GetOptions(source: Source.serverAndCache))
              .timeout(const Duration(seconds: 3));
          for (final doc in snap.docs) {
            final data = doc.data();
            if (data['is_deleted'] != true && data['is_active'] != false) {
              hit = {'id': doc.id, ...data};
              break;
            }
          }
          if (hit != null) break;
        }
      }
    } catch (_) {}

    if (hit != null) {
      BarcodeIndexManager.instance.indexProduct(hit);
      return ProductModel.fromMap(hit);
    }

    return null;
  }

  // ════════════════════════════════════════════════════════════
  // ⚡ إدارة الأصناف غير المسجلة بالكتالوج والمحفوظة لدفتر التاجر
  // ════════════════════════════════════════════════════════════

  /// جلب صنف مخصص محلياً أو سحابياً بالباركود مع استرجاع لحظي 0ms
  static Future<Map<String, dynamic>?> getCustomProduct(String merchantId, String barcode) async {
    final cleanCode = ArabicNormalizer.normalizeDigits(barcode).trim();
    if (cleanCode.isEmpty) return null;
    final stripped = cleanCode.replaceFirst(RegExp(r'^0+'), '');

    // 1. فحص ذاكرة الرام اللحظية
    if (_customProductsCache.containsKey(cleanCode)) {
      return _customProductsCache[cleanCode];
    }
    if (stripped.isNotEmpty && _customProductsCache.containsKey(stripped)) {
      return _customProductsCache[stripped];
    }

    // 2. فحص التخزين المحلي السريع
    final savedName = AppStorage.getString('ext_name_$cleanCode') ??
        (stripped.isNotEmpty ? AppStorage.getString('ext_name_$stripped') : null);
    final savedPrice = AppStorage.getDouble('ext_price_$cleanCode') ??
        (stripped.isNotEmpty ? AppStorage.getDouble('ext_price_$stripped') : null);

    if (savedName != null && savedName.isNotEmpty && savedPrice != null && savedPrice > 0) {
      final res = {'name': savedName, 'price': savedPrice, 'barcode': cleanCode};
      _customProductsCache[cleanCode] = res;
      if (stripped.isNotEmpty) _customProductsCache[stripped] = res;
      return res;
    }

    // 3. فحص سحابة التاجر Firestore عند الحاجة
    if (merchantId.isNotEmpty) {
      try {
        final doc = await _db
            .collection('profiles')
            .doc(merchantId)
            .collection('custom_products')
            .doc(cleanCode)
            .get();
        if (doc.exists && doc.data() != null) {
          final d = doc.data()!;
          final name = (d['name'] ?? '').toString();
          final price = (d['price'] as num?)?.toDouble() ?? 0.0;
          if (name.isNotEmpty && price > 0) {
            final res = {'name': name, 'price': price, 'barcode': cleanCode};
            _customProductsCache[cleanCode] = res;
            if (stripped.isNotEmpty) _customProductsCache[stripped] = res;
            await AppStorage.setString('ext_name_$cleanCode', name);
            await AppStorage.setDouble('ext_price_$cleanCode', price);
            return res;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// حفظ صنف مخصص في دفتر التاجر ليتم التعرف عليه فورياً وتلقائياً دائماً
  static Future<void> saveCustomProduct({
    required String merchantId,
    required String barcode,
    required String name,
    required double price,
  }) async {
    final cleanCode = ArabicNormalizer.normalizeDigits(barcode).trim();
    if (cleanCode.isEmpty || name.trim().isEmpty || price <= 0) return;
    final stripped = cleanCode.replaceFirst(RegExp(r'^0+'), '');

    final itemData = {
      'name': name.trim(),
      'price': price,
      'barcode': cleanCode,
      'is_custom': true,
    };

    _customProductsCache[cleanCode] = itemData;
    if (stripped.isNotEmpty) _customProductsCache[stripped] = itemData;

    // حفظ محلي فوري
    await AppStorage.setString('ext_name_$cleanCode', name.trim());
    await AppStorage.setDouble('ext_price_$cleanCode', price);
    if (stripped.isNotEmpty) {
      await AppStorage.setString('ext_name_$stripped', name.trim());
      await AppStorage.setDouble('ext_price_$stripped', price);
    }

    // مزامنة سحابية لحساب التاجر لحفظ الأصناف مدى الحياة
    if (merchantId.isNotEmpty) {
      try {
        await _db
            .collection('profiles')
            .doc(merchantId)
            .collection('custom_products')
            .doc(cleanCode)
            .set({
          'barcode': cleanCode,
          'name': name.trim(),
          'price': price,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (e) {
        debugPrint('❌ Error syncing custom product to Firestore: $e');
      }
    }
  }

  /// احتساب سعر الحبة الافتراضي بناءً على الكرتون أو وحدات البيع
  static double calculateDefaultPiecePrice(ProductModel product) {
    // 1. هل توجد وحدة حبة معرفة؟
    for (final unit in product.units) {
      if (unit.qty == 1 || unit.label.contains('حبة') || unit.label.contains('قطعة')) {
        if (unit.price > 0) return unit.price;
      }
    }
    // 2. حساب من سعة الكرتون
    final capacity = (product.itemsPerCarton != null && product.itemsPerCarton! > 0)
        ? product.itemsPerCarton!
        : 1;
    final pieceWholesale = product.price / capacity;
    // إضافة هامش ربح تجزئة تقديري (15%) وتقريب لأقرب 50 أو 100 ريال
    final estimatedRetail = pieceWholesale * 1.15;
    return double.parse(estimatedRetail.toStringAsFixed(2));
  }
}
