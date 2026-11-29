// ══════════════════════════════════════════════════════════════════════
//  firebase_config.dart
//  ⚠️  هذا الملف يحتوي على إعدادات Firebase للمنصات التي تحتاجها كوداً.
//  - الويب : مفاتيح عامة (public) مقيّدة بـ Firebase Security Rules
//  - iOS   : مطابقة لـ GoogleService-Info.plist
//  - Android: يقرأ من google-services.json تلقائياً (لا توجد مفاتيح هنا)
//
//  🔒 تأكد من إضافة هذا الملف إلى .gitignore إذا لم تكن قواعد Firestore
//     محكمة، أو استخدم --dart-define لتمرير القيم من CI/CD:
//        flutter build apk --dart-define=WEB_API_KEY=...
// ══════════════════════════════════════════════════════════════════════

import 'package:firebase_core/firebase_core.dart';

/// إعدادات Firebase للويب — مفاتيح عامة (محمية بـ Firestore Security Rules)
const webFirebaseOptions = FirebaseOptions(
  apiKey: String.fromEnvironment(
    'WEB_FIREBASE_API_KEY',
    defaultValue: 'AIzaSyAH7vDwpFainJt7_WLgzojDZxseHL-rAbc',
  ),
  appId: '1:846679653389:web:f155633d42da3784902944',
  messagingSenderId: '846679653389',
  projectId: 'app-sala-b42dd',
  authDomain: 'app-sala-b42dd.firebaseapp.com',
  storageBucket: 'app-sala-b42dd.firebasestorage.app',
);

/// إعدادات Firebase لـ iOS — مطابقة لـ GoogleService-Info.plist
const iosFirebaseOptions = FirebaseOptions(
  apiKey: String.fromEnvironment(
    'IOS_FIREBASE_API_KEY',
    defaultValue: 'AIzaSyDh3p5a_v-MwC1-vpbW14MRrM4ay7ibFcE',
  ),
  appId: '1:846679653389:ios:5df3584bdbe27e2f902944',
  messagingSenderId: '846679653389',
  projectId: 'app-sala-b42dd',
  storageBucket: 'app-sala-b42dd.firebasestorage.app',
  iosBundleId: 'com.zaidsalaapp.sala',
);
