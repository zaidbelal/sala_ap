import 'package:flutter/material.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'package:wissal/core/services/local_storage.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import 'driver_order_detail_screen.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/features/merchant/orders/services/orders_service.dart';

class DriverHistoryScreen extends StatefulWidget {
  const DriverHistoryScreen({super.key});

  @override
  State<DriverHistoryScreen> createState() => _DriverHistoryScreenState();
}

class _DriverHistoryScreenState extends State<DriverHistoryScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _orders = [];
  String _query = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final driverId = AppStorage.userId ?? '';
      final docs = await OrdersService.getDriverHistory(driverId);
      if (mounted) {
        setState(() {
          _orders = docs;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'تعذر تحميل سجل الرحلات، تحقق من اتصال الإنترنت';
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filteredOrders {
    if (_query.trim().isEmpty) return _orders;
    final tokens = ArabicNormalizer.tokenize(_query);
    final normQ = ArabicNormalizer.normalize(_query);
    final digitQ = ArabicNormalizer.normalizeDigits(_query).trim();
    return _orders.where((o) {
      final name = '${o['store_name'] ?? ''} ${o['merchant_name'] ?? ''} ${o['customer_name'] ?? ''}';
      final numStr =
          '${o['order_number'] ?? ''} ${o['invoice_number'] ?? ''}';
      final nameMatch = tokens.isNotEmpty
          ? ArabicNormalizer.matches(name, tokens)
          : ArabicNormalizer.normalize(name).contains(normQ);
      final numMatch = digitQ.isNotEmpty &&
          ArabicNormalizer.normalizeDigits(numStr).contains(digitQ);
      return nameMatch || numMatch;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filteredOrders;

    return Scaffold(
      backgroundColor: context.bgPage,
      appBar: AppBar(
        title: Text('سجل الرحلات المكتملة',
            style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w800,
                color: context.textPrimary)),
        backgroundColor: context.bgHeader,
        elevation: 0,
        centerTitle: true,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wifi_off_rounded,
                            size: 48, color: Colors.red),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 14,
                            color: context.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _loadHistory,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('إعادة المحاولة',
                              style: TextStyle(fontFamily: 'Cairo')),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    if (_orders.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _query = v),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 13,
                            color: context.textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'ابحث باسم التاجر أو رقم الطلب...',
                            hintStyle: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: context.textHint,
                            ),
                            prefixIcon: const Icon(Icons.search_rounded,
                                color: AppColors.primary, size: 20),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _query = '');
                                    },
                                    icon: const Icon(Icons.close_rounded,
                                        size: 18),
                                  )
                                : null,
                            filled: true,
                            fillColor: context.bgCard,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide:
                                  BorderSide(color: context.borderColor),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide:
                                  BorderSide(color: context.borderColor),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: visible.isEmpty
                          ? Center(
                              child: Text(
                                _orders.isEmpty
                                    ? 'لا يوجد سجل طلبات مكتملة بعد'
                                    : 'لا توجد نتائج مطابقة للبحث',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  color: context.textSecondary,
                                ),
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _loadHistory,
                              color: AppColors.primary,
                              child: ListView.builder(
                                padding: const EdgeInsets.all(16),
                                itemCount: visible.length,
                                itemBuilder: (context, index) {
                                  final data = visible[index];
                                  final merchantName = data['store_name'] ??
                                      data['merchant_name'] ??
                                      data['customer_name'] ??
                                      'عميل';
                                  final total =
                                      (data['total_amount'] as num?)?.toDouble() ??
                                          (data['total'] as num?)?.toDouble() ??
                                          0.0;
                                  final fee =
                                      (data['delivery_fee'] as num?)?.toDouble() ??
                                          0.0;
                                  final orderNum = (data['order_number'] ??
                                          data['invoice_number'] ??
                                          '')
                                      .toString();
                                  final dateStr = AppDateParser.formatDate(
                                    data['delivered_at'] ?? data['created_at'],
                                    includeTime: true,
                                  );

                                  return Card(
                                    color: context.bgCard,
                                    margin: const EdgeInsets.only(bottom: 12),
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        side: BorderSide(
                                            color: context.borderColor)),
                                    child: ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 6),
                                      onTap: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              DriverOrderDetailScreen(
                                            orderId: data['id'] as String,
                                            data: data,
                                            onAction: (_, __, ___,
                                                    {skipConfirm = false}) async =>
                                                true,
                                          ),
                                        ),
                                      ),
                                      leading: CircleAvatar(
                                        backgroundColor: AppColors.primary
                                            .withValues(alpha: 0.14),
                                        child: const Icon(Icons.check_rounded,
                                            color: AppColors.primary),
                                      ),
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              merchantName.toString(),
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontWeight: FontWeight.w700,
                                                color: context.textPrimary,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (orderNum.isNotEmpty)
                                            Text(
                                              '#$orderNum',
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 11,
                                                color: context.textSecondary,
                                              ),
                                            ),
                                        ],
                                      ),
                                      subtitle: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const SizedBox(height: 2),
                                          Row(
                                            children: [
                                              Text(
                                                '${total.toStringAsFixed(0)} ر.ي',
                                                style: const TextStyle(
                                                  fontFamily: 'Cairo',
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              if (fee > 0) ...[
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: Colors.teal
                                                        .withValues(alpha: 0.12),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: Text(
                                                    'أجرتك: ${fee.toStringAsFixed(0)} ر.ي',
                                                    style: const TextStyle(
                                                      fontFamily: 'Cairo',
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.teal,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            dateStr,
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 10,
                                              color: context.textHint,
                                            ),
                                          ),
                                        ],
                                      ),
                                      trailing: Icon(
                                        Icons.arrow_forward_ios_rounded,
                                        size: 14,
                                        color: context.iconSecondary,
                                      ),
                                    ),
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
