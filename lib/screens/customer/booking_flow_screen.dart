import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/mock_data.dart' show shootTypes;
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/booking_calendar.dart';
import '../../widgets/common.dart';
import '../../widgets/package_widgets.dart';
import '../shared/account_screens.dart' show ChangePhoneScreen;
import '../shared/booking_detail_screen.dart';
import '../shared/pay_booking.dart';
import 'booking_success_screen.dart';

/// 2-step booking: Schedule (live price) → Review & pay the advance.
///
/// Step 1 ends with a server quote, which also checks the time is free. Pay
/// holds the time for 10 minutes and opens the checkout; going back releases it.
/// Studios book by the hour or day, everyone else by date.
class BookingFlowScreen extends StatefulWidget {
  final Vendor vendor;
  final Package? initialPackage;
  const BookingFlowScreen({
    super.key,
    required this.vendor,
    this.initialPackage,
  });

  @override
  State<BookingFlowScreen> createState() => _BookingFlowScreenState();
}

class _BookingFlowScreenState extends State<BookingFlowScreen> {
  final _pages = PageController();
  int _step = 0;

  bool _fullDay = false;
  Set<DateTime> _dates = {};
  int? _startHour;
  int _hours = 2;
  late String _shootType;
  late final TextEditingController _location;
  final _notes = TextEditingController();
  final Set<String> _addOnIds = {};
  late final AvailabilityCache _availability;

  /// Freelancers and creators: the chosen package, or null for the day rate.
  Package? _package;

  /// Events picked inside a multi-event package (ids).
  final Set<String> _partIds = {};

  /// The server's price for the current selection.
  BookingQuote? _quote;

  /// The time we locked, and the details it was made with.
  Booking? _held;
  BookingRequest? _heldRequest;

  /// Waiting on the server (quote, hold, release).
  bool _busy = false;

  /// The checkout finished and the payment is being confirmed.
  bool _confirming = false;

  bool get _wholePackage => _package == null || !_package!.hasParts || _partIds.length == _package!.parts.length;
  /// Empty for a combo: it's booked whole.
  List<SubPackage> get _parts => [for (final e in _package?.parts ?? const <SubPackage>[]) if (_package!.hasParts && _partIds.contains(e.id)) e];

  Vendor get v => widget.vendor;
  bool get _byDate => !v.isStudio;
  int get _open => v.openHour;
  int get _close => v.closeHour;
  List<DateTime> get _sortedDates => _dates.toList()..sort();
  DateTime? get _date => _dates.isEmpty ? null : _sortedDates.first;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    _availability = AvailabilityCache(state, v.id)..addListener(_onAvailability);
    if (_hours < v.minHours) _hours = v.minHours;
    if (_byDate) {
      final packages = _ordered(state.catalogueFor(v.id));
      // Start with a real offering; the day rate is only for partners who
      // have no packages.
      _package = widget.initialPackage ?? packages.firstOrNull;
      _partIds.addAll(_package?.parts.map((e) => e.id) ?? const <String>[]);
    } else {
      _fullDay = v.hourlyRate == 0 && v.dayRate > 0;
    }
    _shootType = _package?.occasion ?? v.specialties.firstOrNull ?? shootTypes.first;
    _location = TextEditingController(text: v.isStudio ? (v.address ?? '${v.name}, ${v.area}') : state.user?.area ?? '');
  }

  @override
  void dispose() {
    _availability
      ..removeListener(_onAvailability)
      ..dispose();
    _pages.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// As listed: each main package's sub packages, then the rest.
  static List<Package> _ordered(Catalogue c) => [for (final g in c.groups) ...c.packagesIn(g.id), ...c.loosePackages];

  void _onAvailability() {
    if (mounted) setState(() {});
  }

  // ── pricing (an estimate while choosing; the quote on step 2 is the server's) ──
  /// What can go with the chosen package: its own add-ons, its main package's, and general ones.
  List<AddOn> get _allAddOns => context.read<AppState>().catalogueFor(v.id).addOnsFor(_byDate ? _package : null);
  int get _addOnsTotal => _allAddOns.where((a) => _addOnIds.contains(a.id)).fold(0, (s, a) => s + a.price);
  int get _base => _byDate
      ? (_package == null ? v.dayRate * (_dates.isEmpty ? 1 : _dates.length) : _package!.priceFor(_parts))
      : (_fullDay ? v.dayRate : v.hourlyRate * _hours);
  int get _total => _base + _addOnsTotal;

  // ── studio hours ──
  Set<int> get _busyHours => _date == null ? const {} : _availability.day(_date!)?.busyHours ?? const {};
  bool get _dayPartlyBooked => _busyHours.any((h) => h >= _open && h < _close);

  bool get _canContinue {
    if (_busy || _confirming) return false;
    if (_step == 1) return _location.text.trim().isNotEmpty;
    if (_dates.isEmpty) return false;
    if (_byDate) return _package == null || !_package!.hasParts || _partIds.isNotEmpty;
    return _fullDay ? !_dayPartlyBooked : _startHour != null;
  }

  BookingRequest get _request => BookingRequest(
        partnerId: v.id,
        dates: _sortedDates,
        fullDay: !_byDate && _fullDay,
        startHour: _byDate || _fullDay ? null : _startHour,
        hours: _byDate || _fullDay ? null : _hours,
        packageId: _byDate ? _package?.id : null,
        partIds: [for (final p in _parts) p.id],
        addOnIds: _addOnIds.toList(),
        shootType: _shootType,
        location: _location.text.trim(),
        notes: _notes.text.trim(),
      );

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
    _pages.animateToPage(
      step,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
  }

  /// Step 1 → 2: the server prices the selection and checks it's still free.
  Future<void> _continue() async {
    setState(() => _busy = true);
    try {
      final q = await context.read<AppState>().quote(_request);
      if (!mounted) return;
      _quote = q;
      _go(1);
    } on ApiException catch (e) {
      if (mounted) _refused(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Someone else took the time, or the partner closed the day: reload the
  /// calendar and let the client pick again.
  void _refused(ApiException e) {
    showError(context, e);
    if (e.code == 'SLOT_TAKEN' || e.code == 'NOT_AVAILABLE') {
      setState(() {
        _startHour = null;
        _dates = {};
      });
      _availability.reload();
      if (_step == 1) _go(0);
    } else if (e.code == 'PHONE_NOT_VERIFIED') {
      Navigator.of(context).push(fadeRoute(const ChangePhoneScreen()));
    }
  }

  /// Back to step 1, freeing the held time first so it can be picked again.
  Future<void> _back() async {
    if (_busy || _confirming) return;
    if (_step == 0) return Navigator.pop(context);
    setState(() => _busy = true);
    final free = await _release();
    if (!mounted) return;
    setState(() => _busy = false);
    if (free) _go(0);
  }

  /// True when no hold is left. If the payment went through after all, this
  /// opens the booking instead and returns false.
  Future<bool> _release() async {
    final held = _held;
    if (held == null) return true;
    final state = context.read<AppState>();
    try {
      final b = await state.cancelBooking(held);
      _held = null;
      if (b.status == BookingStatus.expired) return true;
      if (mounted) _done(b);
      return false;
    } on ApiException catch (e) {
      if (e.code == 'INVALID_STATUS') {
        try {
          final b = await state.refreshBooking(held.id);
          _held = null;
          if (b.status == BookingStatus.expired) return true;
          if (mounted) _done(b);
          return false;
        } on ApiException catch (e) {
          if (mounted) showError(context, e);
          return false;
        }
      }
      if (mounted) showError(context, e);
      return false;
    }
  }

  bool _heldStillGood(BookingRequest r) {
    final until = _held?.holdExpiresAt;
    return _held != null &&
        _heldRequest?.location == r.location &&
        _heldRequest?.notes == r.notes &&
        (until == null || until.isAfter(DateTime.now().add(const Duration(seconds: 30))));
  }

  Future<void> _pay() async {
    FocusScope.of(context).unfocus();
    final state = context.read<AppState>();
    final request = _request;
    setState(() => _busy = true);
    try {
      if (!_heldStillGood(request)) {
        if (!await _release()) return;
        _held = await state.holdBooking(request);
        _heldRequest = request;
      }
      if (!mounted) return;
      final result = await payForBooking(context, _held!, onConfirming: () {
        if (mounted) setState(() => _confirming = true);
      });
      if (!mounted) return;
      switch (result) {
        case PaySettled(:final booking):
          _done(booking);
        case PayConfirming():
          Navigator.of(context).popUntil((r) => r.isFirst);
        case PayNotDone():
          // The hold may have run out meanwhile.
          if (state.bookingById(_held!.id)?.status != BookingStatus.held) _held = null;
      }
    } on ApiException catch (e) {
      if (mounted) _refused(e);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _confirming = false;
        });
      }
    }
  }

  void _done(Booking b) {
    HapticFeedback.heavyImpact();
    Navigator.of(context).pushReplacement(
      // Paid after the hold ran out and the time was gone: already refunded.
      fadeRoute(b.status == BookingStatus.cancelled ? BookingDetailScreen(bookingId: b.id) : BookingSuccessScreen(booking: b)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 0 && !_busy && !_confirming,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) _back();
      },
      child: Scaffold(
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                    child: Row(
                      children: [
                        IconBtn(icon: Icons.arrow_back_ios_new_rounded, onTap: _back),
                        const SizedBox(width: 12),
                        Avatar(url: v.avatar, name: v.name, size: 40),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tr('Book {0}', [v.name]), style: Txt.h3, overflow: TextOverflow.ellipsis),
                              Text(tr('Step {0} of 2', [_step + 1]), style: Txt.small),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _StepIndicator(step: _step),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: PageView(
                      controller: _pages,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [_byDate ? _dateSchedule() : _studioSchedule(), _payment()],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(left: 0, right: 0, bottom: 0, child: _bottomBar()),
            if (_confirming) const _PayingOverlay(),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── Step 1: freelancers & creators ─────────────────────────

  Widget _dateSchedule() {
    final state = context.watch<AppState>();
    final catalogue = state.catalogueFor(v.id);
    final packages = _ordered(catalogue);
    final visiblePackages = widget.initialPackage == null ? packages : packages.where((p) => p.id == widget.initialPackage!.id).toList();
    String? groupName(Package? p) => catalogue.groups.where((g) => g.id == p?.groupId).firstOrNull?.name;

    void choose(Package p) => setState(() {
          if (_package?.id != p.id) {
            _partIds
              ..clear()
              ..addAll(p.parts.map((e) => e.id));
          }
          _package = p;
          _shootType = p.occasion;
          // Add-ons of another package can't be booked with this one.
          final fit = {for (final a in _allAddOns) a.id};
          _addOnIds.retainWhere(fit.contains);
        });

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 160),
      children: [
        Text(packages.isEmpty ? tr('Book a full day') : tr('Choose a package'), style: Txt.h1.copyWith(fontSize: 20))
            .animate()
            .fadeIn()
            .slideY(begin: 0.2),
        const SizedBox(height: 8),
        if (packages.isEmpty)
          _FullDayOption(price: v.dayRate, selected: true, onTap: () {})
        else
          for (final (i, p) in visiblePackages.indexed) ...[
            if (catalogue.groups.isNotEmpty && (i == 0 || groupName(p) != groupName(visiblePackages[i - 1])))
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 6 : 20),
                child: Text(groupName(p) ?? tr('Other packages'), style: Txt.small.copyWith(fontWeight: FontWeight.w600)),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _PackagePickerTile(p, selected: _package?.id == p.id, onTap: () => choose(p)),
            ),
          ],
        if (_package != null && _package!.hasParts) ...[
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(child: Text(tr('Services'), style: Txt.h3)),
              Text(
                _wholePackage ? tr('Complete package') : tr('{0} of {1} selected', [_partIds.length, _package!.parts.length]),
                style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(tr('Untick anything you don\'t need.'), style: Txt.small),
          const SizedBox(height: 10),
          Card2(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Column(
              children: [
                for (final (i, e) in _package!.parts.indexed) ...[
                  if (i > 0) Divider(height: 1, color: AppColors.border),
                  SubPackageRow(
                    e,
                    selected: _partIds.contains(e.id),
                    onTap: () => setState(() => _partIds.contains(e.id) ? _partIds.remove(e.id) : _partIds.add(e.id)),
                  ),
                ],
              ],
            ),
          ),
          if (_partIds.isEmpty) ...[
            const SizedBox(height: 8),
            Text(tr('Pick at least one service'), style: Txt.small.copyWith(color: AppColors.danger)),
          ],
        ],
        const SizedBox(height: 26),
        Text(tr('Select dates'), style: Txt.h3),
        const SizedBox(height: 4),
        Text(tr('One date, or up to 10 for a longer shoot'), style: Txt.small),
        const SizedBox(height: 12),
        BookingCalendar(
          availability: _availability,
          selected: _dates,
          maxSelected: 10,
          onChanged: (d) => setState(() => _dates = d),
        ),
        if (_dates.isNotEmpty) ...[
          const SizedBox(height: 14),
          _infoRow(Icons.check_circle_rounded, AppColors.success, _sortedDates.map(dateLabel).join(', ')),
          if (_package == null && _dates.length > 1) ...[
            const SizedBox(height: 8),
            _infoRow(Icons.receipt_long_rounded, AppColors.accent, tr('{0} × {1} days = {2}', [money(v.dayRate), _dates.length, money(_base)])),
          ],
        ],
        ..._addOnsSection(),
      ],
    );
  }

  // ───────────────────────── Step 1: studios ─────────────────────────

  Widget _studioSchedule() {
    final booked = _busyHours;
    final both = v.hourlyRate > 0 && v.dayRate > 0;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 160),
      children: [
        Text(tr('When do you need the studio?'), style: Txt.h1.copyWith(fontSize: 20)).animate().fadeIn().slideY(begin: 0.2),
        const SizedBox(height: 18),
        if (both) ...[
          SegmentedToggle(
            options: [tr('By the hour'), tr('Full day')],
            icons: const [Icons.schedule_rounded, Icons.wb_sunny_rounded],
            index: _fullDay ? 1 : 0,
            onChanged: (i) => setState(() => _fullDay = i == 1),
          ),
          const SizedBox(height: 20),
        ],
        BookingCalendar(
          availability: _availability,
          selected: _dates,
          onChanged: (d) => setState(() {
            _dates = d;
            _startHour = null;
          }),
        ),
        const SizedBox(height: 24),
        if (_fullDay)
          _fullDayCard()
        else ...[
          Row(
            children: [
              Text(tr('Duration'), style: Txt.h3),
              const Spacer(),
              _Stepper(
                value: _hours,
                min: v.minHours,
                max: (_close - _open).clamp(v.minHours, 24),
                onChanged: (h) => setState(() {
                  _hours = h;
                  if (_startHour != null && !hoursFree(_startHour!, _hours, _close, booked)) _startHour = null;
                }),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(tr('Start time'), style: Txt.h3),
          const SizedBox(height: 12),
          if (_date == null)
            Text(tr('Pick a date to see free hours.'), style: Txt.bodyMuted)
          else
            HourGrid(
              open: _open,
              close: _close,
              hours: _hours,
              busy: booked,
              start: _startHour,
              onChanged: (h) => setState(() => _startHour = h),
            ),
          if (_startHour != null) ...[
            const SizedBox(height: 16),
            _infoRow(
              Icons.check_circle_rounded,
              AppColors.success,
              '${dateLabel(_date!)} · ${hourLabel(_startHour!)} – ${hourLabel(_startHour! + _hours)}',
            ),
          ],
        ],
        ..._addOnsSection(),
      ],
    );
  }

  Widget _fullDayCard() {
    final saved = v.hourlyRate * (_close - _open) - v.dayRate;
    return Card2(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(tr('Full day'), style: Txt.h3)),
              Text(money(v.dayRate), style: Txt.h3),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${hourLabel(_open)} – ${hourLabel(_close)}${v.hourlyRate > 0 && saved > 0 ? tr(' · saves {0}', [money(saved)]) : ''}',
            style: Txt.small,
          ),
          if (_date != null && _dayPartlyBooked) ...[
            const SizedBox(height: 10),
            Text(tr('Some hours are already booked on this day. Pick another date.'), style: Txt.small.copyWith(color: AppColors.danger)),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, Color color, String text) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Txt.body)),
        ],
      );

  /// Add-ons, picked on the schedule step so the price updates live.
  List<Widget> _addOnsSection() {
    if (_allAddOns.isEmpty) return const [];
    return [
      const SizedBox(height: 26),
      Row(
        children: [
          Expanded(child: Text(tr('Add-ons'), style: Txt.h3)),
          Text(_addOnIds.isEmpty ? tr('Optional') : '+${money(_addOnsTotal)}', style: Txt.small),
        ],
      ),
      const SizedBox(height: 12),
      for (final a in _allAddOns)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _AddOnTile(
            addOn: a,
            selected: _addOnIds.contains(a.id),
            onTap: () => setState(() => _addOnIds.contains(a.id) ? _addOnIds.remove(a.id) : _addOnIds.add(a.id)),
          ),
        ),
    ];
  }

  // ───────────────────────── Step 2: review & pay ─────────────────────────
  Widget _payment() {
    final q = _quote;
    if (q == null) return const SizedBox.shrink();
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 160),
      children: [
        Text(tr('Review & pay'), style: Txt.h1.copyWith(fontSize: 20)),
        const SizedBox(height: 18),
        Card2(
          child: Column(
            children: [
              _kv(_dates.length > 1 ? tr('Dates') : tr('Date'), _sortedDates.map(dateLabel).join(', ')),
              if (_byDate)
                _kv(_package == null ? tr('Booking') : tr('Package'), _package?.name ?? tr('Full day'))
              else
                _kv(
                  tr('Time'),
                  _fullDay || _startHour == null ? tr('Full day') : '${hourLabel(_startHour!)} – ${hourLabel(_startHour! + _hours)}',
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Card2(
          child: Column(
            children: [
              // A package made of events is listed at ₹0; its events carry the price.
              for (final i in q.items)
                if (i.amount > 0) _price(i.label, money(i.amount)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Divider(color: AppColors.border, height: 1),
              ),
              _price(tr('Total'), money(q.total), bold: true),
              const SizedBox(height: 8),
              _price(tr('Pay now ({0}%)', [q.advancePercent]), money(q.advance), bold: true),
              _price(tr('Pay {0} directly', [v.isStudio ? tr('the studio') : v.name.split(' ').first]), money(q.balance)),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(v.isStudio ? tr('Studio address') : tr('Shoot location'), style: Txt.h3),
        const SizedBox(height: 10),
        TextField(
          controller: _location,
          readOnly: v.isStudio,
          maxLength: 300,
          onChanged: (_) => setState(() {}),
          style: Txt.body,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            counterText: '',
            prefixIcon: Icon(Icons.location_on_outlined, color: AppColors.accent),
            hintText: tr('Where should they come?'),
          ),
        ),
        if (_location.text.trim().isEmpty) ...[
          const SizedBox(height: 6),
          Text(tr('Add a location to continue'), style: Txt.small.copyWith(color: AppColors.danger)),
        ],
        const SizedBox(height: 18),
        Text(tr('Notes (optional)'), style: Txt.h3),
        const SizedBox(height: 10),
        TextField(
          controller: _notes,
          maxLines: 3,
          maxLength: 1000,
          style: Txt.body,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            counterText: '',
            hintText: tr('Timings, mood, number of people…'),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          tr('Full refund if {0} can\'t take it, or if you cancel 7 days or more before the shoot. 50% up to 48 hours before.', [v.isStudio ? tr('the studio') : v.name.split(' ').first]),
          style: Txt.small,
        ),
      ],
    );
  }

  Widget _kv(String k, String val) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 74, child: Text(k, style: Txt.small)),
            Expanded(child: Text(val, style: Txt.body, textAlign: TextAlign.right)),
          ],
        ),
      );

  Widget _price(String k, String val, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(k, maxLines: 2, overflow: TextOverflow.ellipsis, style: bold ? Txt.h3 : Txt.bodyMuted),
            ),
            const SizedBox(width: 12),
            Text(val, style: bold ? Txt.h3 : Txt.body),
          ],
        ),
      );

  // ───────────────────────── Bottom bar ─────────────────────────
  Widget _bottomBar() {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 14 + MediaQuery.of(context).padding.bottom),
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.9),
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              if (_step == 0) ...[
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Total'), style: Txt.small),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Text(money(_total), key: ValueKey(_total), style: Txt.h2),
                    ),
                  ],
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: GradientButton(
                  label: _step == 0 ? tr('Continue') : tr('Pay {0}', [money(_quote?.advance ?? 0)]),
                  icon: _step == 1 ? Icons.lock_rounded : Icons.arrow_forward_rounded,
                  loading: _busy,
                  onTap: _busy ? () {} : (_canContinue ? (_step == 0 ? _continue : _pay) : null),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullDayOption extends StatelessWidget {
  final int price;
  final bool selected;
  final VoidCallback onTap;
  const _FullDayOption({
    required this.price,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: selected ? AppColors.surface : AppColors.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.wb_sunny_rounded,
                size: 20,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Full day'), style: Txt.h3.copyWith(fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(tr('Whole-day coverage'), style: Txt.small),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(money(price), style: Txt.h3.copyWith(fontSize: 15)),
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: selected ? AppColors.gradient : null,
                border: Border.all(
                  color: selected ? Colors.transparent : AppColors.muted,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: AppColors.onPrimary,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// A deliberately compact package selector for the schedule step. Package
/// contents and service choices are revealed only after the client chooses it.
class _PackagePickerTile extends StatelessWidget {
  final Package package;
  final bool selected;
  final VoidCallback onTap;
  const _PackagePickerTile(
    this.package, {
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final serviceLabel = package.hasParts
        ? tr('{0} bookable services', [package.parts.length])
        : package.combo
            ? package.parts.map((p) => tr(p.name)).join(' + ')
            : tr(package.duration);
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: selected ? AppColors.surface : AppColors.surface2,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(package.icon, color: AppColors.accent, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(package.name, style: Txt.h3),
                  const SizedBox(height: 2),
                  if (serviceLabel.isNotEmpty) Text(serviceLabel, style: Txt.small),
                  if (package.badge != null) ...[const SizedBox(height: 6), PackageBadge(package.badge!)],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(money(package.price), style: Txt.h3),
                Text(
                  package.hasParts ? tr('all services') : package.combo ? tr('combo price') : tr('per package'),
                  style: Txt.small.copyWith(fontSize: 10),
                ),
              ],
            ),
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: selected ? AppColors.gradient : null,
                border: Border.all(
                  color: selected ? Colors.transparent : AppColors.muted,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: AppColors.onPrimary,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _AddOnTile extends StatelessWidget {
  final AddOn addOn;
  final bool selected;
  final VoidCallback onTap;
  const _AddOnTile({
    required this.addOn,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected ? AppColors.surface : AppColors.surface2,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(addOn.icon, size: 19, color: AppColors.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(addOn.name, style: Txt.h3),
                  if (addOn.description.isNotEmpty)
                    Text(
                      addOn.description,
                      style: Txt.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('+${money(addOn.price)}', style: Txt.h3),
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                gradient: selected ? AppColors.gradient : null,
                border: Border.all(
                  color: selected ? Colors.transparent : AppColors.muted,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: AppColors.onPrimary,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _StepIndicator extends StatelessWidget {
  final int step;
  const _StepIndicator({required this.step});
  static const _labels = ['Schedule', 'Payment'];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(_labels.length, (i) {
        final done = i < step;
        final active = i == step;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i < _labels.length - 1 ? 8 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(
                    children: [
                      Container(height: 5, color: AppColors.surface2),
                      AnimatedFractionallySizedBox(
                        duration: const Duration(milliseconds: 450),
                        curve: Curves.easeOutCubic,
                        widthFactor: done || active ? 1 : 0,
                        child: Container(
                          height: 5,
                          decoration: BoxDecoration(
                            gradient: AppColors.gradient,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (done)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: AppColors.success,
                      ),
                    if (done) const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        tr(_labels[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.small.copyWith(
                          color: active || done
                              ? AppColors.text
                              : AppColors.muted,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class _Stepper extends StatelessWidget {
  final int value, min, max;
  final ValueChanged<int> onChanged;
  const _Stepper({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData i, bool enabled, VoidCallback f) => Pressable(
      onTap: enabled ? f : null,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: enabled ? AppColors.surface2 : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          i,
          size: 18,
          color: enabled
              ? AppColors.text
              : AppColors.muted.withValues(alpha: 0.4),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          btn(Icons.remove_rounded, value > min, () => onChanged(value - 1)),
          SizedBox(
            width: 70,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Text(
                tr('{0} hr{1}', [value, value > 1 ? 's' : '']),
                key: ValueKey(value),
                textAlign: TextAlign.center,
                style: Txt.h3,
              ),
            ),
          ),
          btn(Icons.add_rounded, value < max, () => onChanged(value + 1)),
        ],
      ),
    );
  }
}

class _PayingOverlay extends StatelessWidget {
  const _PayingOverlay();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          color: AppColors.bg.withValues(alpha: 0.8),
          alignment: Alignment.center,
          child:
              Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 96,
                            height: 96,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: AppColors.primary,
                            ),
                          ),
                          Container(
                                width: 70,
                                height: 70,
                                decoration: BoxDecoration(
                                  gradient: AppColors.gradient,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.lock_rounded,
                                  color: AppColors.onPrimary,
                                  size: 30,
                                ),
                              )
                              .animate(onPlay: (c) => c.repeat(reverse: true))
                              .scale(
                                begin: const Offset(0.92, 0.92),
                                end: const Offset(1.04, 1.04),
                                duration: 700.ms,
                              ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(tr('Finishing your booking'), style: Txt.h3),
                      const SizedBox(height: 6),
                      Text(tr('Please don\'t close the app'), style: Txt.small),
                    ],
                  )
                  .animate()
                  .fadeIn(duration: 250.ms)
                  .scale(begin: const Offset(0.9, 0.9)),
        ),
      ),
    );
  }
}
