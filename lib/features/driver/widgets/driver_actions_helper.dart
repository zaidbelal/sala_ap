import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';

/// أدوات تواصل وملاحة موحدة للسائق (اتصال مباشر، واتساب، نسخ، ملاحة GPS)
class DriverActionsHelper {
  DriverActionsHelper._();

  static String normalizeYemenPhone(String rawPhone) {
    var digits = ArabicNormalizer.normalizeDigits(rawPhone)
        .replaceAll(RegExp(r'[^\d]'), '');
    if (digits.startsWith('00')) {
      digits = digits.substring(2);
    }
    if (digits.startsWith('0') && digits.length == 10) {
      return '967${digits.substring(1)}';
    }
    if (digits.length == 9 && digits.startsWith('7')) {
      return '967$digits';
    }
    return digits;
  }

  static Future<void> callPhone(BuildContext context, String rawPhone) async {
    final clean = ArabicNormalizer.normalizeDigits(rawPhone)
        .replaceAll(RegExp(r'[^\d+]'), '');
    if (clean.isEmpty) return;
    HapticFeedback.lightImpact();
    final uri = Uri(scheme: 'tel', path: clean);
    try {
      final launched = await launchUrl(uri);
      if (!launched && context.mounted) {
        await copyPhone(context, rawPhone);
      }
    } catch (_) {
      if (context.mounted) {
        await copyPhone(context, rawPhone);
      }
    }
  }

  static Future<void> openWhatsApp(BuildContext context, String rawPhone,
      {String? orderNum}) async {
    final waPhone = normalizeYemenPhone(rawPhone);
    if (waPhone.isEmpty) return;
    HapticFeedback.lightImpact();
    final msg = orderNum != null && orderNum.isNotEmpty
        ? 'السلام عليكم، أنا مندوب التوصيل من تطبيق وصًال بخصوص الطلب #$orderNum'
        : 'السلام عليكم، أنا مندوب التوصيل من تطبيق وصًال';
    final uri = Uri.parse('https://wa.me/$waPhone?text=${Uri.encodeComponent(msg)}');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر فتح تطبيق واتساب',
                style: TextStyle(fontFamily: 'Cairo')),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {}
  }

  static Future<void> copyPhone(BuildContext context, String rawPhone) async {
    await Clipboard.setData(ClipboardData(text: rawPhone));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم نسخ الرقم', style: TextStyle(fontFamily: 'Cairo')),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 1),
      ),
    );
  }

  static Future<void> launchGpsNavigation(
    BuildContext context, {
    double? lat,
    double? lng,
    String? address,
  }) async {
    final hasCoords = lat != null && lng != null;
    final cleanAddress = address?.trim() ?? '';
    if (!hasCoords && cleanAddress.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لا تتوفر إحداثيات أو عنوان لهذا الطلب',
                style: TextStyle(fontFamily: 'Cairo')),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    HapticFeedback.lightImpact();
    final isIOS = Theme.of(context).platform == TargetPlatform.iOS;
    final String urlString;
    if (hasCoords) {
      urlString = isIOS ? 'maps://?q=$lat,$lng' : 'geo:$lat,$lng?q=$lat,$lng';
    } else {
      final encoded = Uri.encodeComponent(cleanAddress);
      urlString = isIOS ? 'maps://?q=$encoded' : 'geo:0,0?q=$encoded';
    }

    final uri = Uri.parse(urlString);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        final queryParam = hasCoords ? '$lat,$lng' : cleanAddress;
        final fallbackUrl = Uri.https('www.google.com', '/maps/search/',
            {'api': '1', 'query': queryParam});
        await launchUrl(fallbackUrl, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }
}
