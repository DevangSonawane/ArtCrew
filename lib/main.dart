import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/l10n.dart';
import 'core/theme.dart';
import 'data/api/api_client.dart';
import 'data/discovery.dart';
import 'data/push.dart';
import 'data/transfers.dart';
import 'screens/admin/admin_kyc_screens.dart';
import 'screens/auth/auth_screen.dart';
import 'screens/customer/customer_shell.dart';
import 'screens/shared/deep_links.dart';
import 'screens/shared/place_screen.dart';
import 'screens/shared/push_router.dart';
import 'screens/vendor/vendor_shell.dart';
import 'state/app_state.dart';
import 'widgets/auth_widgets.dart';
import 'widgets/banner_host.dart';
import 'widgets/common.dart';

final navKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Push.init();
  // Downloads that finished while the app was closed are saved now.
  unawaited(Transfers.instance.start().catchError((Object e) => debugPrint('[transfers] $e')));
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final state = AppState();
  applySystemBars();
  runApp(ChangeNotifierProvider.value(value: state, child: const ArtCrewApp()));
}

class ArtCrewApp extends StatefulWidget {
  const ArtCrewApp({super.key});

  @override
  State<ArtCrewApp> createState() => _ArtCrewAppState();
}

class _ArtCrewAppState extends State<ArtCrewApp> {
  (bool, AppLang)? _look;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    // Live socket only while the app is in front; pushes cover the rest.
    _lifecycle = AppLifecycleListener(onResume: state.appResumed, onPause: state.appPaused);
    // A tap on a notification in the tray opens what it's about.
    Push.onOpened = PushRouter.open;
    // Family links to a shared gallery: …/g/{token}.
    DeepLinks.listen();
    // Refresh token rejected (expired, reused, or signed out elsewhere).
    context.read<AppState>().sessionExpired.addListener(_onSessionExpired);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onSessionExpired() {
    final nav = navKey.currentState;
    if (nav == null) return;
    nav.pushAndRemoveUntil(fadeRoute(const AuthScreen()), (_) => false);
    final ctx = navKey.currentContext;
    if (ctx != null) showToast(ctx, tr('Your session ended. Please log in again.'), icon: Icons.lock_outline_rounded);
  }

  /// Colours and texts are read from statics, so on a theme or language change every element is
  /// rebuilt in place (navigation stack and form state are kept).
  void _rebuildAll() {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) {
    final look = context.select<AppState, (bool, AppLang)>((s) => (s.dark, s.lang));
    if (_look != null && _look != look) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
    }
    _look = look;
    return MaterialApp(
      title: 'Art Crew',
      debugShowCheckedModeBanner: false,
      navigatorKey: navKey,
      theme: buildTheme(),
      // The system's own texts: date pickers, copy and paste.
      locale: Locale(look.$2.code),
      supportedLocales: [for (final l in AppLang.values) Locale(l.code)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeAnimationDuration: Duration.zero,
      home: const StartGate(),
      builder: (context, child) => Stack(children: [child!, const BannerHost()]),
    );
  }
}

/// Restores the saved session, then opens the right side of the app.
class StartGate extends StatefulWidget {
  const StartGate({super.key});

  @override
  State<StartGate> createState() => _StartGateState();
}

class _StartGateState extends State<StartGate> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      final landing = await context.read<AppState>().bootstrap();
      if (!mounted) return;
      final page = switch (landing) {
        Landing.customer => const CustomerShell(),
        Landing.partner => const VendorShell(),
        Landing.admin => const AdminShell(),
        Landing.auth when !context.read<AppState>().placeChosen => PlaceScreen(
            onDone: () => navKey.currentState?.pushReplacement(fadeRoute(const AuthScreen())),
          ),
        Landing.auth => const AuthScreen(),
      };
      unawaited(Navigator.of(context).pushReplacement(fadeRoute(page)));
      DeepLinks.appReady();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ArtCrewWordmark(size: 36),
            const SizedBox(height: 28),
            if (_error == null)
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))
            else
              ErrorRetry(message: _error!, onRetry: _start),
          ]),
        ),
      );
}
