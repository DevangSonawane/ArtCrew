import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/enquiries.dart';
import '../../data/gallery.dart' show countLabel;
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../shared/booking_detail_screen.dart';
import '../shared/booking_sheets.dart';
import '../shared/chat_screen.dart';
import 'client_enquiries_screens.dart' show enquiryRequestRows;
import 'enquiry_widgets.dart';
import 'quotation_editor_screen.dart';
import 'quotation_screen.dart';

// ───────────────────────── Inbox ─────────────────────────

/// Partner: every enquiry, in tabs by CRM stage (New, Contacted, …).
class EnquiryInboxScreen extends StatefulWidget {
  const EnquiryInboxScreen({super.key});

  @override
  State<EnquiryInboxScreen> createState() => _EnquiryInboxScreenState();
}

class _EnquiryInboxScreenState extends State<EnquiryInboxScreen> {
  /// null = All.
  CrmStatus? _tab;
  bool _picked = false;
  String _q = '';

  /// Enquiry status filter (null = any).
  EnquiryStatus? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadEnquiries();
    });
  }

  bool _match(Enquiry e) {
    if (_status != null && e.status != _status) return false;
    if (_q.isEmpty) return true;
    final hay = '${e.code} ${e.client?.name ?? ''} ${e.shootType}'.toLowerCase();
    return hay.contains(_q.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final all = state.enquiries.where(_match).toList();
    final counts = {for (final c in CrmStatus.values) c: all.where((e) => e.crmStatus == c).length};
    // Open on New when there is something new, otherwise All.
    if (!_picked && state.enquiriesLoaded) {
      _tab = counts[CrmStatus.fresh]! > 0 ? CrmStatus.fresh : null;
    }
    final list = _tab == null ? all : all.where((e) => e.crmStatus == _tab).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.text,
          onRefresh: state.loadEnquiries,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: [
              Row(children: [
                const BackBtn(),
                const Spacer(),
                OutlineBtn(
                  label: tr('Customers'),
                  icon: Icons.people_outline_rounded,
                  height: 38,
                  onTap: () => Navigator.of(context).push(fadeRoute(const CustomersScreen())),
                ),
              ]),
              const SizedBox(height: 12),
              Text(tr('Enquiries'), style: Txt.display),
              const SizedBox(height: 6),
              Text(tr('Clients asking for a custom quote. Reply with a quotation; they book by paying the advance.'), style: Txt.bodyMuted),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _q = v.trim()),
                    style: Txt.body,
                    decoration: InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: tr('Code, client or shoot type')),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<EnquiryStatus?>(
                  tooltip: tr('Filter by status'),
                  initialValue: _status,
                  color: AppColors.surface,
                  onSelected: (s) => setState(() => _status = s),
                  itemBuilder: (_) => [
                    PopupMenuItem<EnquiryStatus?>(value: null, child: Text(tr('Any status'), style: Txt.body)),
                    for (final s in EnquiryStatus.values) PopupMenuItem(value: s, child: Text(s.partnerLabel, style: Txt.body)),
                  ],
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: _status == null ? AppColors.surface : AppColors.primary,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Icon(Icons.tune_rounded, size: 20, color: _status == null ? AppColors.text : AppColors.onPrimary),
                  ),
                ),
              ]),
              if (_status != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(
                    label: Text(tr('Status: {0}', [_status!.partnerLabel])),
                    onDeleted: () => setState(() => _status = null),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                height: 38,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  _chip(tr('All'), all.length, _tab == null, () => _select(null)),
                  for (final c in CrmStatus.values) _chip(c.label, counts[c]!, _tab == c, () => _select(c), highlight: c == CrmStatus.fresh),
                ]),
              ),
              const SizedBox(height: 14),
              if (!state.enquiriesLoaded && state.enquiriesError != null)
                ErrorRetry(message: state.enquiriesError!, onRetry: state.loadEnquiries)
              else if (!state.enquiriesLoaded)
                for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 72, radius: 14))
              else if (list.isEmpty)
                EmptyState(
                  icon: Icons.inbox_outlined,
                  title: _q.isNotEmpty || _status != null ? tr('No matches') : (_tab == null ? tr('No enquiries yet') : tr('Nothing in {0}', [_tab!.label])),
                  subtitle: _q.isNotEmpty || _status != null
                      ? tr('Try another name, code or status.')
                      : tr('When a client taps "Get quotes" on your profile, their request lands here.'),
                )
              else
                for (final (i, e) in list.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InboxTile(e).animate().fadeIn(delay: (30 * i).ms, duration: 250.ms),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  void _select(CrmStatus? c) => setState(() {
        _picked = true;
        _tab = c;
      });

  Widget _chip(String label, int n, bool on, VoidCallback onTap, {bool highlight = false}) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          showCheckmark: false,
          selected: on,
          onSelected: (_) => onTap(),
          label: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label),
            if (n > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: on ? AppColors.onPrimary.withValues(alpha: 0.2) : (highlight ? AppColors.text : AppColors.surface2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$n',
                  style: Txt.tiny.copyWith(color: on ? AppColors.onPrimary : (highlight ? AppColors.bg : AppColors.text), letterSpacing: Txt.sp(0)),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// One inbox row; also used on the dashboard.
class InboxTile extends StatelessWidget {
  final Enquiry e;
  const InboxTile(this.e, {super.key});

  @override
  Widget build(BuildContext context) {
    final fresh = e.crmStatus == CrmStatus.fresh && e.status.isActive;
    final name = e.client?.name ?? tr('Client');
    return Card2(
      onTap: () => Navigator.of(context).push(fadeRoute(PartnerEnquiryScreen(enquiryId: e.id))),
      child: Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          Avatar(url: e.client?.avatar, name: name, size: 42),
          if (fresh)
            Positioned(
              right: -1,
              top: -1,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(color: AppColors.danger, shape: BoxShape.circle, border: Border.all(color: AppColors.surface, width: 2)),
              ),
            ),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(name, style: Txt.h3.copyWith(fontWeight: fresh ? FontWeight.w700 : FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              Text(timeAgo(e.activity), style: Txt.small.copyWith(fontSize: 11)),
            ]),
            const SizedBox(height: 2),
            Text(
              [if (e.shootType.isNotEmpty) tr(e.shootType), datesLabel(e.dates, show: 1)].join(' · '),
              style: Txt.small,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              EnquiryStatusPill(e.status, partner: true),
              if (e.quotation != null && e.status != EnquiryStatus.open)
                Text(money(e.quotation!.total), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600))
              else if (budgetLabel(e.budgetMin, e.budgetMax) case final b?)
                Text(tr('Budget {0}', [b]), style: Txt.small.copyWith(fontSize: 11)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ───────────────────────── One enquiry (partner) ─────────────────────────

class PartnerEnquiryScreen extends StatefulWidget {
  final String enquiryId;
  const PartnerEnquiryScreen({super.key, required this.enquiryId});

  @override
  State<PartnerEnquiryScreen> createState() => _PartnerEnquiryScreenState();
}

class _PartnerEnquiryScreenState extends State<PartnerEnquiryScreen> {
  String? _error;
  String? _busy;
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await context.read<AppState>().refreshEnquiry(widget.enquiryId);
      if (mounted) setState(() => _error = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _run(String name, Future<void> Function() action, {String? done}) async {
    if (_busy != null) return;
    setState(() => _busy = name);
    await runAction(context, action, done: done);
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _decline(Enquiry e) async {
    final state = context.read<AppState>();
    final reason = await askReason(
      context,
      title: tr('Decline this enquiry?'),
      body: tr('{0} sees your reason.{1}', [e.client?.name ?? tr('The client'), e.hasActiveQuote ? tr(' Your quotation is withdrawn.') : '']),
      hint: tr('e.g. Already booked on the 15th'),
      confirm: tr('Decline'),
      requireReason: true,
      maxLength: 500,
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    await _run('decline', () => state.declineEnquiry(e, reason), done: tr('Enquiry declined'));
  }

  Future<void> _quote(Enquiry e) async {
    final saved = await Navigator.of(context).push<Quotation>(fadeRoute(QuotationEditorScreen(enquiry: e)));
    if (saved != null && mounted) await _load();
  }

  Future<void> _revise(Enquiry e) async {
    final state = context.read<AppState>();
    setState(() => _busy = 'revise');
    try {
      final q = await state.quotation(e.quotation!.id);
      if (!mounted) return;
      setState(() => _busy = null);
      final saved = await Navigator.of(context).push<Quotation>(fadeRoute(QuotationEditorScreen(enquiry: e, quotation: q)));
      if (saved != null && mounted) await _load();
    } catch (err) {
      if (mounted) showError(context, err);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _addNote(Enquiry e) async {
    final text = _note.text.trim();
    if (text.isEmpty) return;
    final state = context.read<AppState>();
    final ok = await runAction(context, () => state.addEnquiryNote(e, text));
    if (ok && mounted) {
      _note.clear();
      FocusScope.of(context).unfocus();
    }
  }

  Future<void> _addFollowup(Enquiry e) async {
    final r = await showModalBottomSheet<(DateTime, String)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FollowupSheet(),
    );
    if (r == null || !mounted) return;
    final state = context.read<AppState>();
    await _run('followup', () => state.addFollowup(e, r.$1, note: r.$2), done: tr('Reminder set for {0}, {1}', [timeLabel(r.$1), relativeDay(r.$1).toLowerCase()]));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final e = state.enquiryById(widget.enquiryId);
    if (e == null) return LoadingScaffold(title: tr('Enquiry'), error: _error, onRetry: _load);
    final c = e.client;
    final name = c?.name ?? tr('Client');
    final older = e.quotations.where((q) => q.id != e.quotation?.id).toList();
    final canQuote = e.status == EnquiryStatus.open && !e.hasActiveQuote;
    final canRevise = e.status.isActive && e.hasActiveQuote;
    void open(Widget w) => Navigator.of(context).push(fadeRoute(w));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          ScreenHeader(e.code.isEmpty ? tr('Enquiry') : tr('Enquiry {0}', [e.code]), trailing: EnquiryStatusPill(e.status, partner: true)),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.text,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                children: [
                  Row(children: [
                    Avatar(url: c?.avatar, name: name, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(name, style: Txt.h2),
                        if (c?.phone != null)
                          GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: c.phone!));
                              showToast(context, tr('Number copied'));
                            },
                            child: Text(c!.phone!, style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                          )
                        else
                          Text(tr('Their number shows once they book you'), style: Txt.small),
                      ]),
                    ),
                  ]),
                  if (_statusNote(e) case final n?) ...[const SizedBox(height: 14), Text(n, style: Txt.bodyMuted)],
                  const SizedBox(height: 12),
                  ActionRow(
                    Icons.chat_bubble_outline_rounded,
                    tr('Chat with {0}', [name]),
                    busy: _busy == 'chat',
                    onTap: () async {
                      if (_busy != null) return;
                      setState(() => _busy = 'chat');
                      await openEnquiryChat(context, e.id);
                      if (mounted) setState(() => _busy = null);
                    },
                  ),
                  const SizedBox(height: 18),
                  Text(tr('Stage'), style: Txt.h3),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final s in CrmStatus.values)
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(s.label),
                        selected: e.crmStatus == s,
                        onSelected: _busy != null || e.crmStatus == s ? null : (_) => _run('crm', () => state.setCrmStatus(e, s)),
                      ),
                  ]),
                  if (e.quotation != null) ...[
                    const SizedBox(height: 20),
                    Text(tr('Quotation'), style: Txt.h3),
                    const SizedBox(height: 8),
                    _QuoteTile(e.quotation!, onTap: () => open(QuotationScreen(quotationId: e.quotation!.id))),
                    for (final q in older)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _QuoteTile(q, onTap: () => open(QuotationScreen(quotationId: q.id))),
                      ),
                  ],
                  if (e.status == EnquiryStatus.booked && e.bookingId != null) ...[
                    const SizedBox(height: 8),
                    ActionRow(Icons.event_available_rounded, tr('View booking'), onTap: () => open(BookingDetailScreen(bookingId: e.bookingId!))),
                  ],
                  const SizedBox(height: 20),
                  KvSection(title: tr('The request'), rows: enquiryRequestRows(e)),
                  if (e.details.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card2(child: Text(e.details, style: Txt.body.copyWith(height: 1.5))),
                  ],
                  if (e.referenceImages.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    PhotoStrip(e.referenceImages),
                  ],
                  const SizedBox(height: 22),
                  Row(children: [
                    Expanded(child: Text(tr('Follow-ups'), style: Txt.h3)),
                    TextButton.icon(
                      onPressed: _busy != null ? null : () => _addFollowup(e),
                      icon: Icon(Icons.alarm_add_rounded, size: 18, color: AppColors.text),
                      label: Text(tr('Remind me'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                  if (e.followups.isEmpty)
                    Text(tr('Set a reminder to call or check in. You\'ll get a push at that time.'), style: Txt.small)
                  else
                    for (final f in [...e.openFollowups, ...e.followups.where((f) => f.done)])
                      _FollowupTile(f, onDone: f.done || _busy != null ? null : () => _run('done', () => state.completeFollowup(e, f))),
                  const SizedBox(height: 22),
                  Text(tr('Private notes'), style: Txt.h3),
                  const SizedBox(height: 4),
                  Text(tr('Only you see these.'), style: Txt.small),
                  const SizedBox(height: 10),
                  for (final n in e.notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card2(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(n.note, style: Txt.body),
                          if (n.createdAt != null) ...[const SizedBox(height: 4), Text(timeAgo(n.createdAt!), style: Txt.small.copyWith(fontSize: 11))],
                        ]),
                      ),
                    ),
                  TextField(
                    controller: _note,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1000,
                    style: Txt.body,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: tr('Add a note, e.g. Bring 2nd shooter'),
                      suffixIcon: IconButton(
                        icon: Icon(Icons.send_rounded, color: _note.text.trim().isEmpty ? AppColors.muted : AppColors.text),
                        onPressed: _note.text.trim().isEmpty ? null : () => _addNote(e),
                      ),
                    ),
                  ),
                  if (e.status.isActive) ...[
                    const SizedBox(height: 14),
                    ActionRow(Icons.block_rounded, tr('Decline enquiry'), color: AppColors.danger, busy: _busy == 'decline', onTap: () => _decline(e)),
                  ],
                ],
              ),
            ),
          ),
          if (canQuote)
            BottomBar(children: [
              GradientButton(label: tr('Send quotation'), icon: Icons.request_quote_rounded, onTap: () => _quote(e)),
            ])
          else if (canRevise)
            BottomBar(children: [
              GradientButton(
                label: e.quotation!.status == QuotationStatus.expired ? tr('Renew quotation') : tr('Revise quotation'),
                icon: Icons.edit_rounded,
                loading: _busy == 'revise',
                onTap: () => _revise(e),
              ),
            ]),
        ]),
      ),
    );
  }

  String? _statusNote(Enquiry e) {
    final name = e.client?.name ?? tr('The client');
    return switch (e.status) {
      EnquiryStatus.open => e.quotation?.status == QuotationStatus.rejected
          ? tr('{0} declined your quotation. Open it to read why, then send a better one.', [name])
          : tr('Reply with a quotation. {0} may have asked other partners too.', [name]),
      EnquiryStatus.quoted => e.quotation?.status == QuotationStatus.expired
          ? tr('Your quotation expired. Renew it so {0} can still book.', [name])
          : tr('Quotation sent. {0} can accept and pay the advance.', [name]),
      EnquiryStatus.booked => tr('Booked and paid. It\'s on your calendar; payout follows the shoot.'),
      EnquiryStatus.declined => e.declineReason == null ? tr('You declined this enquiry.') : tr('You declined: {0}', [e.declineReason]),
      EnquiryStatus.cancelled => tr('{0} cancelled this request.', [name]),
      EnquiryStatus.closed => tr('{0} booked another partner.', [name]),
      EnquiryStatus.expired => tr('The first date passed without a booking.'),
    };
  }
}

class _QuoteTile extends StatelessWidget {
  final QuotationSummary q;
  final VoidCallback onTap;
  const _QuoteTile(this.q, {required this.onTap});

  @override
  Widget build(BuildContext context) => Card2(
        onTap: onTap,
        child: Row(children: [
          Icon(Icons.request_quote_outlined, color: AppColors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text([if (q.code.isNotEmpty) q.code else tr('Quotation'), if (q.revision > 1) 'v${q.revision}'].join(' · '), style: Txt.h3),
              Text(
                [
                  tr('{0} advance', [money(q.advance)]),
                  if (q.validUntil != null) tr('valid till {0}', [dateLabel(q.validUntil!)]),
                ].join(' · '),
                style: Txt.small,
              ),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(money(q.total), style: Txt.h3),
            const SizedBox(height: 4),
            QuoteStatusPill(q.status),
          ]),
        ]),
      );
}

class _FollowupTile extends StatelessWidget {
  final FollowUp f;
  final VoidCallback? onDone;
  const _FollowupTile(this.f, {this.onDone});

  @override
  Widget build(BuildContext context) {
    final overdue = !f.done && f.dueAt.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card2(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(children: [
          Icon(f.done ? Icons.check_circle_rounded : Icons.alarm_rounded, size: 20, color: f.done ? AppColors.success : (overdue ? AppColors.danger : AppColors.accent)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '${relativeDay(f.dueAt)}, ${timeLabel(f.dueAt)}',
                style: Txt.body.copyWith(
                  fontWeight: FontWeight.w600,
                  decoration: f.done ? TextDecoration.lineThrough : null,
                  color: f.done ? AppColors.muted : null,
                ),
              ),
              if (f.note.isNotEmpty) Text(f.note, style: Txt.small),
            ]),
          ),
          if (!f.done) TextButton(onPressed: onDone, child: Text(tr('Done'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w700))),
        ]),
      ),
    );
  }
}

/// When to remind, plus an optional note. Returns (dueAt, note).
class _FollowupSheet extends StatefulWidget {
  const _FollowupSheet();

  @override
  State<_FollowupSheet> createState() => _FollowupSheetState();
}

class _FollowupSheetState extends State<_FollowupSheet> {
  final _note = TextEditingController();
  late DateTime _day = dayOnly(DateTime.now().add(const Duration(days: 1)));
  TimeOfDay _time = const TimeOfDay(hour: 10, minute: 0);

  DateTime get _due => DateTime(_day.year, _day.month, _day.day, _time.hour, _time.minute);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _quick(Duration d) {
    final t = DateTime.now().add(d);
    setState(() {
      _day = dayOnly(t);
      _time = TimeOfDay(hour: t.hour, minute: t.minute);
    });
  }

  @override
  Widget build(BuildContext context) {
    final future = _due.isAfter(DateTime.now());
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Remind me'), style: Txt.h1),
          const SizedBox(height: 4),
          Text(tr('You\'ll get a push at this time, once.'), style: Txt.bodyMuted),
          const SizedBox(height: 14),
          Wrap(spacing: 8, children: [
            ActionChip(label: Text(tr('In 1 hour')), onPressed: () => _quick(const Duration(hours: 1))),
            ActionChip(label: Text(tr('Tomorrow 10 AM')), onPressed: () => setState(() {
                  _day = dayOnly(DateTime.now().add(const Duration(days: 1)));
                  _time = const TimeOfDay(hour: 10, minute: 0);
                })),
            ActionChip(label: Text(tr('In 3 days')), onPressed: () => setState(() {
                  _day = dayOnly(DateTime.now().add(const Duration(days: 3)));
                  _time = const TimeOfDay(hour: 10, minute: 0);
                })),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlineBtn(
                label: dateLabel(_day),
                icon: Icons.event_rounded,
                onTap: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(context: context, firstDate: dayOnly(now), lastDate: now.add(const Duration(days: 365)), initialDate: _day);
                  if (d != null) setState(() => _day = dayOnly(d));
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlineBtn(
                label: _time.format(context),
                icon: Icons.schedule_rounded,
                onTap: () async {
                  final t = await showTimePicker(context: context, initialTime: _time);
                  if (t != null) setState(() => _time = t);
                },
              ),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLength: 300,
            style: Txt.body,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(counterText: '', hintText: tr('Note (optional), e.g. Call about album')),
          ),
          if (!future) ...[
            const SizedBox(height: 8),
            Text(tr('Pick a time in the future.'), style: Txt.small.copyWith(color: AppColors.danger)),
          ],
          const SizedBox(height: 14),
          GradientButton(label: tr('Set reminder'), onTap: future ? () => Navigator.pop(context, (_due, _note.text.trim())) : null),
        ]),
      ),
    );
  }
}

// ───────────────────────── Customers ─────────────────────────

/// Partner: everyone who enquired or booked (GET /partners/me/customers).
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _items = <PartnerCustomer>[];
  int _page = 0;
  int _pages = 1;
  bool _loading = false;
  String? _error;
  String _q = '';
  Timer? _debounce;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading && more) return;
    final gen = ++_gen;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _items.clear();
        _page = 0;
      }
    });
    try {
      final p = await context.read<AppState>().customers(q: _q.isEmpty ? null : _q, page: _page + 1);
      if (!mounted || gen != _gen) return;
      setState(() {
        _items.addAll(p.items);
        _page = p.page;
        _pages = p.totalPages;
      });
    } on ApiException catch (e) {
      if (mounted && gen == _gen) setState(() => _error = e.userMessage);
    } finally {
      if (mounted && gen == _gen) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 300 && !_loading && _page < _pages && _error == null) _load(more: true);
            return false;
          },
          child: RefreshIndicator(
            color: AppColors.text,
            onRefresh: () => _load(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                const SizedBox(height: 12),
                Text(tr('Customers'), style: Txt.display),
                const SizedBox(height: 6),
                Text(tr('Everyone who asked you for a quote or booked you.'), style: Txt.bodyMuted),
                const SizedBox(height: 14),
                TextField(
                  style: Txt.body,
                  onChanged: (v) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 350), () {
                      _q = v.trim();
                      _load();
                    });
                  },
                  decoration: InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: tr('Search by name')),
                ),
                const SizedBox(height: 14),
                if (_items.isEmpty && _error != null)
                  ErrorRetry(message: _error!, onRetry: _load)
                else if (_items.isEmpty && _loading)
                  for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 66, radius: 14))
                else if (_items.isEmpty)
                  EmptyState(
                    icon: Icons.people_outline_rounded,
                    title: _q.isEmpty ? tr('No customers yet') : tr('No matches'),
                    subtitle: _q.isEmpty ? tr('Clients appear here after their first enquiry or booking.') : tr('Try another name.'),
                  )
                else ...[
                  for (final c in _items) Padding(padding: const EdgeInsets.only(bottom: 10), child: _CustomerTile(c)),
                  if (_loading) Center(child: Padding(padding: const EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  final PartnerCustomer c;
  const _CustomerTile(this.c);

  @override
  Widget build(BuildContext context) {
    return Card2(
      child: Row(children: [
        Avatar(url: c.avatar, name: c.name, size: 42),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(c.name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (c.repeatCustomer) ...[const SizedBox(width: 8), Pill(tr('Repeat'), AppColors.success)],
            ]),
            const SizedBox(height: 2),
            Text(
              [countLabel(c.enquiries, 'enquiry', 'enquiries'), countLabel(c.bookings, 'booking'), if (c.completed > 0) tr('{0} done', [c.completed])].join(' · '),
              style: Txt.small,
            ),
            if (c.phone != null)
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: c.phone!));
                  showToast(context, tr('Number copied'));
                },
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(c.phone!, style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                ),
              ),
          ]),
        ),
        if (c.lastActivityAt != null) Text(timeAgo(c.lastActivityAt!), style: Txt.small.copyWith(fontSize: 11)),
      ]),
    );
  }
}
