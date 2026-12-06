import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../constants/app_colors.dart';
import '../constants/app_adaptive_colors.dart';

class DigitalSignatureDialog extends StatefulWidget {
  final String orderId;
  final String merchantName;

  const DigitalSignatureDialog({
    super.key,
    required this.orderId,
    required this.merchantName,
  });

  static Future<String?> show(BuildContext context,
      {required String orderId, required String merchantName}) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          DigitalSignatureDialog(orderId: orderId, merchantName: merchantName),
    );
  }

  @override
  State<DigitalSignatureDialog> createState() => _DigitalSignatureDialogState();
}

class _DigitalSignatureDialogState extends State<DigitalSignatureDialog> {
  final List<List<Offset>> _strokes = [];
  List<Offset> _currentStroke = [];
  bool _isSaving = false;

  void _onPanStart(DragStartDetails details) {
    setState(() {
      _currentStroke = [details.localPosition];
      _strokes.add(_currentStroke);
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() {
      _currentStroke.add(details.localPosition);
    });
  }

  void _clear() {
    HapticFeedback.lightImpact();
    setState(() {
      _strokes.clear();
      _currentStroke = [];
    });
  }

  Future<void> _saveSignature() async {
    if (_strokes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى التوقيع أولاً في المربع المخصص',
              style: TextStyle(fontFamily: 'Cairo')),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _isSaving = true);

    try {
// 1. توليد صورة التوقيع مع تطبيع الأبعاد لمنع اقتطاع أطراف التوقيع
      double maxX = 360.0;
      double maxY = 180.0;
      for (final stroke in _strokes) {
        for (final p in stroke) {
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy > maxY) maxY = p.dy;
        }
      }
      final double scale =
          (360.0 / maxX < 180.0 / maxY) ? (360.0 / maxX) : (180.0 / maxY);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 360, 180));
      canvas.drawColor(Colors.white, BlendMode.src);
      if (scale < 1.0) {
        canvas.scale(scale, scale);
      }
      final painter = _SignaturePainter(strokes: _strokes);
      painter.paint(canvas, Size(maxX, maxY));
      final picture = recorder.endRecording();
      final img = await picture.toImage(360, 180);
      picture.dispose();
      final pngBytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();

      if (pngBytes == null) throw StateError('فشل معالجة التوقيع');
      // ✅ اقتطاع البايتات الدقيقة لتفادي تلف ترويسة ملف الـ PNG
      final bytes = pngBytes.buffer.asUint8List(
        pngBytes.offsetInBytes,
        pngBytes.lengthInBytes,
      );

      // 2. رفع صورة التوقيع النقطية مباشرة إلى Firebase Storage لتفادي تضخيم مستند Firestore
      final fileName =
          'signature_${widget.orderId}_${DateTime.now().millisecondsSinceEpoch}.png';
      final storageRef =
          FirebaseStorage.instance.ref().child('signatures').child(fileName);

      String? uploadedUrl;
      try {
        await storageRef
            .putData(bytes, SettableMetadata(contentType: 'image/png'))
            .timeout(const Duration(seconds: 8));
        uploadedUrl = await storageRef.getDownloadURL();
      } catch (_) {
        uploadedUrl = null;
      }

      final signatureUrl =
          uploadedUrl ?? 'data:image/png;base64,${base64Encode(bytes)}';

      // الخروج الفوري وإرجاع رابط التوقيع للمسار الرسمي (السيرفر سيتكفل بالربط داخل Transaction التسليم)
      if (mounted) {
        Navigator.of(context).pop(signatureUrl);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر حفظ التوقيع، يرجى المحاولة مرة أخرى',
                style: TextStyle(fontFamily: 'Cairo')),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    return PopScope(
        canPop: !_isSaving,
        child: AlertDialog(
          backgroundColor: context.bgCard,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.draw_rounded,
                    color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'التوقيع الرقمي للاستلام',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: context.textPrimary,
                      ),
                    ),
                    Text(
                      widget.merchantName,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: screenWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'اطلب من التاجر / المستلم التوقيع بإصبعه داخل المربع أدناه لتأكيد استلام الطلب رسمياً:',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: context.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  height: 220,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAFAFA),
                    borderRadius: BorderRadius.circular(16),
                    border:
                        Border.all(color: context.borderColor, width: 1.5),
                  ),
                  child: GestureDetector(
                    onPanStart: _onPanStart,
                    onPanUpdate: _onPanUpdate,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: CustomPaint(
                        painter: _SignaturePainter(strokes: _strokes),
                        size: const Size(double.infinity, 220),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: _isSaving ? null : _clear,
              icon: const Icon(Icons.cleaning_services_rounded,
                  size: 16, color: Colors.grey),
              label: const Text('مسح',
                  style: TextStyle(fontFamily: 'Cairo', color: Colors.grey)),
            ),
            TextButton(
              onPressed: _isSaving ? null : () => Navigator.pop(context),
              child: const Text('إلغاء',
                  style: TextStyle(fontFamily: 'Cairo', color: Colors.grey)),
            ),
            ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveSignature,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded, size: 18),
              label: Text(_isSaving ? 'جاري الحفظ...' : 'اعتماد التوقيع',
                  style: const TextStyle(
                      fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ));
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  _SignaturePainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.5;

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(
          stroke.first,
          paint.strokeWidth / 2,
          paint..style = PaintingStyle.fill,
        );
      } else {
        paint.style = PaintingStyle.stroke;
        for (int i = 0; i < stroke.length - 1; i++) {
          canvas.drawLine(stroke[i], stroke[i + 1], paint);
        }
      }
    }
  }

  // 🚀 إرجاع true حتماً لضمان رسم كل نقطة ولمسة لحظياً تحت إصبع المستخدم بدون شاشة بيضاء
  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
