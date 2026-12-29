import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/support.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'dispute_screens.dart';
import 'raise_ticket_screen.dart';
import 'support_widgets.dart';
import 'ticket_detail_screen.dart';

/// My support tickets (`GET /me/tickets`), newest activity first.
class SupportTicketsScreen extends StatefulWidget {
  const SupportTicketsScreen({super.key});

  @override
  State<SupportTicketsScreen> createState() => _SupportTicketsScreenState();
}

class _SupportTicketsScreenState extends State<SupportTicketsScreen> {
  TicketStatus? _filter;

  // When a status filter chip is active, we paginate that filtered slice locally
  // so AppState.tickets stays the unfiltered list for unread dot counts.
  final List<SupportTicket> _filtered = [];
  bool _fLoading = false;
  bool _fLoaded = false;
  String? _fError;
  int _fPage = 0;
  int _fPages = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    if (_filter == null) {
      try {
        await context.read<AppState>().loadTickets();
      } catch (_) {}
      return;
    }
    await _loadFiltered();
  }

  Future<void> _loadFiltered({bool more = false}) async {
    final s = _filter;
    if (s == null) return;
    if (more && (_fLoading || _fPage >= _fPages)) return;
    setState(() {
      _fLoading = true;
      if (!more) _fError = null;
    });
    try {
      final page = await ArtCrewApi.myTickets(status: s, page: more ? _fPage + 1 : 1);
      if (!mounted || _filter != s) return;
      setState(() {
        if (!more) _filtered.clear();
        for (final t in page.items) {
          if (!_filtered.any((x) => x.id == t.id)) _filtered.add(t);
        }
        _fPage = page.page;
        _fPages = page.totalPages;
        _fLoaded = true;
        _fLoading = false;
        _fError = null;
      });
    } on ApiException catch (e) {
      if (!mounted || _filter != s) return;
      setState(() {
        _fLoading = false;
        _fError = e.userMessage;
      });
    }
  }

  void _selectFilter(TicketStatus? next) {
    if (_filter == next) return;
    setState(() {
      _filter = next;
      _filtered.clear();
      _fLoaded = false;
      _fError = null;
      _fPage = 0;
      _fPages = 1;
    });
    _reload();
  }

  Future<void> _openTicket(SupportTicket t) async {
    await Navigator.of(context).push(fadeRoute(TicketDetailScreen(ticketId: t.id)));
    if (mounted && _filter != null) {
      await _loadFiltered();
    }
  }

  Future<void> _raiseTicket() async {
    final created = await Navigator.of(context).push<SupportTicket>(
      fadeRoute(const RaiseTicketScreen(fromTicketsList: true)),
    );
    if (!mounted) return;
    if (created != null) {
      if (_filter != null && _filter != created.status) {
        _selectFilter(null);
      } else {
        await _reload();
      }
      if (mounted) {
        await Navigator.of(context).push(fadeRoute(TicketDetailScreen(ticketId: created.id)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final allMode = _filter == null;
    final list = allMode
        ? state.tickets
        : [for (final t in _filtered) state.ticketById(t.id) ?? t];
    final loaded = allMode ? state.ticketsLoaded : _fLoaded;
    final loading = allMode ? state.ticketsLoading : _fLoading;
    final error = allMode ? state.ticketsError : _fError;
    final hasMore = allMode ? state.ticketsHasMore : (_fPage < _fPages);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: AppColors.text,
                onRefresh: _reload,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.pixels > n.metrics.maxScrollExtent - 300 && hasMore && !loading) {
                      if (allMode) {
                        state.loadTickets(more: true).catchError((_) {});
                      } else {
                        _loadFiltered(more: true);
                      }
                    }
                    return false;
                  },
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: [
                      Row(children: [
                        const BackBtn(),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _raiseTicket,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(tr('New ticket'), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Text(tr('Help & support'), style: Txt.display),
                      const SizedBox(height: 4),
                      Text(tr('Track your questions, share screenshots, or chat with our team.'), style: Txt.small),
                      const SizedBox(height: 14),
                      Card2(
                        onTap: () => Navigator.of(context).push(fadeRoute(const DisputesScreen())),
                        child: Row(
                          children: [
                            Icon(Icons.flag_outlined, size: 20, color: AppColors.text),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(tr('Booking disputes'), style: Txt.h3),
                                  Text(tr('View problems reported on paid bookings'), style: Txt.small),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _FilterChip(label: tr('All'), selected: _filter == null, onTap: () => _selectFilter(null)),
                            for (final s in TicketStatus.values) ...[
                              const SizedBox(width: 8),
                              _FilterChip(label: s.label, selected: _filter == s, onTap: () => _selectFilter(s)),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!loaded && error != null)
                        ErrorRetry(message: error, onRetry: _reload)
                      else if (!loaded)
                        for (var i = 0; i < 4; i++)
                          const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 104, radius: 14))
                      else if (list.isEmpty)
                        EmptyState(
                          icon: Icons.support_agent_rounded,
                          title: _filter == null ? tr('No support tickets yet') : tr('No {0} tickets', [_filter!.label.toLowerCase()]),
                          subtitle: _filter == null
                              ? tr('Have a question about a payment, refund or your account? Raise a ticket and we\'ll help.')
                              : tr('Switch the filter above to see your other tickets.'),
                        )
                      else ...[
                        for (final (i, t) in list.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _TicketCard(ticket: t, onTap: () => _openTicket(t)),
                          ).animate().fadeIn(duration: 240.ms, delay: (i.clamp(0, 8) * 28).ms),
                        if (loading && loaded)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted)),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(color: AppColors.bg, border: Border(top: BorderSide(color: AppColors.border))),
              child: GradientButton(
                label: tr('Raise a ticket'),
                icon: Icons.edit_outlined,
                height: 52,
                onTap: _raiseTicket,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      labelStyle: Txt.small.copyWith(
        color: selected ? AppColors.bg : AppColors.text,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
      selectedColor: AppColors.text,
      backgroundColor: AppColors.surface,
      side: BorderSide(color: selected ? AppColors.text : AppColors.border),
      showCheckmark: false,
    );
  }
}

class _TicketCard extends StatelessWidget {
  final SupportTicket ticket;
  final VoidCallback onTap;
  const _TicketCard({required this.ticket, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final replyNote = switch (t.lastMessageBy) {
      'staff' => tr('Art Crew Support replied'),
      'user' => tr('You replied'),
      'system' => tr('Status updated'),
      _ => tr('Opened'),
    };
    return Semantics(
      button: true,
      label: '${t.unread ? tr('Unread. ') : ''}${t.code}, ${t.subject}, ${t.status.label}',
      child: Card2(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      t.code,
                      t.category.label,
                      if (t.booking != null) t.booking!.code,
                    ].join(' · '),
                    style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (t.unread) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                ],
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 185),
                  child: TicketStatusPill(t.status),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t.subject,
              style: Txt.h3.copyWith(fontWeight: t.unread ? FontWeight.w700 : FontWeight.w600),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(replyNote, style: Txt.small),
                const Spacer(),
                Text(timeAgo(t.activityAt), style: Txt.tiny),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
