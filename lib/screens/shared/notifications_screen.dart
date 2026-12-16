import 'package:flutter/material.dart';

import '../../widgets/common.dart';

/// Push and in-app notifications arrive in a later release (API phase 6).
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) => const ComingSoonView(
        icon: Icons.notifications_none_rounded,
        title: 'Notifications are coming soon',
        subtitle: 'We\'ll let you know about bookings, messages and reviews here.',
        showBack: true,
      );
}
