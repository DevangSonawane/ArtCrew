import 'package:flutter/material.dart';

import '../core/l10n.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/api/api_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'common.dart';

/// A partner's free days, fetched one calendar month at a time.
class AvailabilityCache extends ChangeNotifier {
  AvailabilityCache(this._state, this.partnerId);
  final AppState _state;
  final String partnerId;

  final Map<DateTime, DayAvailability> _days = {};
  final Set<DateTime> _loading = {};
  final Set<DateTime> _loaded = {};
  final Map<DateTime, String> _errors = {};
  bool _disposed = false;
  int _generation = 0;

  DayAvailability? day(DateTime d) => _days[dayOnly(d)];
  bool loading(DateTime month) => _loading.contains(month);
  String? error(DateTime month) => _errors[month];

  Future<void> loadMonth(DateTime month, {bool force = false}) async {
    if (_loading.contains(month) || (!force && _loaded.contains(month))) return;
    final gen = _generation;
    _loading.add(month);
    _errors.remove(month);
    try {
      final today = dayOnly(DateTime.now());
      final from = month.isBefore(today) ? today : month;
      final days = await _state.availabilityBetween(partnerId, from, DateTime(month.year, month.month + 1, 0));
      if (gen != _generation) return;
      _loaded.add(month);
      for (final d in days) {
        _days[dayOnly(d.date)] = d;
      }
    } on ApiException catch (e) {
      if (gen == _generation) _errors[month] = e.userMessage;
    } finally {
      if (gen == _generation) _loading.remove(month);
      if (!_disposed) notifyListeners();
    }
  }

  /// Forgets everything; calendars on screen fetch their month again.
  void reload() {
    _generation++;
    _days.clear();
    _loaded.clear();
    _errors.clear();
    _loading.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Month calendar for picking shoot dates. Only days the server says are open
/// can be tapped, from tomorrow to a year ahead.
class BookingCalendar extends StatefulWidget {
  final AvailabilityCache availability;
  final Set<DateTime> selected;

  /// 1 = tapping another day moves the selection.
  final int maxSelected;

  /// Days that stay pickable even if busy (the booking being moved holds them).
  final Set<DateTime> alwaysOpen;
  final ValueChanged<Set<DateTime>> onChanged;
  const BookingCalendar({
    super.key,
    required this.availability,
    required this.selected,
    this.maxSelected = 1,
    this.alwaysOpen = const {},
    required this.onChanged,
  });

  @override
  State<BookingCalendar> createState() => _BookingCalendarState();
}

class _BookingCalendarState extends State<BookingCalendar> {
  late final DateTime _first;
  late final DateTime _last;
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final today = dayOnly(DateTime.now());
    _first = DateTime(today.year, today.month, today.day + 1);
    _last = DateTime(today.year, today.month, today.day + 365);
    final start = widget.selected.isEmpty ? _first : widget.selected.reduce((a, b) => a.isBefore(b) ? a : b);
    _month = DateTime(start.year, start.month);
    widget.availability.addListener(_changed);
    widget.availability.loadMonth(_month);
  }

  @override
  void dispose() {
    widget.availability.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // After reload() this month is empty again; after an error we wait for a tap.
    if (widget.availability.error(_month) == null) widget.availability.loadMonth(_month);
    setState(() {});
  }

  bool get _canPrev => DateTime(_month.year, _month.month).isAfter(DateTime(_first.year, _first.month));
  bool get _canNext => DateTime(_month.year, _month.month + 1).isBefore(_last);

  void _shift(int by) {
    setState(() => _month = DateTime(_month.year, _month.month + by));
    widget.availability.loadMonth(_month);
  }

  bool _open(DateTime d) {
    if (d.isBefore(_first) || d.isAfter(_last)) return false;
    return widget.alwaysOpen.contains(d) || (widget.availability.day(d)?.available ?? false);
  }

  void _tap(DateTime d) {
    final next = {...widget.selected};
    if (widget.maxSelected == 1) {
      next
        ..clear()
        ..add(d);
    } else if (!next.remove(d)) {
      if (next.length >= widget.maxSelected) {
        showToast(context, tr('You can pick {0} dates. Untick one first.', [widget.maxSelected]), icon: Icons.info_outline_rounded);
        return;
      }
      next.add(d);
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.availability;
    final lead = _month.weekday - 1; // Monday first
    final count = DateTime(_month.year, _month.month + 1, 0).day;
    final loading = a.loading(_month);
    final error = a.error(_month);

    return Card2(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Column(children: [
        Row(children: [
          const SizedBox(width: 6),
          Expanded(child: Text('${monthLong(_month.month)} ${_month.year}', style: Txt.h3)),
          _arrow(Icons.chevron_left_rounded, tr('Previous month'), _canPrev ? () => _shift(-1) : null),
          _arrow(Icons.chevron_right_rounded, tr('Next month'), _canNext ? () => _shift(1) : null),
        ]),
        Row(children: [
          for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Expanded(child: Center(child: Text(d, style: Txt.tiny))),
        ]),
        const SizedBox(height: 4),
        if (error != null)
          ErrorRetry(message: error, onRetry: () => a.loadMonth(_month, force: true))
        else
          AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: loading ? 0.35 : 1,
            child: GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: lead + count,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 1.05),
              itemBuilder: (_, i) {
                if (i < lead) return const SizedBox.shrink();
                final d = DateTime(_month.year, _month.month, i - lead + 1);
                final sel = widget.selected.contains(d);
                final open = _open(d);
                final booked = a.day(d)?.reason == 'booked' && !open;
                return Semantics(
                  button: open,
                  selected: sel,
                  label: '${dateLabel(d)}${open ? '' : tr(', not available')}',
                  excludeSemantics: true,
                  onTap: open ? () => _tap(d) : null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: open ? () => _tap(d) : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: const EdgeInsets.all(3),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sel ? AppColors.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${d.day}',
                        style: Txt.body.copyWith(
                          fontWeight: open ? FontWeight.w600 : FontWeight.w400,
                          color: sel ? AppColors.onPrimary : (open ? AppColors.text : AppColors.muted.withValues(alpha: 0.5)),
                          decoration: booked ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ]),
    );
  }

  Widget _arrow(IconData icon, String label, VoidCallback? onTap) => IconButton(
        tooltip: label,
        onPressed: onTap,
        icon: Icon(icon, size: 22, color: onTap == null ? AppColors.muted.withValues(alpha: 0.35) : AppColors.text),
      );
}

/// True when [hours] from [start] fit before closing and touch no busy hour.
bool hoursFree(int start, int hours, int close, Set<int> busy) {
  if (start + hours > close) return false;
  for (var h = start; h < start + hours; h++) {
    if (busy.contains(h)) return false;
  }
  return true;
}

/// Start-time picker for hourly studio bookings.
class HourGrid extends StatelessWidget {
  final int open, close, hours;
  final Set<int> busy;
  final int? start;
  final ValueChanged<int> onChanged;
  const HourGrid({
    super.key,
    required this.open,
    required this.close,
    required this.hours,
    required this.busy,
    required this.start,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: (close - open).clamp(0, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.4,
      ),
      itemBuilder: (_, i) {
        final h = open + i;
        final booked = busy.contains(h);
        final free = hoursFree(h, hours, close, busy);
        final sel = start == h;
        final inRange = start != null && h > start! && h < start! + hours;
        return Pressable(
          onTap: free ? () => onChanged(h) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: sel ? AppColors.primary : (inRange ? AppColors.accentSoft : AppColors.surface),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: sel ? Colors.transparent : AppColors.border),
            ),
            child: Text(
              hourLabel(h),
              style: Txt.small.copyWith(
                color: sel
                    ? AppColors.onPrimary
                    : (free || inRange ? AppColors.text : AppColors.muted.withValues(alpha: 0.5)),
                decoration: booked ? TextDecoration.lineThrough : null,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      },
    );
  }
}
