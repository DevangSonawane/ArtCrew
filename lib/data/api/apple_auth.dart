import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'api_client.dart';

class AppleCredentialData {
  final String identityToken;
  final String rawNonce;
  final String? name;
  const AppleCredentialData({
    required this.identityToken,
    required this.rawNonce,
    this.name,
  });
}

/// Sign in with Apple helper (SET5_APP_API.md Part 4).
///
/// Generates a random raw nonce, hashes it with SHA-256 for Apple, then
/// returns the identityToken + rawNonce + first-time name for `POST /auth/apple`.
class AppleAuth {
  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  /// Tests only: overrides [supported] check and credential prompt.
  @visibleForTesting
  static bool? debugSupported;

  @visibleForTesting
  static Future<AppleCredentialData?> Function()? debugSignIn;

  static bool get isSupported => debugSupported ?? supported;

  static Future<AppleCredentialData?> signIn() async {
    if (debugSignIn != null) return debugSignIn!();
    final rawNonce = generateNonce();
    final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();
    try {
      final cred = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );
      final token = cred.identityToken;
      if (token == null || token.isEmpty) {
        throw const ApiException(
          status: 0,
          code: 'APPLE_FAILED',
          message: 'Apple did not return a sign-in token. Please try again.',
        );
      }
      final parts = [cred.givenName?.trim(), cred.familyName?.trim()].whereType<String>().where((s) => s.isNotEmpty).toList();
      final name = parts.isEmpty ? null : parts.join(' ');
      return AppleCredentialData(identityToken: token, rawNonce: rawNonce, name: name);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return null;
      throw ApiException(
        status: 0,
        code: 'APPLE_FAILED',
        message: e.message.isNotEmpty ? e.message : 'Apple sign-in failed. Please try again.',
      );
    }
  }
}
