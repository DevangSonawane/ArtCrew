import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../state/app_state.dart';
import '../../widgets/nav_bar.dart';
import '../shared/chat_list_screen.dart';
import '../shared/push_router.dart';
import '../shared/profile_screen.dart';
import 'calendar_screen.dart';
import 'dashboard_screen.dart';

class VendorShell extends StatefulWidget {
  const VendorShell({super.key});

  @override
  State<VendorShell> createState() => _VendorShellState();
}

class _VendorShellState extends State<VendorShell> {
  int _index = 0;
  bool _compact = false;

  /// Catch up on bookings when the app comes back (pushes may have been missed).
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () {
      final s = context.read<AppState>();
      s.loadBookings();
      s.loadEnquiries();
    });
    PushRouter.shellReady();
  }

  @override
  void dispose() {
    PushRouter.shellGone();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Shrink the floating bar while scrolling down, restore it on scroll up.
  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final compact = switch (n.direction) {
      ScrollDirection.reverse => true,
      ScrollDirection.forward => false,
      _ => _compact,
    };
    if (compact != _compact) setState(() => _compact = compact);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      extendBody: true,
      body: NotificationListener<UserScrollNotification>(
        onNotification: _onScroll,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: KeyedSubtree(
            key: ValueKey(_index),
            child: [
              DashboardScreen(onOpenCalendar: () => setState(() => _index = 1)),
              const CalendarScreen(),
              const ChatListScreen(),
              const ProfileScreen(),
            ][_index],
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        index: _index,
        compact: _compact,
        onTap: (i) => setState(() {
          _index = i;
          _compact = false;
        }),
        items: [
          NavItem(
            Icons.space_dashboard_outlined,
            Icons.space_dashboard_rounded,
            tr('Home'),
            badge: state.requests.length + state.newEnquiries,
          ),
          NavItem(
            Icons.calendar_month_outlined,
            Icons.calendar_month_rounded,
            tr('Calendar'),
          ),
          NavItem(
            Icons.chat_bubble_outline_rounded,
            Icons.chat_bubble_rounded,
            tr('Inbox'),
            badge: state.unreadChats,
          ),
          NavItem(
            Icons.person_outline_rounded,
            Icons.person_rounded,
            tr('Profile'),
          ),
        ],
      ),
    );
  }
}
