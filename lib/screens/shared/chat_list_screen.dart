import 'package:flutter/material.dart';

import '../../widgets/common.dart';

/// In-app chat arrives in a later release (API phase 5).
class ChatListScreen extends StatelessWidget {
  final bool showBack;
  const ChatListScreen({super.key, this.showBack = false});

  @override
  Widget build(BuildContext context) => ComingSoonView(
        icon: Icons.chat_bubble_outline_rounded,
        title: 'Chat is coming soon',
        subtitle: 'Message clients and partners about dates, ideas and deliverables, all in one place.',
        showBack: showBack,
      );
}
