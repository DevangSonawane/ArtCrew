// Firebase project "art-crew" (Art Crew), apps registered as
// in.tangoproduction.artcrew on Android and iOS.
// Values come from the Firebase console (Project settings → Your apps).
// Firebase client keys are not secrets: they only identify the project.

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

class DefaultFirebaseOptions {
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      _ => null,
    };
  }

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyCvMCvuToVuitYnaEl81J_aUqT9Hiu3UaU',
    appId: '1:46434275706:android:6820dfad95aa62ee7e06c3',
    messagingSenderId: '46434275706',
    projectId: 'art-crew',
    storageBucket: 'art-crew.firebasestorage.app',
  );

  // TODO(ios): apiKey is the Android key for now (Firebase keys carry no app
  // restriction by default). Swap in API_KEY from the iOS app's
  // GoogleService-Info.plist.
  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyCvMCvuToVuitYnaEl81J_aUqT9Hiu3UaU',
    appId: '1:46434275706:ios:a0c92a4e895bbf687e06c3',
    messagingSenderId: '46434275706',
    projectId: 'art-crew',
    storageBucket: 'art-crew.firebasestorage.app',
    iosBundleId: 'in.tangoproduction.artcrew',
  );
}
