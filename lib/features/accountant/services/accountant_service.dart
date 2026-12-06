import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';

final accountantServiceProvider = Provider((ref) => AccountantService());

final accountantDashboardProvider =
    FutureProvider.autoDispose<AccountantDashboardData>((ref) {
  return ref.read(accountantServiceProvider).loadFullLedger();
});

class TreasurySummary {
  final double cashVaultBalance;
  final double bankBalance;
  final double totalCustodySettled;
  final double totalDriverFeesPaid;
  final double totalShortages;
  final double totalReceivablesCollected;
  final double totalExpenses;
  final double accumulatedRevenue;
  final double accumulatedProfit;
  final double accumulatedReturns;
  final double cycleProfit;
  final double pendingDriverCustody;
  final double pendingDriverFees;
  final double pendingReceivables;
  final double deliveredCashTotal;
  final double deliveredDeferredTotal;

  const TreasurySummary({
    this.cashVaultBalance = 0,
    this.bankBalance = 0,
    this.totalCustodySettled = 0,
    this.totalDriverFeesPaid = 0,
    this.totalShortages = 0,
    this.totalReceivablesCollected = 0,
    this.totalExpenses = 0,
    this.accumulatedRevenue = 0,
    this.accumulatedProfit = 0,
    this.accumulatedReturns = 0,
    this.cycleProfit = 0,
    this.pendingDriverCustody = 0,
    this.pendingDriverFees = 0,
    this.pendingReceivables = 0,
    this.deliveredCashTotal = 0,
    this.deliveredDeferredTotal = 0,
  });

  double get totalLiquidity => cashVaultBalance + bankBalance;
  double get netOperatingProfit => accumulatedProfit - totalExpenses;
}

class DriverCustodyOrder {
  final String orderId;
  final String orderNumber;
  final String storeName;
  final double amount;
  final double deliveryFee;
  final DateTime deliveredAt;
  final bool hasSignature;

  const DriverCustodyOrder({
    required this.orderId,
    required this.orderNumber,
    required this.storeName,
    required this.amount,
    required this.deliveryFee,
    required this.deliveredAt,
    required this.hasSignature,
  });
}

class DriverCustodyAccount {
  final String driverId;
  final String driverName;
  final String phone;
  final bool isActive;
  final List<DriverCustodyOrder> unsettledOrders;
  final double grossCodAmount;
  final double accruedFees;
  final DateTime? lastSettlementAt;
  final double totalSettledHistorical;
  final double totalShortageHistorical;

  const DriverCustodyAccount({
    required this.driverId,
    required this.driverName,
    required this.phone,
    required this.isActive,
    required this.unsettledOrders,
    required this.grossCodAmount,
    required this.accruedFees,
    this.lastSettlementAt,
    this.totalSettledHistorical = 0,
    this.totalShortageHistorical = 0,
  });

  bool get hasPendingCustody => unsettledOrders.isNotEmpty;
  double get netAfterFees =>
      (grossCodAmount - accruedFees).clamp(0.0, double.infinity);
}

class MerchantReceivableAccount {
  final String merchantId;
  final String merchantName;
  final String storeName;
  final String phone;
  final bool allowCredit;
  final double creditLimit;
  final double totalDeferredPurchases;
  final double totalPaid;
  final double outstandingBalance;
  final int ordersCount;
  final DateTime? lastOrderAt;
  final DateTime? lastPaymentAt;

  const MerchantReceivableAccount({
    required this.merchantId,
    required this.merchantName,
    required this.storeName,
    required this.phone,
    required this.allowCredit,
    required this.creditLimit,
    required this.totalDeferredPurchases,
    required this.totalPaid,
    required this.outstandingBalance,
    required this.ordersCount,
    this.lastOrderAt,
    this.lastPaymentAt,
  });

  bool get isOverLimit =>
      creditLimit > 0 && outstandingBalance > creditLimit;

  double get utilization =>
      creditLimit > 0 ? (outstandingBalance / creditLimit).clamp(0.0, 1.5) : 0.0;
}

class DriverSettlementVoucher {
  final String id;
  final String voucherNumber;
  final String driverId;
  final String driverName;
  final int ordersCount;
  final double grossCodAmount;
  final double driverFeeDeducted;
  final double expectedNetAmount;
  final double receivedAmount;
  final double varianceAmount;
  final String depositTarget;
  final String notes;
  final String settledByName;
  final DateTime createdAt;

  const DriverSettlementVoucher({
    required this.id,
    required this.voucherNumber,
    required this.driverId,
    required this.driverName,
    required this.ordersCount,
    required this.grossCodAmount,
    required this.driverFeeDeducted,
    required this.expectedNetAmount,
    required this.receivedAmount,
    required this.varianceAmount,
    required this.depositTarget,
    required this.notes,
    required this.settledByName,
    required this.createdAt,
  });

  factory DriverSettlementVoucher.fromDoc(
      String id, Map<String, dynamic> d) {
    return DriverSettlementVoucher(
      id: id,
      voucherNumber: d['voucher_number']?.toString() ?? id,
      driverId: d['driver_id']?.toString() ?? '',
      driverName: d['driver_name']?.toString() ?? 'سائق',
      ordersCount: (d['orders_count'] as num?)?.toInt() ?? 0,
      grossCodAmount: (d['gross_cod_amount'] as num?)?.toDouble() ?? 0,
      driverFeeDeducted: (d['driver_fee_deducted'] as num?)?.toDouble() ?? 0,
      expectedNetAmount: (d['expected_net_amount'] as num?)?.toDouble() ?? 0,
      receivedAmount: (d['received_amount'] as num?)?.toDouble() ?? 0,
      varianceAmount: (d['variance_amount'] as num?)?.toDouble() ?? 0,
      depositTarget: d['deposit_target']?.toString() ?? 'cash_vault',
      notes: d['notes']?.toString() ?? '',
      settledByName: d['settled_by_name']?.toString() ?? 'المحاسب',
      createdAt: AppDateParser.parse(d['created_at'], DateTime.now()),
    );
  }
}

class CreditPaymentVoucher {
  final String id;
  final String voucherNumber;
  final String merchantId;
  final String storeName;
  final double amount;
  final String depositTarget;
  final String? referenceNo;
  final String notes;
  final String recordedByName;
  final DateTime createdAt;

  const CreditPaymentVoucher({
    required this.id,
    required this.voucherNumber,
    required this.merchantId,
    required this.storeName,
    required this.amount,
    required this.depositTarget,
    this.referenceNo,
    required this.notes,
    required this.recordedByName,
    required this.createdAt,
  });

  factory CreditPaymentVoucher.fromDoc(String id, Map<String, dynamic> d) {
    return CreditPaymentVoucher(
      id: id,
      voucherNumber: d['voucher_number']?.toString() ?? id,
      merchantId: d['merchant_id']?.toString() ?? '',
      storeName: d['store_name']?.toString() ??
          d['merchant_name']?.toString() ??
          'تاجر',
      amount: (d['amount'] as num?)?.toDouble() ?? 0,
      depositTarget: d['deposit_target']?.toString() ?? 'cash_vault',
      referenceNo: d['reference_no']?.toString(),
      notes: d['notes']?.toString() ?? '',
      recordedByName: d['recorded_by_name']?.toString() ?? 'المحاسب',
      createdAt: AppDateParser.parse(d['created_at'], DateTime.now()),
    );
  }
}

class TreasuryMovementVoucher {
  final String id;
  final String voucherNumber;
  final String entryType;
  final String category;
  final double amount;
  final String sourceAccount;
  final String? beneficiary;
  final String notes;
  final String recordedByName;
  final DateTime createdAt;

  const TreasuryMovementVoucher({
    required this.id,
    required this.voucherNumber,
    required this.entryType,
    required this.category,
    required this.amount,
    required this.sourceAccount,
    this.beneficiary,
    required this.notes,
    required this.recordedByName,
    required this.createdAt,
  });

  factory TreasuryMovementVoucher.fromDoc(
      String id, Map<String, dynamic> d) {
    return TreasuryMovementVoucher(
      id: id,
      voucherNumber: d['voucher_number']?.toString() ?? id,
      entryType: d['entry_type']?.toString() ?? 'expense',
      category: d['category']?.toString() ?? 'other',
      amount: (d['amount'] as num?)?.toDouble() ?? 0,
      sourceAccount: d['source_account']?.toString() ?? 'cash_vault',
      beneficiary: d['beneficiary']?.toString(),
      notes: d['notes']?.toString() ?? '',
      recordedByName: d['recorded_by_name']?.toString() ?? 'المحاسب',
      createdAt: AppDateParser.parse(d['created_at'], DateTime.now()),
    );
  }
}

class JournalEntryRecord {
  final String id;
  final String voucherNumber;
  final String entryType;
  final String debitAccount;
  final String creditAccount;
  final double amount;
  final double varianceAmount;
  final String description;
  final String entityName;
  final String createdByName;
  final DateTime createdAt;

  const JournalEntryRecord({
    required this.id,
    required this.voucherNumber,
    required this.entryType,
    required this.debitAccount,
    required this.creditAccount,
    required this.amount,
    this.varianceAmount = 0,
    required this.description,
    required this.entityName,
    required this.createdByName,
    required this.createdAt,
  });

  factory JournalEntryRecord.fromDoc(String id, Map<String, dynamic> d) {
    return JournalEntryRecord(
      id: id,
      voucherNumber: d['voucher_number']?.toString() ?? id,
      entryType: d['entry_type']?.toString() ?? '',
      debitAccount: d['debit_account']?.toString() ?? '',
      creditAccount: d['credit_account']?.toString() ?? '',
      amount: (d['amount'] as num?)?.toDouble() ?? 0,
      varianceAmount: (d['variance_amount'] as num?)?.toDouble() ?? 0,
      description: d['description']?.toString() ?? '',
      entityName: d['entity_name']?.toString() ?? '',
      createdByName: d['created_by_name']?.toString() ?? 'النظام',
      createdAt: AppDateParser.parse(d['created_at'], DateTime.now()),
    );
  }
}

class AccountantDashboardData {
  final TreasurySummary summary;
  final List<DriverCustodyAccount> driverAccounts;
  final List<MerchantReceivableAccount> merchantReceivables;
  final List<DriverSettlementVoucher> settlements;
  final List<CreditPaymentVoucher> creditPayments;
  final List<TreasuryMovementVoucher> movements;
  final List<JournalEntryRecord> journal;

  const AccountantDashboardData({
    required this.summary,
    required this.driverAccounts,
    required this.merchantReceivables,
    required this.settlements,
    required this.creditPayments,
    required this.movements,
    required this.journal,
  });
}

class AccountantService {
  final _db = FirebaseFirestore.instance;
  final _fn = FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<AccountantDashboardData> loadFullLedger() async {
    final results = await Future.wait([
      _db.collection('accounting_treasury').doc('main').get(),
      _db.collection('stats').doc('profit_summary').get(),
      _db.collection('profiles').where('role', isEqualTo: 'driver').get(),
      _db.collection('profiles').where('role', isEqualTo: 'merchant').get(),
      _db.collection('orders').where('status', isEqualTo: 'delivered').get(),
      _db
          .collection('driver_settlements')
          .orderBy('created_at', descending: true)
          .limit(100)
          .get(),
      _db
          .collection('merchant_credit_payments')
          .orderBy('created_at', descending: true)
          .limit(100)
          .get(),
      _db
          .collection('treasury_expenses')
          .orderBy('created_at', descending: true)
          .limit(100)
          .get(),
      _db
          .collection('general_journal_entries')
          .orderBy('created_at', descending: true)
          .limit(150)
          .get(),
    ]);

    final treasuryDoc = results[0] as DocumentSnapshot<Map<String, dynamic>>;
    final profitDoc = results[1] as DocumentSnapshot<Map<String, dynamic>>;
    final driversSnap = results[2] as QuerySnapshot<Map<String, dynamic>>;
    final merchantsSnap = results[3] as QuerySnapshot<Map<String, dynamic>>;
    final deliveredOrdersSnap =
        results[4] as QuerySnapshot<Map<String, dynamic>>;
    final settlementsSnap = results[5] as QuerySnapshot<Map<String, dynamic>>;
    final creditPaymentsSnap =
        results[6] as QuerySnapshot<Map<String, dynamic>>;
    final movementsSnap = results[7] as QuerySnapshot<Map<String, dynamic>>;
    final journalSnap = results[8] as QuerySnapshot<Map<String, dynamic>>;

    final tData = treasuryDoc.data() ?? const <String, dynamic>{};
    final pData = profitDoc.data() ?? const <String, dynamic>{};

    final settlements = settlementsSnap.docs
        .map((d) => DriverSettlementVoucher.fromDoc(d.id, d.data()))
        .toList();
    final creditPayments = creditPaymentsSnap.docs
        .map((d) => CreditPaymentVoucher.fromDoc(d.id, d.data()))
        .toList();
    final movements = movementsSnap.docs
        .map((d) => TreasuryMovementVoucher.fromDoc(d.id, d.data()))
        .toList();
    final journal = journalSnap.docs
        .map((d) => JournalEntryRecord.fromDoc(d.id, d.data()))
        .toList();

    // تجميع تسويات السائقين التاريخية
    final driverSettledTotal = <String, double>{};
    final driverShortageTotal = <String, double>{};
    final driverLastSettled = <String, DateTime>{};
    for (final s in settlements) {
      driverSettledTotal[s.driverId] =
          (driverSettledTotal[s.driverId] ?? 0) + s.receivedAmount;
      if (s.varianceAmount < 0) {
        driverShortageTotal[s.driverId] =
            (driverShortageTotal[s.driverId] ?? 0) + s.varianceAmount.abs();
      }
      final prev = driverLastSettled[s.driverId];
      if (prev == null || s.createdAt.isAfter(prev)) {
        driverLastSettled[s.driverId] = s.createdAt;
      }
    }

    // بناء خرائط الملفات
    final driverProfiles = <String, Map<String, dynamic>>{
      for (final d in driversSnap.docs) d.id: {'id': d.id, ...d.data()},
    };
    final merchantProfiles = <String, Map<String, dynamic>>{
      for (final d in merchantsSnap.docs) d.id: {'id': d.id, ...d.data()},
    };

    // فحص الطلبات المُسلّمة لبناء العهدة الفورية عند كل سائق + الذمم الآجلة للتجار
    final driverUnsettledOrders = <String, List<DriverCustodyOrder>>{};
    final merchantDeferredTotals = <String, double>{};
    final merchantDeferredCounts = <String, int>{};
    final merchantLastDeferredAt = <String, DateTime>{};
    final merchantNamesFallback = <String, String>{};
    final driverNamesFallback = <String, String>{};

    double pendingDriverCustody = 0;
    double pendingDriverFees = 0;
    double deliveredCashTotal = 0;
    double deliveredDeferredTotal = 0;

    for (final doc in deliveredOrdersSnap.docs) {
      final o = doc.data();
      final amount = (o['total_amount'] as num?)?.toDouble() ??
          (o['total'] as num?)?.toDouble() ??
          0.0;
      final fee = (o['delivery_fee'] as num?)?.toDouble() ?? 500.0;
      final pm = (o['payment_method']?.toString() ?? 'cash').toLowerCase().trim();
      final isCashSettled = o['cash_settled'] == true;
      final driverId = o['driver_id']?.toString().trim() ?? '';
      final merchantId = o['merchant_id']?.toString().trim() ?? '';
      final storeName =
          (o['store_name'] ?? o['merchant_name'] ?? 'متجر').toString();
      final deliveredAt = AppDateParser.parse(
        o['delivered_at'] ?? o['updated_at'] ?? o['created_at'],
        DateTime.now(),
      );

      if (pm == 'cash') {
        deliveredCashTotal += amount;
        if (driverId.isNotEmpty && !isCashSettled) {
          driverNamesFallback[driverId] =
              o['driver_name']?.toString() ?? 'سائق';
          driverUnsettledOrders.putIfAbsent(driverId, () => []).add(
                DriverCustodyOrder(
                  orderId: doc.id,
                  orderNumber: (o['order_number'] ??
                          o['invoice_number'] ??
                          doc.id.substring(0, 6))
                      .toString(),
                  storeName: storeName,
                  amount: amount,
                  deliveryFee: fee > 0 ? fee : 500.0,
                  deliveredAt: deliveredAt,
                  hasSignature:
                      (o['signature_url']?.toString().trim().isNotEmpty ??
                          false),
                ),
              );
          pendingDriverCustody += amount;
          pendingDriverFees += fee > 0 ? fee : 500.0;
        }
      } else if (pm == 'deferred' || pm == 'credit') {
        deliveredDeferredTotal += amount;
        if (merchantId.isNotEmpty) {
          merchantDeferredTotals[merchantId] =
              (merchantDeferredTotals[merchantId] ?? 0) + amount;
          merchantDeferredCounts[merchantId] =
              (merchantDeferredCounts[merchantId] ?? 0) + 1;
          merchantNamesFallback[merchantId] = storeName;
          final prev = merchantLastDeferredAt[merchantId];
          if (prev == null || deliveredAt.isAfter(prev)) {
            merchantLastDeferredAt[merchantId] = deliveredAt;
          }
        }
      }
    }

    // بناء حسابات عهد السائقين (المسجلين كسائقين + أي سائق/مدير لديه طلبات كاش غير مصفاة)
    final allDriverIds = <String>{
      ...driverProfiles.keys,
      ...driverUnsettledOrders.keys,
    };
    final driverAccounts = allDriverIds.map((dId) {
      final p = driverProfiles[dId];
      final orders = driverUnsettledOrders[dId] ?? [];
      orders.sort((a, b) => b.deliveredAt.compareTo(a.deliveredAt));
      final gross = orders.fold<double>(0, (s, o) => s + o.amount);
      final fees = orders.fold<double>(0, (s, o) => s + o.deliveryFee);
      return DriverCustodyAccount(
        driverId: dId,
        driverName:
            (p?['full_name'] ?? p?['name'] ?? driverNamesFallback[dId] ?? 'سائق')
                .toString(),
        phone: (p?['phone_number']?.toString() ?? '').replaceFirst('+967', '0'),
        isActive: p == null || (p['is_active'] != false && p['is_banned'] != true),
        unsettledOrders: orders,
        grossCodAmount: gross,
        accruedFees: fees,
        lastSettlementAt: driverLastSettled[dId],
        totalSettledHistorical: driverSettledTotal[dId] ?? 0,
        totalShortageHistorical: driverShortageTotal[dId] ?? 0,
      );
    }).toList();

    driverAccounts.sort((a, b) {
      if (a.grossCodAmount != b.grossCodAmount) {
        return b.grossCodAmount.compareTo(a.grossCodAmount);
      }
      return a.driverName.compareTo(b.driverName);
    });

    // حساب الذمم الآجلة لكل تاجر
    final allMerchantIds = <String>{
      ...merchantProfiles.keys,
      ...merchantDeferredTotals.keys,
    };
    double pendingReceivables = 0;
    final merchantReceivables = <MerchantReceivableAccount>[];
    for (final mId in allMerchantIds) {
      final p = merchantProfiles[mId] ?? const <String, dynamic>{};
      final deferredTotal = merchantDeferredTotals[mId] ?? 0;
      final paid = (p['credit_paid'] as num?)?.toDouble() ?? 0.0;
      final outstanding =
          (deferredTotal - paid).clamp(0.0, double.infinity);
      final allowCredit = p['allow_credit'] == true;
      final creditLimit = (p['credit_limit'] as num?)?.toDouble() ?? 0.0;

      if (!allowCredit && deferredTotal == 0 && paid == 0) continue;

      pendingReceivables += outstanding;
      merchantReceivables.add(MerchantReceivableAccount(
        merchantId: mId,
        merchantName: (p['full_name'] ?? 'تاجر').toString(),
        storeName:
            (p['store_name'] ?? merchantNamesFallback[mId] ?? p['full_name'] ?? 'متجر')
                .toString(),
        phone: (p['phone_number']?.toString() ?? '').replaceFirst('+967', '0'),
        allowCredit: allowCredit,
        creditLimit: creditLimit,
        totalDeferredPurchases: deferredTotal,
        totalPaid: paid,
        outstandingBalance: outstanding,
        ordersCount: merchantDeferredCounts[mId] ?? 0,
        lastOrderAt: merchantLastDeferredAt[mId],
        lastPaymentAt: p['last_credit_payment_at'] != null
            ? AppDateParser.parse(p['last_credit_payment_at'])
            : null,
      ));
    }

    merchantReceivables.sort(
      (a, b) => b.outstandingBalance.compareTo(a.outstandingBalance),
    );

    final summary = TreasurySummary(
      cashVaultBalance: (tData['cash_vault_balance'] as num?)?.toDouble() ?? 0,
      bankBalance: (tData['bank_balance'] as num?)?.toDouble() ?? 0,
      totalCustodySettled:
          (tData['total_custody_settled'] as num?)?.toDouble() ?? 0,
      totalDriverFeesPaid:
          (tData['total_driver_fees_paid'] as num?)?.toDouble() ?? 0,
      totalShortages: (tData['total_shortages'] as num?)?.toDouble() ?? 0,
      totalReceivablesCollected:
          (tData['total_receivables_collected'] as num?)?.toDouble() ?? 0,
      totalExpenses: (tData['total_expenses'] as num?)?.toDouble() ?? 0,
      accumulatedRevenue:
          (pData['accumulated_revenue'] as num?)?.toDouble() ?? 0,
      accumulatedProfit:
          (pData['accumulated_profit'] as num?)?.toDouble() ?? 0,
      accumulatedReturns:
          (pData['accumulated_returns'] as num?)?.toDouble() ?? 0,
      cycleProfit: (pData['cycle_profit'] as num?)?.toDouble() ?? 0,
      pendingDriverCustody: pendingDriverCustody,
      pendingDriverFees: pendingDriverFees,
      pendingReceivables: pendingReceivables,
      deliveredCashTotal: deliveredCashTotal,
      deliveredDeferredTotal: deliveredDeferredTotal,
    );

    return AccountantDashboardData(
      summary: summary,
      driverAccounts: driverAccounts,
      merchantReceivables: merchantReceivables,
      settlements: settlements,
      creditPayments: creditPayments,
      movements: movements,
      journal: journal,
    );
  }

  Future<Map<String, dynamic>> settleDriverCustody({
    required String driverId,
    required List<String> orderIds,
    required double receivedAmount,
    required bool deductDriverFees,
    required String depositTarget,
    String notes = '',
  }) async {
    try {
      final callable = _fn.httpsCallable(
        'accountantSettleDriverCustody',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 25)),
      );
      final res = await callable.call({
        'driverId': driverId.trim(),
        'orderIds': orderIds,
        'receivedAmount': receivedAmount,
        'deductDriverFees': deductDriverFees,
        'depositTarget': depositTarget,
        'notes': notes.trim(),
      });
      return Map<String, dynamic>.from(res.data as Map);
    } on FirebaseFunctionsException catch (e) {
      throw StateError(e.message ?? 'فشلت عملية تصفية العهدة في السيرفر');
    }
  }

  Future<Map<String, dynamic>> recordCreditPayment({
    required String merchantId,
    required double amount,
    required String depositTarget,
    String referenceNo = '',
    String notes = '',
  }) async {
    try {
      final callable = _fn.httpsCallable(
        'accountantRecordCreditPayment',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 25)),
      );
      final res = await callable.call({
        'merchantId': merchantId.trim(),
        'amount': amount,
        'depositTarget': depositTarget,
        'referenceNo': referenceNo.trim(),
        'notes': notes.trim(),
      });
      return Map<String, dynamic>.from(res.data as Map);
    } on FirebaseFunctionsException catch (e) {
      throw StateError(e.message ?? 'فشل تسجيل سند السداد في السيرفر');
    }
  }

  Future<Map<String, dynamic>> recordTreasuryMovement({
    required String entryType,
    required double amount,
    String sourceAccount = 'cash_vault',
    String category = 'other',
    String beneficiary = '',
    String notes = '',
  }) async {
    try {
      final callable = _fn.httpsCallable(
        'accountantRecordTreasuryMovement',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 25)),
      );
      final res = await callable.call({
        'entryType': entryType,
        'amount': amount,
        'sourceAccount': sourceAccount,
        'category': category,
        'beneficiary': beneficiary.trim(),
        'notes': notes.trim(),
      });
      return Map<String, dynamic>.from(res.data as Map);
    } on FirebaseFunctionsException catch (e) {
      throw StateError(e.message ?? 'فشل تسجيل الحركة المالية في السيرفر');
    }
  }
}
