import 'package:flutter_test/flutter_test.dart';
import 'package:wissal/features/merchant/ledger/models/ledger_customer.dart';
import 'package:wissal/features/merchant/ledger/models/ledger_entry.dart';
import 'package:wissal/features/merchant/ledger/models/ledger_item.dart';
import 'package:wissal/features/merchant/ledger/models/ledger_summary.dart';

void main() {
  group('LedgerCustomer Comprehensive Tests', () {
    test('Correctly handles customer with no credit limit', () {
      const customer = LedgerCustomer(
        id: 'c1',
        merchantId: 'm1',
        name: 'أحمد علي',
        creditLimit: 0,
        currentBalance: 5000,
      );

      expect(customer.isOverLimit, false);
      expect(customer.remainingCredit, 0.0);
      expect(customer.creditUsageRatio, 0.0);
    });

    test('Correctly detects customer under credit limit', () {
      const customer = LedgerCustomer(
        id: 'c2',
        merchantId: 'm1',
        name: 'سالم محمد',
        creditLimit: 10000,
        currentBalance: 4000,
      );

      expect(customer.isOverLimit, false);
      expect(customer.remainingCredit, 6000.0);
      expect(customer.creditUsageRatio, 0.4);
    });

    test('Correctly detects customer over credit limit', () {
      const customer = LedgerCustomer(
        id: 'c3',
        merchantId: 'm1',
        name: 'خالد عمر',
        creditLimit: 10000,
        currentBalance: 12500,
      );

      expect(customer.isOverLimit, true);
      expect(customer.remainingCredit, 0.0);
      expect(customer.creditUsageRatio, 1.25);
    });

    test('Handles negative balance (prepaid/credit) safely', () {
      const customer = LedgerCustomer(
        id: 'c4',
        merchantId: 'm1',
        name: 'ياسر فارع',
        creditLimit: 5000,
        currentBalance: -1500,
      );

      expect(customer.isOverLimit, false);
      expect(customer.remainingCredit, 6500.0);
      expect(customer.creditUsageRatio, 0.0);
    });

    test('copyWith works immutably', () {
      const original = LedgerCustomer(
        id: 'c5',
        merchantId: 'm1',
        name: 'جمال حسن',
        currentBalance: 1000,
      );

      final updated = original.copyWith(currentBalance: 2500, name: 'جمال حسن المعدل');
      expect(updated.currentBalance, 2500);
      expect(updated.name, 'جمال حسن المعدل');
      expect(original.currentBalance, 1000);
    });
  });

  group('LedgerItem & LedgerEntry Tests', () {
    test('LedgerItem computes subtotal and serialization properly', () {
      const item = LedgerItem(
        productId: 'p1',
        name: 'أرز الشعلان 10كجم',
        quantity: 3,
        unitLabel: 'كيس',
        unitPrice: 12000,
        subtotal: 36000,
      );

      expect(item.subtotal, 36000);
      final map = item.toMap();
      expect(map['product_id'], 'p1');
      expect(map['quantity'], 3);
      expect(map['unit_price'], 12000);
      expect(map['subtotal'], 36000);

      final fromMap = LedgerItem.fromMap(map);
      expect(fromMap.productId, 'p1');
      expect(fromMap.subtotal, 36000);
    });

    test('LedgerEntry handles debt vs payment type checks', () {
      final debtEntry = LedgerEntry(
        id: 'e1',
        merchantId: 'm1',
        customerId: 'c1',
        type: 'debt',
        amount: 5000,
        balanceAfter: 5000,
      );

      expect(debtEntry.isDebt, true);
      expect(debtEntry.isPayment, false);
      expect(debtEntry.typeLabel, 'دين مشتريات');

      final paymentEntry = LedgerEntry(
        id: 'e2',
        merchantId: 'm1',
        customerId: 'c1',
        type: 'payment',
        amount: 2000,
        balanceAfter: 3000,
      );

      expect(paymentEntry.isDebt, false);
      expect(paymentEntry.isPayment, true);
      expect(paymentEntry.typeLabel, 'سداد نقدي (كاش)');
    });
  });

  group('LedgerSummary Tests', () {
    test('LedgerSummary parses and serializes correctly', () {
      final summary = LedgerSummary(
        merchantId: 'm_store',
        totalMarketDebt: 250000.75,
        debtorsCount: 14,
      );

      expect(summary.totalMarketDebt, 250000.75);
      expect(summary.debtorsCount, 14);

      final map = summary.toMap();
      expect(map['merchant_id'], 'm_store');
      expect(map['total_market_debt'], 250000.75);
      expect(map['debtors_count'], 14);

      final parsed = LedgerSummary.fromMap('m_store', map);
      expect(parsed.totalMarketDebt, 250000.75);
      expect(parsed.debtorsCount, 14);
    });
  });
}
