import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/booking_calendar.dart';
import '../../widgets/common.dart';

/// Confirms a cancel or decline, with an optional reason.
/// Returns null when dismissed, otherwise the reason ('' when left blank).
Future<String?> askReason(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  bool withReason = true,
  String hint = 'Reason (optional)',

  /// The confirm button waits for at least 3 characters.
  bool requireReason = false,
  int maxLength = 200,
}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReasonSheet(
        title: title,
        body: body,
        confirm: confirm,
        withReason: withReason,
        hint: tr(hint),
        requireReason: requireReason,
        maxLength: maxLength,
      ),
    );

class _ReasonSheet extends StatefulWidget {
  final String title, body, confirm, hint;
  final bool withReason, requireReason;
  final int maxLength;
  const _ReasonSheet({
    required this.title,
    required this.body,
    required this.confirm,
    required this.withReason,
    this.hint = 'Reason (optional)',
    this.requireReason = false,
    this.maxLength = 200,
  });

  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SheetContainer(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.title, style: Txt.h1),
            const SizedBox(height: 4),
            Text(widget.body, style: Txt.bodyMuted),
            if (widget.withReason) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _reason,
                maxLength: widget.maxLength,
                minLines: widget.requireReason ? 2 : 1,
                maxLines: widget.requireReason ? 4 : 1,
                autofocus: widget.requireReason,
                onChanged: (_) => setState(() {}),
                style: Txt.body,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(hintText: widget.hint, counterText: ''),
              ),
            ],
            const SizedBox(height: 16),
            GradientButton(
              label: widget.confirm,
              onTap: widget.requireReason && _reason.text.trim().length < 3 ? null : () => Navigator.pop(context, _reason.text.trim()),
            ),
            const SizedBox(height: 10),
            OutlineBtn(label: tr('Go back'), onTap: () => Navigator.pop(context)),
          ]),
        ),
      );
}

/// One review, 1–5 stars. Returns true once it's saved.
Future<bool?> showReviewSheet(BuildContext context, Booking b) =>
    showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _ReviewSheet(b));

class _ReviewSheet extends StatefulWidget {
  final Booking b;
  const _ReviewSheet(this.b);

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  final _text = TextEditingController();
  int _stars = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().reviewBooking(widget.b, rating: _stars, text: _text.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.userMessage;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SheetContainer(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('How was {0}?', [widget.b.partnerName]), style: Txt.h1),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: tr('{0} star{1}', [i, i == 1 ? '' : 's']),
                  onPressed: () => setState(() => _stars = i),
                  icon: Icon(
                    i <= _stars ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 34,
                    color: i <= _stars ? AppColors.secondary : AppColors.muted,
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              maxLines: 3,
              maxLength: 1000,
              style: Txt.body,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: tr('What stood out? (optional)'), counterText: ''),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: Txt.small.copyWith(color: AppColors.danger)),
            ],
            const SizedBox(height: 16),
            GradientButton(label: tr('Post review'), loading: _busy, onTap: _stars == 0 ? null : _send),
          ]),
        ),
      );
}

/// Moves a booking to new dates (same number of days, same length and price).
/// Returns true once the server has moved it.
Future<bool?> showRescheduleSheet(BuildContext context, Booking b) => showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RescheduleSheet(b),
    );

class _RescheduleSheet extends StatefulWidget {
  final Booking b;
  const _RescheduleSheet(this.b);

  @override
  State<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<_RescheduleSheet> {
  Booking get b => widget.b;
  late final AvailabilityCache _availability;
  late Set<DateTime> _dates = b.dates.toSet();
  late int? _start = b.startHour;
  Vendor? _studio;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    _availability = AvailabilityCache(state, b.partnerId)..addListener(_refresh);
    if (b.isHourly) _loadStudio(state);
  }

  /// Opening hours for the time grid.
  Future<void> _loadStudio(AppState state) async {
    setState(() => _error = null);
    try {
      final v = state.detailFor(b.partnerId) ?? await state.loadPartner(b.partnerId);
      if (mounted) setState(() => _studio = v);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _availability
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  /// Busy hours on the picked day, minus the ones this booking holds itself.
  Set<int> get _busyHours {
    if (_dates.isEmpty) return const {};
    final busy = {...?_availability.day(_dates.first)?.busyHours};
    if (b.isHourly && sameDay(_dates.first, b.start)) {
      busy.removeWhere((h) => h >= b.startHour! && h < b.startHour! + b.hours!);
    }
    return busy;
  }

  bool get _changed => !(_dates.length == b.dates.length && _dates.containsAll(b.dates)) || _start != b.startHour;
  bool get _ready => !_busy && _changed && _dates.length == b.dates.length && (!b.isHourly || _start != null);

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().rescheduleBooking(b, _dates.toList()..sort(), startHour: b.isHourly ? _start : null);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.userMessage;
      });
      if (e.code == 'SLOT_TAKEN' || e.code == 'NOT_AVAILABLE') _availability.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = b.dates.length;
    final studio = _studio;
    return SingleChildScrollView(
      child: SheetContainer(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Move your booking'), style: Txt.h1),
          const SizedBox(height: 4),
          Text(n == 1 ? tr('Same price and length. Pick a new date.') : tr('Same price and length. Pick {0} dates ({1} of {2}).', [n, _dates.length, n]), style: Txt.bodyMuted),
          const SizedBox(height: 14),
          BookingCalendar(
            availability: _availability,
            selected: _dates,
            maxSelected: n,
            alwaysOpen: b.dates.toSet(),
            onChanged: (d) => setState(() {
              _dates = d;
              if (b.isHourly) _start = null;
            }),
          ),
          if (b.isHourly && studio != null && _dates.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(tr('Start time'), style: Txt.h3),
            const SizedBox(height: 10),
            HourGrid(
              open: studio.openHour,
              close: studio.closeHour,
              hours: b.hours!,
              busy: _busyHours,
              start: _start,
              onChanged: (h) => setState(() => _start = h),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: Txt.small.copyWith(color: AppColors.danger)),
            if (b.isHourly && studio == null) ...[
              const SizedBox(height: 8),
              OutlineBtn(label: tr('Try again'), onTap: () => _loadStudio(context.read<AppState>())),
            ],
          ],
          const SizedBox(height: 18),
          GradientButton(label: tr('Move booking'), loading: _busy, onTap: _ready || _busy ? _save : null),
        ]),
      ),
    );
  }
}
