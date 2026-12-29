import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/comms.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'chat_screen.dart';

/// Every chat: one per paid booking, latest activity first.
class ChatListScreen extends StatefulWidget {
  final bool showBack;
  const ChatListScreen({super.key, this.showBack = false});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    try {
      await context.read<AppState>().loadThreads();
    } catch (_) {
      // Shown inline from state.threadsError.
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final threads = state.myThreads;
    final partner = state.role == Role.vendor;

    final body = SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: AppColors.text,
        onRefresh: _reload,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.pixels > n.metrics.maxScrollExtent - 300 && state.threadsHasMore) {
              state.loadThreads(more: true).catchError((_) {});
            }
            return false;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
            children: [
              if (widget.showBack) ...[const Align(alignment: Alignment.centerLeft, child: BackBtn()), const SizedBox(height: 12)],
              Text(tr('Chats'), style: Txt.display),
              if (state.unreadChats > 0) ...[
                const SizedBox(height: 4),
                Text(tr('{0} unread', [state.unreadChats]), style: Txt.small),
              ],
              const SizedBox(height: 16),
              if (!state.threadsLoaded && state.threadsError != null)
                ErrorRetry(message: state.threadsError!, onRetry: _reload)
              else if (!state.threadsLoaded)
                for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 70, radius: 14))
              else if (threads.isEmpty)
                EmptyState(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: tr('No chats yet'),
                  subtitle: partner
                      ? tr('A chat opens for every paid booking. Talk dates, ideas and deliverables there.')
                      : tr('A chat with your partner opens once you pay the advance for a booking.'),
                )
              else ...[
                for (var i = 0; i < threads.length; i++)
                  _ThreadTile(t: threads[i]).animate().fadeIn(duration: 250.ms, delay: (i.clamp(0, 8) * 30).ms),
                if (state.threadsLoading)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted))),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
    return widget.showBack ? Scaffold(body: body) : body;
  }
}

class _ThreadTile extends StatelessWidget {
  final ChatThread t;
  const _ThreadTile({required this.t});

  String _when(DateTime d) => sameDay(d, DateTime.now()) ? timeLabel(d) : relativeDay(d);

  @override
  Widget build(BuildContext context) {
    final unread = t.unread > 0;
    return Semantics(
      button: true,
      label: '${t.other.name}, ${t.isEnquiry ? t.subtitle : tr('booking {0}', [t.bookingCode])}. ${unread ? tr('{0} unread. ', [t.unread]) : ''}${t.lastPreview ?? ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => Navigator.of(context).push(fadeRoute(ChatScreen(threadId: t.id))),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Row(children: [
            Avatar(url: t.other.avatar, name: t.other.name, size: 50),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      t.other.name,
                      style: Txt.h3.copyWith(fontWeight: unread ? FontWeight.w700 : FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (t.lastAt != null) Text(_when(t.lastAt!), style: Txt.tiny),
                ]),
                const SizedBox(height: 2),
                Text(
                  [t.isEnquiry ? t.subtitle : t.bookingCode, if (!t.canSend) 'closed'].where((s) => s.isNotEmpty).join(' · '),
                  style: Txt.tiny,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Row(children: [
                  Expanded(
                    child: Text(
                      t.lastPreview ?? tr('Say hello'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.small.copyWith(color: unread ? AppColors.text : AppColors.muted, fontWeight: unread ? FontWeight.w600 : null),
                    ),
                  ),
                  if (unread) ...[
                    const SizedBox(width: 8),
                    Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: AppColors.text, borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        t.unread > 99 ? '99+' : '${t.unread}',
                        textAlign: TextAlign.center,
                        style: Txt.tiny.copyWith(color: AppColors.bg, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
