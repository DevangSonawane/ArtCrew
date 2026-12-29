import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/nav_bar.dart';
import '../shared/chat_list_screen.dart';
import '../shared/push_router.dart';
import '../shared/my_bookings_screen.dart';
import '../shared/profile_screen.dart';
import 'home_screen.dart';

class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key});

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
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
              HomeScreen(onSeeBookings: () => setState(() => _index = 1)),
              const MyBookingsScreen(),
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
            Icons.explore_outlined,
            Icons.explore_rounded,
            tr('Explore'),
          ),
          NavItem(
            Icons.event_note_outlined,
            Icons.event_note_rounded,
            tr('Bookings'),
            badge: state.upcoming.where((b) => b.status == BookingStatus.held).length + state.quotesToReview,
          ),
          NavItem(
            Icons.chat_bubble_outline_rounded,
            Icons.chat_bubble_rounded,
            tr('Chats'),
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
