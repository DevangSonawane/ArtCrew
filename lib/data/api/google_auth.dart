import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'api_client.dart';

/// The web OAuth client ID from Google Cloud (the one listed in the server's
/// GOOGLE_CLIENT_IDS). Pass it at build time:
/// `--dart-define=GOOGLE_SERVER_CLIENT_ID=xxxx.apps.googleusercontent.com`.
/// The Android OAuth client (package name + SHA-1) must exist in the same project.
const googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

class GoogleAuth {
  static bool _ready = false;

  /// Tests only: overrides [configured] and token retrieval.
  @visibleForTesting
  static bool? debugConfigured;

  @visibleForTesting
  static Future<String?> Function()? debugIdToken;

  /// The button shows only when the server has Google on and the app was built with a client ID.
  static bool get configured => debugConfigured ?? googleServerClientId.isNotEmpty;

  /// Opens the Google account picker and returns the ID token,
  /// or null if the user closed it.
  static Future<String?> idToken() async {
    if (debugIdToken != null) return debugIdToken!();
    final g = GoogleSignIn.instance;
    if (!_ready) {
      await g.initialize(serverClientId: googleServerClientId);
      _ready = true;
    }
    try {
      final account = await g.authenticate();
      final token = account.authentication.idToken;
      if (token == null) {
        throw const ApiException(status: 0, code: 'GOOGLE_FAILED', message: 'Google did not return a sign-in token. Please try again.');
      }
      return token;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw ApiException(status: 0, code: 'GOOGLE_FAILED', message: e.description ?? 'Google sign-in failed. Please try again.');
    }
  }

  static Future<void> signOut() async {
    if (_ready) await GoogleSignIn.instance.signOut();
  }
}
