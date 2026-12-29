import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'push_router.dart';

/// The bell: bookings, payments, reminders, reviews and KYC, newest first.
/// Chat messages aren't here; they have their own unread counts.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    // Always open on All.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload(unreadOnly: false));
  }

  Future<void> _reload({bool? unreadOnly}) async {
    try {
      await context.read<AppState>().loadNotifications(unreadOnly: unreadOnly);
    } catch (_) {
      // Shown inline from state.notificationsError.
    }
  }

  Future<void> _readAll() async {
    await runAction(context, context.read<AppState>().markAllRead, done: tr('All caught up'));
  }

  void _open(AppNotification n) {
    final state = context.read<AppState>();
    if (!n.read) state.markNotificationRead(n);
    final page = PushRouter.target(n.data, partner: state.role == Role.vendor);
    if (page is NotificationsScreen) return; // nothing more to open
    Navigator.of(context).push(fadeRoute(page));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final unreadOnly = state.notificationsUnreadOnly;
    // Items read here stay until the next reload, so the list doesn't jump.
    final list = state.notifications;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.text,
          onRefresh: _reload,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels > n.metrics.maxScrollExtent - 300 && state.notificationsHasMore) {
                state.loadNotifications(more: true).catchError((_) {});
              }
              return false;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                Row(children: [
                  const BackBtn(),
                  const Spacer(),
                  if (state.unreadNotifications > 0)
                    TextButton(
                      onPressed: _readAll,
                      child: Text(tr('Mark all read'), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                    ),
                ]),
                const SizedBox(height: 12),
                Text(tr('Notifications'), style: Txt.display),
                if (state.unreadNotifications > 0) ...[
                  const SizedBox(height: 4),
                  Text(tr('{0} unread', [state.unreadNotifications]), style: Txt.small),
                ],
                const SizedBox(height: 16),
                SegmentedToggle(
                  options: [tr('All'), tr('Unread')],
                  index: unreadOnly ? 1 : 0,
                  onChanged: (i) => _reload(unreadOnly: i == 1),
                ),
                const SizedBox(height: 14),
                if (!state.notificationsLoaded && state.notificationsError != null)
                  ErrorRetry(message: state.notificationsError!, onRetry: _reload)
                else if (!state.notificationsLoaded)
                  for (var i = 0; i < 5; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 72, radius: 14))
                else if (list.isEmpty)
                  EmptyState(
                    icon: Icons.notifications_none_rounded,
                    title: unreadOnly ? tr('All caught up') : tr('Nothing yet'),
                    subtitle: unreadOnly
                        ? tr('You\'ve read everything.')
                        : tr('Booking updates, reminders and reviews show up here.'),
                  )
                else ...[
                  for (var i = 0; i < list.length; i++)
                    _NotificationTile(n: list[i], onTap: () => _open(list[i]))
                        .animate()
                        .fadeIn(duration: 250.ms, delay: (i.clamp(0, 8) * 30).ms),
                  if (state.notificationsLoading && state.notificationsLoaded)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted))),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification n;
  final VoidCallback onTap;
  const _NotificationTile({required this.n, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${n.read ? '' : tr('Unread. ')}${n.title}. ${n.body}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: n.read ? AppColors.surface : AppColors.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(n.icon, color: AppColors.text, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Text(
                      n.title,
                      style: Txt.h3.copyWith(fontSize: 14.5, fontWeight: n.read ? FontWeight.w500 : FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(timeAgo(n.time), style: Txt.tiny),
                ]),
                const SizedBox(height: 3),
                Text(n.body, style: Txt.small.copyWith(height: 1.35)),
              ]),
            ),
            if (!n.read)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 6),
                child: Container(width: 8, height: 8, decoration: BoxDecoration(color: AppColors.text, shape: BoxShape.circle)),
              ),
          ]),
        ),
      ),
    );
  }
}
