import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import '../../main.dart';
import '../../widgets/common.dart';
import '../galleries/shared_gallery_screen.dart';

/// Opens family links to a shared gallery: `https://…/g/{token}` and
/// `artcrew://g/{token}`. No account needed.
class DeepLinks {
  DeepLinks._();

  static StreamSubscription<Uri>? _sub;
  static bool _ready = false;
  static String? _pending;

  /// The shared gallery to come back to after "Sign in to find your photos".
  static String? returnTo;

  static void listen() => _sub ??= AppLinks().uriLinkStream.listen(open, onError: (_) {});

  /// The token of a share link, or null when [uri] is something else.
  static String? tokenOf(Uri uri) {
    final parts = [if (uri.scheme == 'artcrew') uri.host, ...uri.pathSegments].where((p) => p.isNotEmpty).toList();
    return parts.length >= 2 && parts[0] == 'g' ? parts[1] : null;
  }

  /// Also takes a bare token, for a pasted link.
  static String? tokenFrom(String text) {
    final t = text.trim();
    final link = RegExp(r'\S+/g/[\w-]+').firstMatch(t)?.group(0);
    if (link != null) return tokenOf(Uri.tryParse(link.contains('://') ? link : 'https://$link') ?? Uri());
    return RegExp(r'^[\w-]{8,}$').hasMatch(t) ? t : null;
  }

  static void open(Uri uri) {
    final token = tokenOf(uri);
    if (token != null) _show(token);
  }

  static void _show(String token, {bool findMe = false}) {
    if (!_ready) {
      _pending = token;
      return;
    }
    navKey.currentState?.push(fadeRoute(SharedGalleryScreen(token: token, findMe: findMe)));
  }

  /// The first real screen is up: a link that started the app opens now.
  static void appReady() {
    _ready = true;
    final p = _pending;
    _pending = null;
    if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) => _show(p));
  }

  /// A signed-in home screen is up: back to the gallery that asked for it.
  static void signedIn() {
    final t = returnTo;
    returnTo = null;
    if (t != null) WidgetsBinding.instance.addPostFrameCallback((_) => _show(t, findMe: true));
  }
}
