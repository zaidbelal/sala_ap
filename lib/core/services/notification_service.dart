import 'dart:async'; // ✅ مطلوب لـ StreamSubscription
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart'; // ✅ جديد
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'local_storage.dart';

// ══ معالج الإشعارات في الخلفية (خارج الكلاس) ══

class NotificationService {
  Future<void> detachTokenFromFirestore(String? userId) async {
    pendingRoute = null;
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    await _onMessageSub?.cancel();
    _onMessageSub = null;
    await _onMessageOpenedSub?.cancel();
    _onMessageOpenedSub = null;
    final navContext = navigatorKey.currentContext;
    if (navContext != null && navContext.mounted) {
      ScaffoldMessenger.maybeOf(navContext)?.clearSnackBars();
    }
    // 🚀 فك الاشتراك من قنوات البث الجماعي عند تسجيل الخروج مع حماية المهلة
    try {
      await Future.wait([
        _messaging.unsubscribeFromTopic('all'),
        _messaging.unsubscribeFromTopic('merchants'),
        _messaging.unsubscribeFromTopic('drivers'),
        _messaging.unsubscribeFromTopic('admins'),
      ]).timeout(const Duration(seconds: 2));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[NotificationService] topic unsubscribe failed: $e');
      }
    }

    if (userId != null && userId.trim().isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('profiles')
            .doc(userId)
            .update({
          'fcm_token': FieldValue.delete(),
          'token_updated_at': FieldValue.serverTimestamp(),
        }).timeout(const Duration(seconds: 6));
      } catch (error) {
        if (kDebugMode) {
          debugPrint('Failed to detach FCM token: $error');
        }
      }
    }

    // 🔒 مسح وحذف التوكن محلياً مع مهلة كافية لشبكات الجوال
    try {
      await _messaging.deleteToken().timeout(const Duration(seconds: 5));
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Failed to delete device FCM token: $error');
      }
    }
  }

  NotificationService._();
  static final instance = NotificationService._();

  final _messaging = FirebaseMessaging.instance;
  final _localNotif = FlutterLocalNotificationsPlugin();

  // ✅ نمنع تسرّب الذاكرة — نحفظ الـ subscription ونلغيه عند إعادة التهيئة
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onMessageOpenedSub;
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static String? pendingRoute;
  static bool isSplashActive = false;

  // ── تهيئة المكتبة المحلية مع فرض تشغيل صوت الإشعار الرسمي لأندرويد ──
  Future<void> initLocalNotifications({bool isBackground = false}) async {
    // 🚀 القناة الرسمية للطلبات العامة (متطابقة تماماً مع السيرفر)
    const ordersChannel = AndroidNotificationChannel(
      'wissal_orders_channel_v3',
      'طلبات وصًال',
      description: 'إشعارات الطلبات وتحديثات الحالة والمرتجعات',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      enableLights: true,
    );

    // 🚀 قناة إشعارات السائقين المعتمدة (متطابقة تماماً مع السيرفر)
    const driverChannel = AndroidNotificationChannel(
      'wissal_orders_channel',
      'طلبات السائقين',
      description: 'إشعارات الطلبات الجديدة للسائق مع الرنين',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      sound: RawResourceAndroidNotificationSound('wissal_notification'),
    );
    final androidPlugin = _localNotif.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(ordersChannel);
    await androidPlugin?.createNotificationChannel(driverChannel);

    // طلب الإذن فقط أثناء تشغيل التطبيق في الواجهة وليس في الـ Isolate الخلفي
    if (!isBackground) {
      try {
        await androidPlugin?.requestNotificationsPermission();
      } catch (_) {}
    }

    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      ),
    );

    await _localNotif.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onTap,
    );
  }

  Future<void> init() async {
    try {
      // طلب الإذن لمرة واحدة فقط مع مهلة أمان صارمة لمنع التعليق على الأجهزة بدون خدمات Google
      await _messaging
          .requestPermission(
            alert: true,
            badge: true,
            sound: true,
          )
          .timeout(const Duration(seconds: 4));

      await _messaging
          .setForegroundNotificationPresentationOptions(
            alert: true,
            badge: true,
            sound: true,
          )
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    // 2. تهيئة المكتبة المحلية
    await initLocalNotifications();

    // 3. معالجة FCM
    await _onMessageSub?.cancel();
    await _onMessageOpenedSub?.cancel();
    _onMessageSub = FirebaseMessaging.onMessage.listen(showNotification);
    _onMessageOpenedSub =
        FirebaseMessaging.onMessageOpenedApp.listen(_handleFcmTap);

    // معالجة الإشعار السحابي مع حماية المهلة
    try {
      final initial = await _messaging
          .getInitialMessage()
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
      if (initial != null) {
        _handleFcmTap(initial);
      }
    } catch (_) {}

    // معالجة الإشعار المحلي مع حماية المهلة
    try {
      final launchDetails = await _localNotif
          .getNotificationAppLaunchDetails()
          .timeout(const Duration(seconds: 2), onTimeout: () => null);
      if (launchDetails != null && launchDetails.didNotificationLaunchApp) {
        final payload = launchDetails.notificationResponse?.payload;
        if (payload != null && payload.isNotEmpty) {
          _navigateTo(payload);
        }
      }
    } catch (_) {}
  }

// ══ عرض إشعار من Firebase FCM مع الصوت والاهتزاز الافتراضي ══
  Future<void> showNotification(RemoteMessage message) async {
    final title =
        message.notification?.title ?? message.data['title']?.toString();
    final body = message.notification?.body ?? message.data['body']?.toString();

    if (title == null && body == null) return;
    // iOS يعرض إشعار الـ notification تلقائياً في الواجهة، فلا نكرره محلياً
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        message.notification != null) {
      return;
    }
    final type = message.data['type']?.toString() ?? '';
    final isUrgentAlert = type == 'new_order' || type == 'return_request';
    final channelId =
        isUrgentAlert ? 'wissal_orders_channel' : 'wissal_orders_channel_v3';
    final channelName = isUrgentAlert ? 'طلبات السائقين والإدارة' : 'طلبات وصًال';
    final sound = isUrgentAlert
        ? const RawResourceAndroidNotificationSound('wissal_notification')
        : null;

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: isUrgentAlert
          ? 'إشعارات الطلبات الجديدة والمرتجعات للسائق والإدارة مع الرنين'
          : 'إشعارات الطلبات وتحديثات الحالة والمرتجعات',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      sound: sound,
      enableVibration: true,
      visibility: NotificationVisibility.public,
      audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
      styleInformation: BigTextStyleInformation(body ?? ''),
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    await _localNotif.show(
      message.hashCode,
      title,
      body,
      NotificationDetails(android: androidDetails, iOS: iosDetails),
      payload: _routeFromData(message.data),
    );
  }

// ══ عرض إشعار محلي مع الصوت والاهتزاز الفوري ══
  Future<void> showLocalNotification({
    required String title,
    required String body,
    String? payload,
    String channelId = 'wissal_orders_channel_v3',
    String channelName = 'طلبات وصًال',
    String? channelDescription,
    RawResourceAndroidNotificationSound? sound,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription:
          channelDescription ?? 'إشعارات الطلبات وتحديثات الحالة والمرتجعات',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      sound: sound,
      visibility: NotificationVisibility.public,
      audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
      styleInformation: BigTextStyleInformation(body),
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    await _localNotif.show(
      DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title,
      body,
      NotificationDetails(android: androidDetails, iOS: iosDetails),
      payload: payload,
    );
  }

  // ✅ إصلاح: تنقل حقيقي عند الضغط على الإشعار المحلي
  void _onTap(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    _navigateTo(payload);
  }

  // ✅ إصلاح: تنقل حقيقي عند الضغط على إشعار FCM
  void _handleFcmTap(RemoteMessage message) {
    // 🚀 التوجيه الديناميكي وفق رتبة الحساب النشط لمنع توجيه الأدمن أو السائق لمسار التاجر
    final route = _routeFromData(message.data);
    if (route.isEmpty) return;
    _navigateTo(route);
  }

  void _navigateTo(String route) {
    if (route.isEmpty) return;

    // حفظ المسار لتقوم شاشة البداية بالانتقال إليه بأمان بعد فحص المصادقة والجلسة
    if (!AppStorage.isLoggedIn || isSplashActive) {
      pendingRoute = route;
      return;
    }

    final context = navigatorKey.currentContext;
    if (context == null) {
      pendingRoute = route;
      return;
    }

    try {
      context.go(route);
    } catch (error) {
      pendingRoute = route;
    }
  }

  String _routeFromData(Map<String, dynamic> data) {
    final type = data['type'] as String? ?? '';
    final bool isAccountant =
        AppStorage.isInitialized && AppStorage.isAccountant;
    final bool hasAdmin = AppStorage.isInitialized && AppStorage.hasAdminAccess;
    final bool isDriver = AppStorage.isInitialized && AppStorage.isDriver;
    final String adminHome = isAccountant ? '/accountant' : '/admin';

    return switch (type) {
      'new_order' => isDriver ? '/driver' : adminHome,
      'order_status' =>
        hasAdmin ? adminHome : (isDriver ? '/driver' : '/merchant'),
      'return_request' => hasAdmin ? adminHome : '/merchant',
      'notification' => '/notifications',
      _ => hasAdmin ? adminHome : (isDriver ? '/driver' : '/merchant'),
    };
  }

  // ══ الحصول على FCM Token وحفظه في Firestore ══
  Future<String?> getToken() => _messaging.getToken();

  Future<void> saveTokenToFirestore(String userId) async {
    try {
      // ✅ إعادة ربط مستمعات الإشعارات في الواجهة فور تسجيل الدخول حتى لو تم تسجيل خروج مسبقاً
      _onMessageSub ??= FirebaseMessaging.onMessage.listen(showNotification);
      _onMessageOpenedSub ??=
          FirebaseMessaging.onMessageOpenedApp.listen(_handleFcmTap);

      // على نظام iOS ننتظر تأكيد اتصال الجهاز بسيرفرات Apple APNs أولاً
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        String? apnsToken = await _messaging.getAPNSToken();
        int attempts = 0;
        while (apnsToken == null && attempts < 10) {
          await Future.delayed(const Duration(milliseconds: 500));
          apnsToken = await _messaging.getAPNSToken();
          attempts++;
        }
      }

      // زيادة المهلة إلى 15 ثانية لتغطية الوقت الذي يقرأ فيه المستخدم نافذة "السماح بالإشعارات"
      final token = await _messaging
          .getToken()
          .timeout(const Duration(seconds: 15), onTimeout: () => null);
      if (token == null || userId.isEmpty) return;
      try {
        await _messaging
            .subscribeToTopic('all')
            .timeout(const Duration(seconds: 2));
        final role = AppStorage.normalizedUserRole;
        final bool hasAdmin =
            AppStorage.isInitialized && AppStorage.hasAdminAccess;
        String? targetTopic;
        if (role == 'merchant') {
          targetTopic = 'merchants';
        } else if (role == 'driver') {
          targetTopic = 'drivers';
        } else if (hasAdmin ||
            ['admin', 'super_admin', 'warehouse_manager', 'accountant']
                .contains(role)) {
          targetTopic = 'admins';
        }
        for (final topic in const ['merchants', 'drivers', 'admins']) {
          if (topic != targetTopic) {
            await _messaging
                .unsubscribeFromTopic(topic)
                .timeout(const Duration(seconds: 2))
                .catchError((_) {});
          }
        }
        if (targetTopic != null) {
          await _messaging
              .subscribeToTopic(targetTopic)
              .timeout(const Duration(seconds: 2));
        }
      } catch (e) {
        // محاولة بديلة في الخلفية (Fire and Forget) لضمان عدم الفشل الصامت
        Future.delayed(const Duration(seconds: 10), () {
          _messaging.subscribeToTopic('all').catchError((_) {});
          final role = AppStorage.normalizedUserRole;
          final bool hasAdmin = AppStorage.isInitialized && AppStorage.hasAdminAccess;
          if (role == 'merchant') {
            _messaging.subscribeToTopic('merchants').catchError((_) {});
          } else if (role == 'driver') {
            _messaging.subscribeToTopic('drivers').catchError((_) {});
          } else if (hasAdmin || ['admin', 'super_admin', 'warehouse_manager', 'accountant'].contains(role)) {
            _messaging.subscribeToTopic('admins').catchError((_) {});
          }
        });
        if (kDebugMode) {
          debugPrint('[NotificationService] topic subscribe failed: $e');
        }
      }
      await FirebaseFirestore.instance
          .collection('profiles')
          .doc(userId)
          .update({
        'fcm_token': token,
        'token_updated_at': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 3));
      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = _messaging.onTokenRefresh.listen((newToken) async {
        try {
          final currentActiveUid = AppStorage.userId;
          if (currentActiveUid == null || currentActiveUid != userId) return;
          await FirebaseFirestore.instance
              .collection('profiles')
              .doc(currentActiveUid)
              .update({
            'fcm_token': newToken,
            'token_updated_at': FieldValue.serverTimestamp(),
          });
        } catch (e) {
          if (kDebugMode) debugPrint('❌ onTokenRefresh update: $e');
        }
      });
    } catch (e) {
      if (kDebugMode) debugPrint('❌ saveTokenToFirestore: $e');
    }
  }
}
