import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';
import '../auth/creator_signup_screen.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _month;
  late DateTime _selected;
  int _dir = 1;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _month = DateTime(n.year, n.month);
    _selected = dayOnly(n);
  }

  void _shift(int d) => setState(() {
        _dir = d;
        _month = DateTime(_month.year, _month.month + d);
      });

  bool _busy = false;

  /// Marks the selected day off (POST /partners/me/blocks) with an optional reason.
  Future<void> _block() async {
    final reason = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SheetContainer(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Take {0} off?', [dateLabel(_selected)]), style: Txt.h1),
            const SizedBox(height: 4),
            Text(tr('Clients won\'t be able to book you on this day.'), style: Txt.bodyMuted),
            const SizedBox(height: 14),
            TextField(
              controller: reason,
              maxLength: 120,
              style: Txt.body,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: tr('Reason (only you see this)'), counterText: ''),
            ),
            const SizedBox(height: 14),
            GradientButton(label: tr('Mark as day off'), height: 50, onTap: () => Navigator.pop(ctx, true)),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final r = reason.text.trim();
    await runAction(context, () => context.read<AppState>().blockDays([_selected], reason: r.isEmpty ? null : r),
        done: tr('Day off saved'));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _unblock() async {
    setState(() => _busy = true);
    await runAction(context, () => context.read<AppState>().unblockDay(_selected), done: tr('You\'re open on this day again'));
    if (mounted) setState(() => _busy = false);
  }

  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final v = state.myVendorProfile;
    final workDays = v.workDays;
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday-first grid
    final cells = ((lead + daysInMonth) / 7).ceil() * 7;
    final today = dayOnly(DateTime.now());
    final offThisMonth = state.blocks.keys.where((d) => d.year == _month.year && d.month == _month.month).length;
    final selBlocked = state.isBlocked(_selected);
    final selWorking = workDays.contains(_selected.weekday);
    final past = _selected.isBefore(today);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: AppColors.text,
        onRefresh: () => Future.wait([state.loadMyPartner(), state.loadBookings()]),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 120),
          children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Calendar'), style: Txt.h1),
                  Text(offThisMonth == 0 ? tr('No days off this month') : tr('{0} day{1} off this month', [offThisMonth, offThisMonth == 1 ? '' : 's']),
                      style: Txt.small),
                ]),
              ),
              IconBtn(icon: Icons.chevron_left_rounded, onTap: () => _shift(-1)),
              const SizedBox(width: 8),
              IconBtn(icon: Icons.chevron_right_rounded, onTap: () => _shift(1)),
            ]),
            const SizedBox(height: 14),
            Card2(
              onTap: () => Navigator.of(context).push(fadeRoute(const CreatorSignupScreen(startAt: 'availability'))),
              child: Row(children: [
                Icon(Icons.schedule_rounded, size: 20, color: AppColors.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Working hours'), style: Txt.h3),
                    Text(
                      workDays.isEmpty
                          ? tr('Not set yet')
                          : '${(workDays.toList()..sort()).map((d) => tr(_wd[d - 1])).join(', ')} · ${hourLabel(v.openHour)}–${hourLabel(v.closeHour)}',
                      style: Txt.small,
                      maxLines: 2,
                    ),
                  ]),
                ),
                Text(tr('Edit'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
              ]),
            ),
            const SizedBox(height: 14),
            Card2(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
              child: Column(children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text('${monthLong(_month.month)} ${_month.year}', key: ValueKey(_month), style: Txt.h3),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                      Expanded(child: Center(child: Text(d, style: Txt.tiny))),
                  ],
                ),
                const SizedBox(height: 8),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: Offset(0.15 * _dir, 0), end: Offset.zero).animate(a),
                      child: c,
                    ),
                  ),
                  child: GridView.builder(
                    key: ValueKey(_month),
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: cells,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 1.05),
                    itemBuilder: (_, i) {
                      final dayNum = i - lead + 1;
                      if (dayNum < 1 || dayNum > daysInMonth) return const SizedBox.shrink();
                      final day = DateTime(_month.year, _month.month, dayNum);
                      final sel = sameDay(day, _selected);
                      final isToday = sameDay(day, today);
                      final blocked = state.isBlocked(day);
                      final shoots = state.bookingsOn(day);
                      final working = workDays.contains(day.weekday);
                      final isPast = day.isBefore(today);
                      final dim = isPast || !working || blocked;
                      return GestureDetector(
                        onTap: () => setState(() => _selected = day),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          margin: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            gradient: sel ? AppColors.gradient : null,
                            color: sel ? null : (blocked ? AppColors.surface2 : (isToday ? AppColors.surface2 : null)),
                            borderRadius: BorderRadius.circular(14),
                            border: isToday && !sel ? Border.all(color: AppColors.accent) : null,
                          ),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text('$dayNum',
                                style: Txt.body.copyWith(
                                  fontWeight: sel || isToday ? FontWeight.w800 : FontWeight.w600,
                                  color: sel ? AppColors.onPrimary : (dim ? AppColors.muted : AppColors.text),
                                  decoration: blocked ? TextDecoration.lineThrough : null,
                                )),
                            const SizedBox(height: 4),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: shoots.isEmpty && !blocked
                                    ? Colors.transparent
                                    : sel
                                        ? AppColors.onPrimary
                                        : shoots.isEmpty
                                            ? AppColors.danger
                                            : shoots.any((b) => b.status == BookingStatus.pending)
                                                ? AppColors.secondary
                                                : AppColors.success,
                              ),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(alignment: WrapAlignment.center, spacing: 14, runSpacing: 4, children: [
                  _legend(AppColors.success, tr('Booked')),
                  _legend(AppColors.secondary, tr('Request')),
                  _legend(AppColors.danger, tr('Day off')),
                ]),
              ]),
            ).animate().fadeIn().slideY(begin: 0.1),
            const SizedBox(height: 20),
            Text(relativeDay(_selected) == dateLabel(_selected) ? dateLabel(_selected) : '${relativeDay(_selected)} · ${dateLabel(_selected)}',
                style: Txt.h2),
            const SizedBox(height: 12),
            for (final b in state.bookingsOn(_selected)) Padding(padding: const EdgeInsets.only(bottom: 10), child: BookingCard(b)),
            Card2(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(
                    selBlocked ? Icons.event_busy_rounded : (selWorking ? Icons.event_available_rounded : Icons.weekend_outlined),
                    color: selBlocked ? AppColors.danger : (selWorking ? AppColors.success : AppColors.muted),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      selBlocked
                          ? tr('Day off{0}', [state.blocks[dayOnly(_selected)] == null ? '' : ' · ${state.blocks[dayOnly(_selected)]}'])
                          : selWorking
                              ? tr('Open {0}–{1}', [hourLabel(v.openHour), hourLabel(v.closeHour)])
                              : tr('Not one of your working days'),
                      style: Txt.body,
                    ),
                  ),
                ]),
                if (!past && (selBlocked || selWorking)) ...[
                  const SizedBox(height: 14),
                  selBlocked
                      ? OutlineBtn(label: tr('Open this day again'), icon: Icons.undo_rounded, height: 44, onTap: _busy ? null : _unblock)
                      : OutlineBtn(label: tr('Take this day off'), icon: Icons.block_rounded, height: 44, onTap: _busy ? null : _block),
                ],
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legend(Color c, String l) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(l, style: Txt.small.copyWith(fontSize: 11)),
      ]);
}
