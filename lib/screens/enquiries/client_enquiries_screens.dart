import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/enquiries.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../shared/booking_detail_screen.dart';
import '../shared/booking_sheets.dart';
import '../shared/chat_screen.dart';
import 'enquiry_widgets.dart';
import 'quotation_screen.dart';

// ───────────────────────── My enquiries ─────────────────────────

/// Every quote request, one card per request with each partner's answer.
class MyEnquiriesScreen extends StatefulWidget {
  const MyEnquiriesScreen({super.key});

  @override
  State<MyEnquiriesScreen> createState() => _MyEnquiriesScreenState();
}

class _MyEnquiriesScreenState extends State<MyEnquiriesScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadEnquiries();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final groups = state.enquiryGroups;
    final active = groups.where((g) => g.any((e) => e.status.isActive)).toList();
    final past = groups.where((g) => !g.any((e) => e.status.isActive)).toList();
    final list = _tab == 0 ? active : past;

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
              const Align(alignment: Alignment.centerLeft, child: BackBtn()),
              const SizedBox(height: 12),
              Text(tr('Quote requests'), style: Txt.display),
              const SizedBox(height: 6),
              Text(tr('Weddings, events and custom shoots, priced by each partner for you.'), style: Txt.bodyMuted),
              const SizedBox(height: 16),
              SegmentedToggle(
                options: [tr('Active{0}', [active.isEmpty ? '' : ' (${active.length})']), tr('Past')],
                index: _tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 16),
              if (!state.enquiriesLoaded && state.enquiriesError != null)
                ErrorRetry(message: state.enquiriesError!, onRetry: state.loadEnquiries)
              else if (!state.enquiriesLoaded)
                for (var i = 0; i < 2; i++) const Padding(padding: EdgeInsets.only(bottom: 12), child: ShimmerBox(height: 150, radius: 16))
              else if (list.isEmpty)
                EmptyState(
                  icon: Icons.request_quote_outlined,
                  title: _tab == 0 ? tr('No open requests') : tr('Nothing here yet'),
                  subtitle: _tab == 0
                      ? tr('Open a partner\'s profile and tap "Get quotes" to ask for a price made for your shoot.')
                      : tr('Booked, cancelled and expired requests move here.'),
                )
              else
                for (final (i, g) in list.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _GroupCard(g).animate().fadeIn(delay: (40 * i).ms, duration: 250.ms),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  final List<Enquiry> group;
  const _GroupCard(this.group);

  @override
  Widget build(BuildContext context) {
    final first = group.first;
    final live = group.where((e) => e.hasLiveQuote).toList();
    void open(Widget w) => Navigator.of(context).push(fadeRoute(w));

    return Card2(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(first.shootType.isEmpty ? tr('Your request') : tr('Your {0} request', [L10n.hindi ? tr(first.shootType) : first.shootType.toLowerCase()]), style: Txt.h3),
              const SizedBox(height: 2),
              Text(
                [datesLabel(first.dates, show: 2), if (group.length > 1) tr('{0} partners', [group.length])].join(' · '),
                style: Txt.small,
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        for (final e in group)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => open(EnquiryDetailScreen(enquiryId: e.id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Avatar(url: e.partner?.avatar, name: e.partner?.name ?? tr('Partner'), size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.partner?.name ?? tr('Partner'), style: Txt.body.copyWith(fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (e.partner != null && e.partner!.reviewCount > 0)
                      Text(tr('★ {0} · {1} reviews', [e.partner!.rating.toStringAsFixed(1), e.partner!.reviewCount]), style: Txt.small.copyWith(fontSize: 11.5)),
                  ]),
                ),
                if (e.hasLiveQuote)
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(money(e.quotation!.total), style: Txt.h3),
                    Text(tr('View quote'), style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                  ])
                else
                  EnquiryStatusPill(e.status),
              ]),
            ),
          ),
        if (live.length >= 2) ...[
          const SizedBox(height: 6),
          OutlineBtn(
            label: tr('Compare {0} quotes', [live.length]),
            icon: Icons.compare_arrows_rounded,
            height: 42,
            onTap: () => open(CompareQuotesScreen(quotationIds: [for (final e in live.take(4)) e.quotation!.id])),
          ),
          const SizedBox(height: 6),
        ],
      ]),
    );
  }
}

// ───────────────────────── One enquiry (client) ─────────────────────────

class EnquiryDetailScreen extends StatefulWidget {
  final String enquiryId;
  const EnquiryDetailScreen({super.key, required this.enquiryId});

  @override
  State<EnquiryDetailScreen> createState() => _EnquiryDetailScreenState();
}

class _EnquiryDetailScreenState extends State<EnquiryDetailScreen> {
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await context.read<AppState>().refreshEnquiry(widget.enquiryId);
      if (mounted) setState(() => _error = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _cancel(Enquiry e) async {
    final state = context.read<AppState>();
    final reason = await askReason(
      context,
      title: tr('Cancel this request?'),
      body: tr('{0} will be told, and any quotation they sent closes.', [e.partner?.name ?? tr('The partner')]),
      confirm: tr('Cancel request'),
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    await runAction(context, () => state.cancelEnquiry(e, reason: reason.isEmpty ? null : reason), done: tr('Request cancelled'));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final e = state.enquiryById(widget.enquiryId);
    if (e == null) return LoadingScaffold(title: tr('Request'), error: _error, onRetry: _load);
    final p = e.partner;
    final siblings = state.enquiries.where((x) => x.groupId == e.groupId && x.id != e.id).toList();
    final note = _note(e);
    final older = e.quotations.where((q) => q.id != e.quotation?.id).toList();
    void open(Widget w) => Navigator.of(context).push(fadeRoute(w));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          ScreenHeader(e.code.isEmpty ? tr('Request') : tr('Request {0}', [e.code]), trailing: EnquiryStatusPill(e.status)),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.text,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                children: [
                  Row(children: [
                    Avatar(url: p?.avatar, name: p?.name ?? tr('Partner'), size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(child: Text(p?.name ?? tr('Partner'), style: Txt.h2, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          if (p?.verified ?? false) ...[const SizedBox(width: 4), Icon(Icons.verified_rounded, size: 16, color: AppColors.info)],
                        ]),
                        Text(
                          [
                            if (p != null) p.type.label,
                            if (p != null && p.area.isNotEmpty) p.area,
                            if (p != null && p.reviewCount > 0) '★ ${p.rating.toStringAsFixed(1)} (${p.reviewCount})',
                          ].join(' · '),
                          style: Txt.small,
                        ),
                      ]),
                    ),
                  ]),
                  if (note != null) ...[const SizedBox(height: 14), Text(note, style: Txt.bodyMuted)],
                  if (e.quotation != null) ...[
                    const SizedBox(height: 18),
                    _QuoteCard(e.quotation!, onTap: () => open(QuotationScreen(quotationId: e.quotation!.id))),
                  ],
                  if (e.status == EnquiryStatus.booked && e.bookingId != null) ...[
                    const SizedBox(height: 10),
                    ActionRow(Icons.event_available_rounded, tr('View booking'), onTap: () => open(BookingDetailScreen(bookingId: e.bookingId!))),
                  ],
                  const SizedBox(height: 10),
                  ActionRow(
                    Icons.chat_bubble_outline_rounded,
                    tr('Chat with {0}', [p?.name ?? tr('partner')]),
                    busy: _busy,
                    onTap: () async {
                      setState(() => _busy = true);
                      await openEnquiryChat(context, e.id);
                      if (mounted) setState(() => _busy = false);
                    },
                  ),
                  const SizedBox(height: 18),
                  KvSection(title: tr('Your request'), rows: _requestRows(e)),
                  if (e.details.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card2(child: Text(e.details, style: Txt.body.copyWith(height: 1.5))),
                  ],
                  if (e.referenceImages.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    PhotoStrip(e.referenceImages),
                  ],
                  if (older.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(tr('Earlier quotations'), style: Txt.h3),
                    const SizedBox(height: 8),
                    for (final q in older)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _QuoteCard(q, compact: true, onTap: () => open(QuotationScreen(quotationId: q.id))),
                      ),
                  ],
                  if (siblings.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(tr('Also asked'), style: Txt.h3),
                    const SizedBox(height: 4),
                    for (final s in siblings)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => Navigator.of(context).pushReplacement(fadeRoute(EnquiryDetailScreen(enquiryId: s.id))),
                        leading: Avatar(url: s.partner?.avatar, name: s.partner?.name ?? tr('Partner'), size: 36),
                        title: Text(s.partner?.name ?? tr('Partner'), style: Txt.body),
                        trailing: s.hasLiveQuote ? Text(money(s.quotation!.total), style: Txt.h3) : EnquiryStatusPill(s.status),
                      ),
                  ],
                  if (e.status.isActive) ...[
                    const SizedBox(height: 10),
                    ActionRow(Icons.close_rounded, tr('Cancel request'), color: AppColors.danger, busy: _busy, onTap: () => _cancel(e)),
                  ],
                ],
              ),
            ),
          ),
          if (e.hasLiveQuote)
            BottomBar(children: [
              GradientButton(
                label: tr('View quotation · {0}', [money(e.quotation!.total)]),
                onTap: () => open(QuotationScreen(quotationId: e.quotation!.id)),
              ),
            ]),
        ]),
      ),
    );
  }

  String? _note(Enquiry e) {
    final name = e.partner?.name ?? tr('The partner');
    return switch (e.status) {
      EnquiryStatus.open => e.quotation?.status == QuotationStatus.rejected
          ? tr('You asked {0} for changes. They can send a new quotation.', [name])
          : tr('Waiting for {0} to send a quotation. We\'ll let you know when it arrives.', [name]),
      EnquiryStatus.quoted => tr('{0} sent a quotation. Accept it to book, or ask for changes.', [name]),
      EnquiryStatus.booked => tr('Booked and paid. Your chat with {0} is open.', [name]),
      EnquiryStatus.declined => e.declineReason == null ? tr('{0} can\'t take this one.', [name]) : tr('{0} can\'t take this one: {1}', [name, e.declineReason]),
      EnquiryStatus.cancelled => tr('You cancelled this request.'),
      EnquiryStatus.closed => tr('You booked another partner for this shoot.'),
      EnquiryStatus.expired => tr('The first date passed without a booking.'),
    };
  }
}

List<(String, String)> _requestRows(Enquiry e) => [
      if (e.shootType.isNotEmpty) (tr('Shoot'), tr(e.shootType)),
      (e.dates.length > 1 ? tr('Dates') : tr('Date'), e.dates.map(dateLabel).join(', ')),
      if (hoursLabel(e.startHour, e.hours) case final h?) (tr('Time'), h),
      if (e.location.isNotEmpty) (tr('Location'), e.location),
      if (e.area.isNotEmpty) (tr('Area'), e.area),
      if (e.guests != null) (tr('Guests'), '${e.guests}'),
      if (budgetLabel(e.budgetMin, e.budgetMax) case final b?) (tr('Budget'), b),
    ];

/// Exposed for the partner screen, which shows the same request.
List<(String, String)> enquiryRequestRows(Enquiry e) => _requestRows(e);

class _QuoteCard extends StatelessWidget {
  final QuotationSummary q;
  final bool compact;
  final VoidCallback onTap;
  const _QuoteCard(this.q, {this.compact = false, required this.onTap});

  @override
  Widget build(BuildContext context) => Card2(
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.request_quote_rounded, size: 20, color: AppColors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                [if (q.code.isNotEmpty) tr('Quotation {0}', [q.code]) else tr('Quotation'), if (q.revision > 1) 'v${q.revision}'].join(' · '),
                style: Txt.h3,
              ),
              Text(
                [
                  if (q.advance > 0 && !compact) tr('{0} to book', [money(q.advance)]),
                  if (q.validUntil != null && q.status == QuotationStatus.sent) tr('valid till {0}', [dateLabel(q.validUntil!)]),
                ].join(' · ').ifEmpty(q.status.label),
                style: Txt.small,
              ),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(money(q.total), style: Txt.h2),
            if (q.status != QuotationStatus.sent || compact) ...[const SizedBox(height: 4), QuoteStatusPill(q.status)],
          ]),
        ]),
      );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

// ───────────────────────── Compare ─────────────────────────

/// 2–4 quotations side by side (GET /me/quotations/compare).
class CompareQuotesScreen extends StatefulWidget {
  final List<String> quotationIds;
  const CompareQuotesScreen({super.key, required this.quotationIds});

  @override
  State<CompareQuotesScreen> createState() => _CompareQuotesScreenState();
}

class _CompareQuotesScreenState extends State<CompareQuotesScreen> {
  List<Quotation>? _quotes;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final q = await context.read<AppState>().compareQuotations(widget.quotationIds);
      if (mounted) setState(() => _quotes = q);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quotes = _quotes;
    if (quotes == null) return LoadingScaffold(title: tr('Compare quotes'), error: _error, onRetry: _load);
    final lowest = quotes.isEmpty ? 0 : quotes.map((q) => q.total).reduce((a, b) => a < b ? a : b);
    final best = quotes.where((q) => q.partner != null).fold<Quotation?>(null, (a, q) => a == null || q.partner!.rating > a.partner!.rating ? q : a);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ScreenHeader(tr('Compare quotes')),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.text,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.fromLTRB(0, 12, 0, 24),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final (i, q) in quotes.indexed) ...[
                          if (i > 0) const SizedBox(width: 10),
                          SizedBox(
                            width: 230,
                            child: _CompareColumn(
                              q,
                              cheapest: quotes.length > 1 && q.total == lowest,
                              topRated: quotes.length > 1 && best?.id == q.id && (q.partner?.reviewCount ?? 0) > 0,
                            ),
                          ),
                        ],
                      ]),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(tr('The advance is paid on Art Crew to confirm the booking. The balance goes to the partner directly.'), style: Txt.small),
                  ),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _CompareColumn extends StatelessWidget {
  final Quotation q;
  final bool cheapest;
  final bool topRated;
  const _CompareColumn(this.q, {required this.cheapest, required this.topRated});

  @override
  Widget build(BuildContext context) {
    final p = q.partner;
    Widget row(String k, String v, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k.toUpperCase(), style: Txt.tiny.copyWith(fontSize: 9.5)),
            const SizedBox(height: 2),
            Text(v, style: strong ? Txt.h2 : Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w500)),
          ]),
        );

    return Card2(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(url: p?.avatar, name: p?.name ?? tr('Partner'), size: 36),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(p?.name ?? tr('Partner'), style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (p?.verified ?? false) ...[const SizedBox(width: 3), Icon(Icons.verified_rounded, size: 14, color: AppColors.info)],
              ]),
              Text(p == null || p.reviewCount == 0 ? tr('New') : '★ ${p.rating.toStringAsFixed(1)} (${p.reviewCount})', style: Txt.small),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (cheapest) Pill(tr('Lowest price'), AppColors.success),
          if (topRated) Pill(tr('Top rated'), AppColors.secondary),
        ]),
        if (q.title.isNotEmpty) ...[const SizedBox(height: 8), Text(q.title, style: Txt.small.copyWith(color: AppColors.text), maxLines: 2)],
        Divider(height: 20, color: AppColors.border),
        row(tr('Total'), money(q.total), strong: true),
        if (q.discount > 0) row(tr('Discount'), '− ${money(q.discount)}'),
        row(tr('Advance now'), money(q.advance)),
        row(tr('Balance later'), money(q.balance)),
        row(q.dates.length > 1 ? tr('Dates') : tr('Date'), q.dates.isEmpty ? '—' : q.dates.map(dateLabel).join('\n')),
        if (q.isHourly)
          if (hoursLabel(q.startHour, q.hours) case final h?) row(tr('Time'), h),
        if (q.validUntil != null) row(tr('Valid till'), dateLabel(q.validUntil!)),
        Divider(height: 20, color: AppColors.border),
        Text(tr('INCLUDED'), style: Txt.tiny.copyWith(fontSize: 9.5)),
        const SizedBox(height: 6),
        for (final i in q.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.check_rounded, size: 14, color: AppColors.success)),
              const SizedBox(width: 6),
              Expanded(child: Text(i.quantity > 1 ? '${i.name} × ${i.quantity}' : i.name, style: Txt.small.copyWith(color: AppColors.text))),
            ]),
          ),
        const Spacer(),
        const SizedBox(height: 10),
        q.canAccept
            ? GradientButton(
                label: tr('View & book'),
                height: 42,
                onTap: () => Navigator.of(context).push(fadeRoute(QuotationScreen(quotationId: q.id))),
              )
            : OutlineBtn(
                label: tr('View'),
                height: 42,
                onTap: () => Navigator.of(context).push(fadeRoute(QuotationScreen(quotationId: q.id))),
              ),
      ]),
    );
  }
}
