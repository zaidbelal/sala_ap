import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/services/local_storage.dart';
import 'package:wissal/core/services/realtime_hub.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:wissal/features/auth/login/services/auth_service.dart';
import 'dart:async';

enum SessionResult {
  merchant,
  admin,
  accountant,
  driver,
  pending,
  unauthenticated,
}

final sessionCheckerProvider = FutureProvider<SessionResult>((ref) async {
  return SessionChecker.check();
});

class SessionChecker {
  SessionChecker._();

  static SessionResult localSessionResult() {
    if (!AppStorage.isLoggedIn || AppStorage.userId == null) {
      return SessionResult.unauthenticated;
    }

    if (AppStorage.isBanned) {
      return SessionResult.unauthenticated;
    }

    if (!AppStorage.isActive) {
      return SessionResult.pending;
    }

    switch (AppStorage.normalizedUserRole) {
      case 'accountant':
        return SessionResult.accountant;

      case 'admin':
      case 'super_admin':
      case 'warehouse_manager':
        return SessionResult.admin;

      case 'driver':
        return SessionResult.driver;

      case 'merchant':
      default:
        return SessionResult.merchant;
    }
  }

  static Future<SessionResult> check() async {
    final sessionFuture = _checkSession();
    final minimumSplashDuration = Future<void>.delayed(
      const Duration(milliseconds: 600),
    );

    final result = await sessionFuture;
    await minimumSplashDuration;
    return result;
  }

  static Future<SessionResult> _checkSession() async {
    final userId = AppStorage.userId;

    // إذا لم يكن مسجلاً محلياً إطلاقاً
    if (!AppStorage.isLoggedIn || userId == null || userId.trim().isEmpty) {
      return SessionResult.unauthenticated;
    }

    // فحص محلي فوري لتسريع فتح التطبيق وعدم حجب المستخدم
    if (AppStorage.isBanned) {
      return SessionResult.unauthenticated;
    }

    final firebaseUser = FirebaseAuth.instance.currentUser;
    if (firebaseUser == null || firebaseUser.uid != userId) {
      return SessionResult.unauthenticated;
    }
    try {
      var doc = await FirebaseFirestore.instance
          .collection('profiles')
          .doc(userId)
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(const Duration(seconds: 3));

      var tokenResult = await firebaseUser.getIdTokenResult(true);
      var verifiedRole =
          (tokenResult.claims?['role'] as String?)?.trim().toLowerCase();

      final expectedDocRole =
          (doc.data()?['role'] as String?)?.trim().toLowerCase() ?? 'merchant';

      if (!doc.exists ||
          verifiedRole == null ||
          verifiedRole != expectedDocRole) {
        try {
          await FirebaseFunctions.instanceFor(region: 'us-central1')
              .httpsCallable(
                'syncPhoneAuthProfile',
                options:
                    HttpsCallableOptions(timeout: const Duration(seconds: 6)),
              )
              .call();
          doc = await FirebaseFirestore.instance
              .collection('profiles')
              .doc(userId)
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 4));
          tokenResult = await firebaseUser.getIdTokenResult(true);
          verifiedRole =
              (tokenResult.claims?['role'] as String?)?.trim().toLowerCase();
        } catch (_) {}
      }
      final isBannedClaim = tokenResult.claims?['is_banned'] == true;
      if (isBannedClaim) {
        await FirebaseAuth.instance.signOut();
        await AppStorage.clearUserData();
        return SessionResult.unauthenticated;
      }

      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final isActive = data['is_active'] as bool? ?? false;
        final isBanned = data['is_banned'] == true;
        final isDeleted = data['is_deleted'] == true;
        final docRole =
            (data['role'] as String?)?.trim().toLowerCase() ?? 'merchant';

        if (isBanned || isDeleted) {
          await FirebaseAuth.instance.signOut();
          await AppStorage.clearUserData();
          return SessionResult.unauthenticated;
        }

        final effectiveRole = AuthService.resolveVerifiedRole(
          docRole: docRole,
          claimsRole: verifiedRole,
        );
        await AppStorage.setIsActive(isActive);
        await AppStorage.setIsBanned(false);
        await AppStorage.saveUserData(
          userId: userId,
          role: effectiveRole,
          name: data['full_name'] as String?,
          storeName: data['store_name'] as String?,
          phone: data['phone_number'] as String?,
        );

        unawaited(RealtimeHub().startForUser(userId, role: effectiveRole));

        if (!isActive) {
          final accountStatus =
              data['account_status']?.toString().trim().toLowerCase() ?? '';
          if (accountStatus != 'pending' || data['store_name'] == null) {
            await FirebaseAuth.instance.signOut();
            await AppStorage.clearUserData();
            return SessionResult.unauthenticated;
          }
          return SessionResult.pending;
        }

        return switch (effectiveRole) {
          'accountant' => SessionResult.accountant,
          'admin' ||
          'super_admin' ||
          'warehouse_manager' =>
            SessionResult.admin,
          'driver' => SessionResult.driver,
          _ => SessionResult.merchant,
        };
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-token-revoked' ||
          e.code == 'user-disabled' ||
          e.code == 'invalid-user-token') {
        try {
          await FirebaseAuth.instance.signOut();
        } catch (_) {}
        await AppStorage.clearUserData();
        return SessionResult.unauthenticated;
      }
      if (AppStorage.isBanned) {
        return SessionResult.unauthenticated;
      }
      unawaited(RealtimeHub()
          .startForUser(userId, role: AppStorage.normalizedUserRole));
      return localSessionResult();
    } catch (_) {
      // [FIX D-02] عند انقطاع الشبكة: نتحقق من الحظر محلياً أولاً
      // إذا كان المستخدم محظوراً في الكاش المحلي نرفضه فوراً حتى بدون شبكة
      if (AppStorage.isBanned) {
        return SessionResult.unauthenticated;
      }
      // [FIX D-03] استدعاء RealtimeHub مرة واحدة فقط هنا (في حالة الخطأ)
      // لأن الكتلة if(doc.exists) ستُرجع النتيجة مباشرة قبل الوصول هنا
      unawaited(RealtimeHub()
          .startForUser(userId, role: AppStorage.normalizedUserRole));
      return localSessionResult();
    }
    // [FIX D-03] هذا السطر يُنفَّذ فقط إذا لم يُعد doc موجوداً ولم يحدث exception
    // وهي حالة نادرة — نبدأ RealtimeHub مرة واحدة فقط
    unawaited(RealtimeHub()
        .startForUser(userId, role: AppStorage.normalizedUserRole));
    return localSessionResult();
  }

  static bool get isLoggedIn => AppStorage.isLoggedIn;
  static String? get currentUserId => AppStorage.userId;
}

extension SessionResultNavigation on SessionResult {
  String get route {
    switch (this) {
      case SessionResult.merchant:
        return '/merchant';

      case SessionResult.admin:
        return '/admin';

      case SessionResult.accountant:
        return '/accountant';

      case SessionResult.driver:
        return '/driver';

      case SessionResult.pending:
        return '/pending';

      case SessionResult.unauthenticated:
        return '/login';
    }
  }

  bool get isAuthenticated {
    return this != SessionResult.unauthenticated;
  }
}
