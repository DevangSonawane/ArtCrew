import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import '../../main.dart';
import '../../widgets/common.dart';
import '../customer/public_shortlist_screen.dart';
import '../galleries/shared_gallery_screen.dart';

/// Opens family links:
/// - Shared gallery: `https://…/g/{token}` and `artcrew://g/{token}`.
/// - Shared shortlist: `https://…/s/{code}`, `https://…/public/shortlists/{code}`, `artcrew://s/{code}`.
class DeepLinks {
  DeepLinks._();

  static StreamSubscription<Uri>? _sub;
  static bool _ready = false;
  static ({bool shortlist, String token})? _pending;

  /// The shared gallery to come back to after "Sign in to find your photos".
  static String? returnTo;

  static void listen() => _sub ??= AppLinks().uriLinkStream.listen(open, onError: (_) {});

  /// The token of a gallery share link (`/g/{token}`, or the server's own
  /// `/api/v1/public/g/{token}`), or null when [uri] is something else.
  static String? tokenOf(Uri uri) {
    final parts = [if (uri.scheme == 'artcrew') uri.host, ...uri.pathSegments].where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2 && parts[0] == 'g') return parts[1];
    final idx = parts.indexOf('public');
    return idx >= 0 && parts.length >= idx + 3 && parts[idx + 1] == 'g' ? parts[idx + 2] : null;
  }

  /// The code of a shared shortlist link (`/s/{code}` or `/public/shortlists/{code}`).
  static String? shortlistCodeOf(Uri uri) {
    final parts = [if (uri.scheme == 'artcrew') uri.host, ...uri.pathSegments].where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2 && parts[0] == 's') return parts[1];
    final idx = parts.indexOf('public');
    if (idx >= 0 && parts.length >= idx + 3 && parts[idx + 1] == 'shortlists') return parts[idx + 2];
    return null;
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
    if (token != null) {
      _show(token);
      return;
    }
    final code = shortlistCodeOf(uri);
    if (code != null) _showShortlist(code);
  }

  static void _show(String token, {bool findMe = false}) {
    if (!_ready) {
      _pending = (shortlist: false, token: token);
      return;
    }
    navKey.currentState?.push(fadeRoute(SharedGalleryScreen(token: token, findMe: findMe)));
  }

  static void _showShortlist(String code) {
    if (!_ready) {
      _pending = (shortlist: true, token: code);
      return;
    }
    navKey.currentState?.push(fadeRoute(PublicShortlistScreen(code: code)));
  }

  /// The first real screen is up: a link that started the app opens now.
  static void appReady() {
    _ready = true;
    final p = _pending;
    _pending = null;
    if (p != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (p.shortlist) {
          _showShortlist(p.token);
        } else {
          _show(p.token);
        }
      });
    }
  }

  /// A signed-in home screen is up: back to the gallery that asked for it.
  static void signedIn() {
    final t = returnTo;
    returnTo = null;
    if (t != null) WidgetsBinding.instance.addPostFrameCallback((_) => _show(t, findMe: true));
  }
}
