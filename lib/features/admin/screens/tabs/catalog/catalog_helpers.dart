import 'dart:async';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';

class ArabicDigitsInputFormatter extends TextInputFormatter {
  final bool allowDecimal;
  const ArabicDigitsInputFormatter({this.allowDecimal = true});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final rawOffset =
        newValue.selection.baseOffset.clamp(0, newValue.text.length);
    final textBeforeCursor =
        ArabicNormalizer.normalizeDigits(newValue.text.substring(0, rawOffset));
    final validCharsBeforeCursor = textBeforeCursor
        .replaceAll(allowDecimal ? RegExp(r'[^0-9.]') : RegExp(r'[^0-9]'), '')
        .length;

    final normalizedNew = ArabicNormalizer.normalizeDigits(newValue.text);
    var text = normalizedNew.replaceAll(
      allowDecimal ? RegExp(r'[^0-9.]') : RegExp(r'[^0-9]'),
      '',
    );
    if (allowDecimal) {
      final firstDot = text.indexOf('.');
      if (firstDot != -1) {
        text = text.substring(0, firstDot + 1) +
            text.substring(firstDot + 1).replaceAll('.', '');
      }
    }
    final newOffset = validCharsBeforeCursor.clamp(0, text.length);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }
}

double? parseSizeMlFromText(String rawText) {
  final clean = ArabicNormalizer.normalizeDigits(rawText).trim();
  if (clean.isEmpty) return null;
  final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(clean);
  if (match == null) return null;
  final rawNum = double.tryParse(match.group(1)!);
  if (rawNum == null) return null;
  final lower = clean.toLowerCase();
  if (lower.contains('لتر') ||
      lower.contains('liter') ||
      lower.contains('litre') ||
      RegExp(r'\bl\b').hasMatch(lower)) {
    return rawNum * 1000;
  }
  return rawNum;
}

// ════════════════════════════════════════
// اختيار صورة مضغوطة (يمنع تجميد المتصفح)
// ════════════════════════════════════════
Future<(XFile?, Uint8List?)> pickCatalogImage() async {
  final picked = await ImagePicker().pickImage(
    source: ImageSource.gallery,

    // ضغط وتصغير قوي للصورة
    maxWidth: 400,
    maxHeight: 400,
    imageQuality: 45,
  );

  if (picked == null) {
    return (null, null);
  }

  final bytes = await picked.readAsBytes();

  return (picked, bytes);
}

// ════════════════════════════════════════
// رفع الصورة مع فحص الحجم
// ════════════════════════════════════════
Future<String?> uploadCatalogImage(XFile file) async {
  final bytes = await file.readAsBytes();

  if (bytes.lengthInBytes > 3 * 1024 * 1024) {
    throw Exception('الصورة أكبر من 3MB');
  }

  final ext = file.name.split('.').last.toLowerCase();
  final safeExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
  final contentType =
      safeExt == 'jpg' || safeExt == 'jpeg' ? 'image/jpeg' : 'image/$safeExt';
  final nonce = DateTime.now().microsecondsSinceEpoch.toString();
  final fileName = 'catalog_${nonce}_${file.name.hashCode.abs()}.$safeExt';

  final ref = FirebaseStorage.instance.ref().child('images').child(fileName);
  try {
    final snapshot = await ref
        .putData(
          bytes,
          SettableMetadata(contentType: contentType),
        )
        .timeout(const Duration(seconds: 15));

    if (snapshot.state != TaskState.success) {
      throw Exception('لم يكتمل رفع الصورة إلى Firebase Storage');
    }

    final downloadUrl =
        await snapshot.ref.getDownloadURL().timeout(const Duration(seconds: 6));

    if (downloadUrl.isEmpty) {
      throw Exception('لم يتم إنشاء رابط الصورة');
    }

    return downloadUrl;
  } on FirebaseException catch (e) {
    if (kDebugMode) {
      debugPrint('❌ فشل Firebase Storage: ${e.code} - ${e.message}');
    }
    rethrow;
  }
}

// ════════════════════════════════════════
// حوار تأكيد الحذف المُحسَّن
// ════════════════════════════════════════
Future<bool> confirmDelete(
  BuildContext context,
  String name, {
  String? warning,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 0,
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: ctx.bgCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: ctx.borderColor),
          boxShadow: [
            BoxShadow(
                color: Colors.red.withValues(alpha: 0.12),
                blurRadius: 30,
                offset: const Offset(0, 10)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.delete_forever_rounded,
                  color: Colors.red, size: 32),
            ),
            const SizedBox(height: 16),
            Text('تأكيد الحذف',
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: ctx.textPrimary)),
            const SizedBox(height: 8),
            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    color: ctx.textSecondary,
                    height: 1.6),
                children: [
                  const TextSpan(text: 'هل تريد حذف '),
                  TextSpan(
                    text: '"$name"',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: ctx.textPrimary),
                  ),
                  const TextSpan(text: ' نهائياً؟\nلا يمكن التراجع عن هذا.'),
                ],
              ),
            ),
            if (warning != null && warning.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border:
                      Border.all(color: Colors.red.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.red, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        warning,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.red,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: BorderSide(color: ctx.borderColor),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('إلغاء',
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          color: ctx.textSecondary,
                          fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('حذف',
                      style: TextStyle(
                          fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ],
        ),
      ),
    ),
  );
  return result ?? false;
}

// ════════════════════════════════════════
// ديكور حقول الإدخال
// ════════════════════════════════════════
InputDecoration catalogInputDec(String hint, [BuildContext? context]) =>
    InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
          fontFamily: 'Cairo',
          color: context?.textHint ?? const Color(0xFFAAAAAA),
          fontSize: 13),
      filled: true,
      fillColor: context?.bgInput ?? const Color(0xFFF8FAFB),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide:
            BorderSide(color: const Color(0xFF1B8E3D).withValues(alpha: 0.5)),
      ),
    );
