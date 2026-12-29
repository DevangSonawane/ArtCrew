// Enquiries & quotations (ENQUIRIES_APP_API.md): the second way to book.
// The client asks 1–5 partners for a quote; a partner answers with a
// quotation; the client accepts and pays the advance, and the booking is
// confirmed at once. Models and their JSON readers live together, like kyc.dart.

import '../core/l10n.dart';
import 'api/mappers.dart' show apiDate, bookingFromJson, partnerTypeFromApi;
import 'models.dart';

// ───────────────────────── small readers ─────────────────────────

String _s(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';
String? _sn(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

int _i(dynamic v, [int fallback = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;
int? _in(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
Map<String, dynamic> _map(dynamic v) => v is Map ? v.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};
List<Map<String, dynamic>> _maps(dynamic v) => [for (final e in (v is List ? v : const [])) if (e is Map) _map(e)];

/// `YYYY-MM-DD` (IST) → a local calendar day. Never shifted by time zones.
DateTime? _day(dynamic v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${v ?? ''}');
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

List<DateTime> _days(dynamic v) => [for (final d in (v is List ? v : const [])) ?_day(d)]..sort();

/// The instant as IST wall time with its offset: `2026-12-20T10:00:00+05:30`.
String istIso(DateTime t) {
  final ist = t.toUtc().add(const Duration(hours: 5, minutes: 30));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${ist.year.toString().padLeft(4, '0')}-${two(ist.month)}-${two(ist.day)}T${two(ist.hour)}:${two(ist.minute)}:${two(ist.second)}+05:30';
}

// ───────────────────────── statuses ─────────────────────────

enum EnquiryStatus { open, quoted, booked, declined, cancelled, closed, expired }

extension EnquiryStatusX on EnquiryStatus {
  static EnquiryStatus parse(String? s) =>
      EnquiryStatus.values.firstWhere((e) => e.name == s, orElse: () => EnquiryStatus.open);

  /// Still waiting on someone: the partner (open) or the client (quoted).
  bool get isActive => this == EnquiryStatus.open || this == EnquiryStatus.quoted;

  /// What the client sees (§1 of the spec).
  String get clientLabel => switch (this) {
        EnquiryStatus.open => tr('Waiting for quote'),
        EnquiryStatus.quoted => tr('Quote received'),
        EnquiryStatus.booked => tr('Booked'),
        EnquiryStatus.declined => tr('Declined'),
        EnquiryStatus.cancelled => tr('Cancelled'),
        EnquiryStatus.closed => tr('Booked elsewhere'),
        EnquiryStatus.expired => tr('Expired'),
      };

  /// What the partner sees.
  String get partnerLabel => switch (this) {
        EnquiryStatus.open => tr('New · reply'),
        EnquiryStatus.quoted => tr('Quote sent'),
        EnquiryStatus.booked => tr('Booked'),
        EnquiryStatus.declined => tr('Declined'),
        EnquiryStatus.cancelled => tr('Cancelled by client'),
        EnquiryStatus.closed => tr('Client went elsewhere'),
        EnquiryStatus.expired => tr('Expired'),
      };
}

enum QuotationStatus { sent, accepted, rejected, withdrawn, expired }

extension QuotationStatusX on QuotationStatus {
  static QuotationStatus parse(String? s) =>
      QuotationStatus.values.firstWhere((e) => e.name == s, orElse: () => QuotationStatus.sent);

  String get label => switch (this) {
        QuotationStatus.sent => tr('Awaiting reply'),
        QuotationStatus.accepted => tr('Accepted'),
        QuotationStatus.rejected => tr('Declined'),
        QuotationStatus.withdrawn => tr('Withdrawn'),
        QuotationStatus.expired => tr('Expired'),
      };
}

/// The partner's private pipeline stage for an enquiry.
enum CrmStatus { fresh, contacted, followUp, converted, lost }

extension CrmStatusX on CrmStatus {
  String get api => switch (this) {
        CrmStatus.fresh => 'new',
        CrmStatus.contacted => 'contacted',
        CrmStatus.followUp => 'follow_up',
        CrmStatus.converted => 'converted',
        CrmStatus.lost => 'lost',
      };

  String get label => switch (this) {
        CrmStatus.fresh => tr('New'),
        CrmStatus.contacted => tr('Contacted'),
        CrmStatus.followUp => tr('Follow-up'),
        CrmStatus.converted => tr('Converted'),
        CrmStatus.lost => tr('Lost'),
      };

  static CrmStatus parse(String? s) => CrmStatus.values.firstWhere((c) => c.api == s, orElse: () => CrmStatus.fresh);
}

// ───────────────────────── people ─────────────────────────

/// The partner block on an enquiry or quotation (client side).
class QuotePartner {
  final String id;
  final String name;
  final VendorType type;
  final String area;
  final String? avatar;
  final double rating;
  final int reviewCount;
  final bool verified;
  const QuotePartner({
    required this.id,
    required this.name,
    this.type = VendorType.photographer,
    this.area = '',
    this.avatar,
    this.rating = 0,
    this.reviewCount = 0,
    this.verified = false,
  });
}

QuotePartner quotePartnerFromJson(Map<String, dynamic> j) => QuotePartner(
      id: _s(j['id']),
      name: _s(j['name'] ?? j['display_name'], 'Partner'),
      type: partnerTypeFromApi(_sn(j['type'])),
      area: _s(j['area']),
      avatar: _sn(j['avatar']) ?? _sn(j['cover']),
      rating: _d(j['rating']),
      reviewCount: _i(j['review_count']),
      verified: j['verified'] == true,
    );

/// The client block (partner side). [phone] is null until they book you.
class QuoteClient {
  final String id;
  final String name;
  final String? avatar;
  final String? phone;
  const QuoteClient({required this.id, required this.name, this.avatar, this.phone});
}

QuoteClient quoteClientFromJson(Map<String, dynamic> j) => QuoteClient(
      id: _s(j['id']),
      name: _s(j['name'], 'Client'),
      avatar: _sn(j['avatar']),
      phone: _sn(j['phone']),
    );

// ───────────────────────── enquiry ─────────────────────────

/// The latest quotation on an enquiry, in brief.
class QuotationSummary {
  final String id;
  final String code;
  final QuotationStatus status;
  final int total;
  final int advance;
  final DateTime? validUntil;
  final int revision;
  final DateTime? updatedAt;
  const QuotationSummary({
    required this.id,
    this.code = '',
    required this.status,
    required this.total,
    this.advance = 0,
    this.validUntil,
    this.revision = 1,
    this.updatedAt,
  });
}

QuotationSummary quotationSummaryFromJson(Map<String, dynamic> j) => QuotationSummary(
      id: _s(j['id']),
      code: _s(j['code']),
      status: QuotationStatusX.parse(_sn(j['status'])),
      total: _i(j['total']),
      advance: _i(j['advance']),
      validUntil: _day(j['valid_until']),
      revision: _i(j['revision'], 1),
      updatedAt: _dt(j['updated_at']),
    );

class EnquiryNote {
  final String id;
  final String note;
  final DateTime? createdAt;
  const EnquiryNote(this.id, this.note, this.createdAt);
}

class FollowUp {
  final String id;
  final DateTime dueAt;
  final String note;
  final DateTime? doneAt;
  final DateTime? createdAt;
  const FollowUp({required this.id, required this.dueAt, this.note = '', this.doneAt, this.createdAt});
  bool get done => doneAt != null;
}

/// One client's request to one partner. A request to three partners is three
/// enquiries sharing a [groupId].
class Enquiry {
  final String id;
  final String code;
  final String groupId;
  final EnquiryStatus status;
  final String shootType;
  final List<DateTime> dates;
  final int? startHour;
  final int? hours;
  final String location;
  final String area;
  final int? guests;
  final int? budgetMin;
  final int? budgetMax;
  final String details;
  final List<String> referenceImages;
  final String? declineReason;
  final String? closedReason;
  final String? bookingId;

  /// The latest quotation, or null before the partner replies.
  final QuotationSummary? quotation;

  /// Detail endpoints only: every quotation, newest first.
  final List<QuotationSummary> quotations;

  /// Client side.
  final QuotePartner? partner;

  /// Partner side.
  final QuoteClient? client;
  final CrmStatus? crmStatus;
  final List<EnquiryNote> notes;
  final List<FollowUp> followups;

  final DateTime? lastActivityAt;
  final DateTime createdAt;

  Enquiry({
    required this.id,
    this.code = '',
    String? groupId,
    required this.status,
    this.shootType = '',
    this.dates = const [],
    this.startHour,
    this.hours,
    this.location = '',
    this.area = '',
    this.guests,
    this.budgetMin,
    this.budgetMax,
    this.details = '',
    this.referenceImages = const [],
    this.declineReason,
    this.closedReason,
    this.bookingId,
    this.quotation,
    this.quotations = const [],
    this.partner,
    this.client,
    this.crmStatus,
    this.notes = const [],
    this.followups = const [],
    this.lastActivityAt,
    DateTime? createdAt,
  })  : groupId = groupId ?? id,
        createdAt = createdAt ?? DateTime.now();

  DateTime get activity => lastActivityAt ?? createdAt;

  /// A quotation is waiting for the client and can still be accepted.
  bool get hasLiveQuote => status == EnquiryStatus.quoted && quotation?.status == QuotationStatus.sent;

  /// The quotation still in play for the partner (sent or expired → revise).
  bool get hasActiveQuote =>
      quotation != null && (quotation!.status == QuotationStatus.sent || quotation!.status == QuotationStatus.expired);

  /// ₹80,000 – ₹1,50,000, "Up to ₹1,50,000", or null.
  ({int? min, int? max})? get budget => budgetMin == null && budgetMax == null ? null : (min: budgetMin, max: budgetMax);

  List<FollowUp> get openFollowups => followups.where((f) => !f.done).toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
}

Enquiry enquiryFromJson(Map<String, dynamic> j) {
  final q = j['quotation'];
  final quotes = _maps(j['quotations']).map(quotationSummaryFromJson).toList();
  final partner = _map(j['partner']);
  final client = _map(j['client']);
  return Enquiry(
    id: _s(j['id']),
    code: _s(j['code']),
    groupId: _sn(j['group_id']),
    status: EnquiryStatusX.parse(_sn(j['status'])),
    shootType: _s(j['shoot_type']),
    dates: _days(j['dates']),
    startHour: _in(j['start_hour']),
    hours: _in(j['hours']),
    location: _s(j['location']),
    area: _s(j['area']),
    guests: _in(j['guests']),
    budgetMin: _in(j['budget_min']),
    budgetMax: _in(j['budget_max']),
    details: _s(j['details']),
    referenceImages: [for (final u in (j['reference_images'] as List? ?? const [])) ?_sn(u)],
    declineReason: _sn(j['decline_reason']),
    closedReason: _sn(j['closed_reason']),
    bookingId: _sn(j['booking_id']),
    quotation: q is Map ? quotationSummaryFromJson(_map(q)) : (quotes.isEmpty ? null : quotes.first),
    quotations: quotes,
    partner: partner.isEmpty ? null : quotePartnerFromJson(partner),
    client: client.isEmpty ? null : quoteClientFromJson(client),
    crmStatus: j.containsKey('crm_status') ? CrmStatusX.parse(_sn(j['crm_status'])) : null,
    notes: [for (final n in _maps(j['notes'])) EnquiryNote(_s(n['id']), _s(n['note']), _dt(n['created_at']))],
    followups: [
      for (final f in _maps(j['followups']))
        if (_dt(f['due_at']) != null)
          FollowUp(id: _s(f['id']), dueAt: _dt(f['due_at'])!, note: _s(f['note']), doneAt: _dt(f['done_at']), createdAt: _dt(f['created_at'])),
    ],
    lastActivityAt: _dt(j['last_activity_at']),
    createdAt: _dt(j['created_at']),
  );
}

/// What the client sends to `POST /enquiries`.
class EnquiryRequest {
  final List<String> partnerIds;
  final String shootType;
  final List<DateTime> dates;
  final int? startHour;
  final int? hours;
  final String location;
  final String area;
  final int? guests;
  final int? budgetMin;
  final int? budgetMax;
  final String details;
  final List<String> referenceImages;
  const EnquiryRequest({
    required this.partnerIds,
    required this.shootType,
    required this.dates,
    this.startHour,
    this.hours,
    this.location = '',
    this.area = '',
    this.guests,
    this.budgetMin,
    this.budgetMax,
    required this.details,
    this.referenceImages = const [],
  });

  Map<String, dynamic> toJson() => {
        'partner_ids': partnerIds,
        'shoot_type': shootType.trim(),
        'dates': [for (final d in (dates.toList()..sort())) apiDate(d)],
        'start_hour': ?startHour,
        'hours': ?hours,
        if (location.trim().isNotEmpty) 'location': location.trim(),
        if (area.trim().isNotEmpty) 'area': area.trim(),
        'guests': ?guests,
        'budget_min': ?budgetMin,
        'budget_max': ?budgetMax,
        'details': details.trim(),
        if (referenceImages.isNotEmpty) 'reference_images': referenceImages,
      };
}

// ───────────────────────── quotation ─────────────────────────

/// One priced line. The server computes [amount]; drafts leave it at 0.
class QuoteItem {
  final String name;
  final String? description;
  final int quantity;
  final int unitPrice;
  final int amount;
  const QuoteItem({required this.name, this.description, this.quantity = 1, required this.unitPrice, int? amount})
      : amount = amount ?? quantity * unitPrice;

  Map<String, dynamic> toJson() => {
        'name': name.trim(),
        if (description != null && description!.trim().isNotEmpty) 'description': description!.trim(),
        'quantity': quantity,
        'unit_price': unitPrice,
      };
}

QuoteItem quoteItemFromJson(Map<String, dynamic> j) => QuoteItem(
      name: _s(j['name']),
      description: _sn(j['description']),
      quantity: _i(j['quantity'], 1),
      unitPrice: _i(j['unit_price']),
      amount: _in(j['amount']),
    );

/// An earlier version of a quotation, kept when the partner revises it.
class QuoteRevision {
  final int revision;
  final int total;
  final int advance;
  final int discount;
  final List<QuoteItem> items;
  final List<DateTime> dates;
  final DateTime? validUntil;
  final DateTime? replacedAt;
  const QuoteRevision({
    required this.revision,
    required this.total,
    this.advance = 0,
    this.discount = 0,
    this.items = const [],
    this.dates = const [],
    this.validUntil,
    this.replacedAt,
  });
}

class Quotation {
  final String id;
  final String code;
  final QuotationStatus status;
  final int revision;
  final String title;

  final String enquiryId;
  final String enquiryCode;
  final String shootType;
  final String location;

  final QuotePartner? partner;
  final QuoteClient? client;

  final List<DateTime> dates;
  final int? startHour;
  final int? hours;
  final int? endHour;

  final List<QuoteItem> items;
  final int subtotal;
  final int discount;
  final int total;
  final int advancePercent;
  final int advance;
  final int balance;
  final DateTime? validUntil;
  final String terms;
  final String? rejectReason;

  /// Set once accepted; see its status (held until paid, then confirmed).
  final Booking? booking;

  /// Show Accept and Decline only when true.
  final bool canAccept;
  final List<QuoteRevision> revisions;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Quotation({
    required this.id,
    this.code = '',
    required this.status,
    this.revision = 1,
    this.title = '',
    this.enquiryId = '',
    this.enquiryCode = '',
    this.shootType = '',
    this.location = '',
    this.partner,
    this.client,
    this.dates = const [],
    this.startHour,
    this.hours,
    this.endHour,
    this.items = const [],
    this.subtotal = 0,
    this.discount = 0,
    required this.total,
    this.advancePercent = 30,
    this.advance = 0,
    this.balance = 0,
    this.validUntil,
    this.terms = '',
    this.rejectReason,
    this.booking,
    this.canAccept = false,
    this.revisions = const [],
    this.createdAt,
    this.updatedAt,
  });

  bool get isHourly => startHour != null && hours != null;

  /// The version just before this one, for "Price dropped from ₹90,000".
  QuoteRevision? get previous {
    if (revisions.isEmpty) return null;
    return revisions.reduce((a, b) => a.revision > b.revision ? a : b);
  }

  /// Past [validUntil] (end of that day, IST ≈ local).
  bool get isPastValidity {
    final v = validUntil;
    if (v == null) return false;
    return DateTime.now().isAfter(DateTime(v.year, v.month, v.day, 23, 59, 59));
  }
}

Quotation quotationFromJson(Map<String, dynamic> j, {String? fallbackId}) {
  final enquiry = _map(j['enquiry']);
  final partner = _map(j['partner']);
  final client = _map(j['client']);
  final booking = _map(j['booking']);
  return Quotation(
    id: _sn(j['id']) ?? fallbackId ?? '',
    code: _s(j['code']),
    status: QuotationStatusX.parse(_sn(j['status'])),
    revision: _i(j['revision'], 1),
    title: _s(j['title']),
    enquiryId: _s(enquiry['id'] ?? j['enquiry_id']),
    enquiryCode: _s(enquiry['code']),
    shootType: _s(enquiry['shoot_type']),
    location: _s(enquiry['location']),
    partner: partner.isEmpty ? null : quotePartnerFromJson(partner),
    client: client.isEmpty ? null : quoteClientFromJson(client),
    dates: _days(j['dates']),
    startHour: _in(j['start_hour']),
    hours: _in(j['hours']),
    endHour: _in(j['end_hour']),
    items: _maps(j['items']).map(quoteItemFromJson).toList(),
    subtotal: _i(j['subtotal']),
    discount: _i(j['discount']),
    total: _i(j['total']),
    advancePercent: _i(j['advance_percent'], 30),
    advance: _i(j['advance']),
    balance: _i(j['balance']),
    validUntil: _day(j['valid_until']),
    terms: _s(j['terms']),
    rejectReason: _sn(j['reject_reason']),
    booking: booking.isEmpty || _sn(booking['id']) == null ? null : bookingFromJson(booking),
    canAccept: j['can_accept'] == true,
    revisions: [
      for (final r in _maps(j['revisions']))
        QuoteRevision(
          revision: _i(r['revision'], 1),
          total: _i(r['total']),
          advance: _i(r['advance']),
          discount: _i(r['discount']),
          items: _maps(r['items']).map(quoteItemFromJson).toList(),
          dates: _days(r['dates']),
          validUntil: _day(r['valid_until']),
          replacedAt: _dt(r['replaced_at']),
        ),
    ],
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

/// What the partner sends to `POST /quotations` or `PATCH /quotations/{id}`.
class QuotationDraft {
  final String title;
  final List<QuoteItem> items;
  final int discount;
  final int advancePercent;
  final DateTime? validUntil;
  final String terms;
  final List<DateTime> dates;

  /// Studios: hours, or [fullDay].
  final int? startHour;
  final int? hours;
  final bool fullDay;

  const QuotationDraft({
    this.title = '',
    required this.items,
    this.discount = 0,
    this.advancePercent = 30,
    this.validUntil,
    this.terms = '',
    this.dates = const [],
    this.startHour,
    this.hours,
    this.fullDay = false,
  });

  int get subtotal => items.fold(0, (s, i) => s + i.quantity * i.unitPrice);
  int get total => subtotal - discount;

  /// Rounded up, like the server's booking advance.
  int get advance => (total * advancePercent / 100).ceil();

  Map<String, dynamic> _all() => {
        'title': title.trim(),
        'items': [for (final i in items) i.toJson()],
        'discount': discount,
        'advance_percent': advancePercent,
        if (validUntil != null) 'valid_until': apiDate(validUntil!),
        'terms': terms.trim(),
        if (dates.isNotEmpty) 'dates': [for (final d in (dates.toList()..sort())) apiDate(d)],
        if (fullDay) 'full_day': true,
        if (!fullDay && startHour != null && hours != null) ...{'start_hour': startHour, 'hours': hours},
      };

  /// The body for a new quotation.
  Map<String, dynamic> toCreateJson(String enquiryId) {
    final m = _all();
    if ((m['title'] as String).isEmpty) m.remove('title');
    if ((m['terms'] as String).isEmpty) m.remove('terms');
    if (discount == 0) m.remove('discount');
    return {'enquiry_id': enquiryId, ...m};
  }

  /// Only what differs from [was] (the spec asks for changes only).
  Map<String, dynamic> toPatchJson(Quotation was) {
    final now = _all();
    final out = <String, dynamic>{};
    if (title.trim() != was.title) out['title'] = now['title'];
    final oldItems = [for (final i in was.items) i.toJson()].toString();
    if (now['items'].toString() != oldItems) out['items'] = now['items'];
    if (discount != was.discount) out['discount'] = discount;
    if (advancePercent != was.advancePercent) out['advance_percent'] = advancePercent;
    if (validUntil != null && (was.validUntil == null || apiDate(validUntil!) != apiDate(was.validUntil!))) {
      out['valid_until'] = now['valid_until'];
    }
    if (terms.trim() != was.terms) out['terms'] = now['terms'];
    final oldDates = [for (final d in was.dates) apiDate(d)].toString();
    if (now['dates'] != null && now['dates'].toString() != oldDates) out['dates'] = now['dates'];
    if (fullDay && was.isHourly) out['full_day'] = true;
    if (!fullDay && startHour != null && hours != null && (startHour != was.startHour || hours != was.hours)) {
      out['start_hour'] = startHour;
      out['hours'] = hours;
    }
    return out;
  }
}

/// `POST /quotations/{id}/accept`: the quotation, the held booking and the
/// order to pay (the same shape as `POST /bookings`).
class AcceptedQuote {
  final Quotation quotation;
  final Booking booking;
  final PaymentOrder order;
  const AcceptedQuote(this.quotation, this.booking, this.order);
}

// ───────────────────────── customers ─────────────────────────

/// `GET /partners/me/customers`.
class PartnerCustomer {
  final String id;
  final String name;
  final String? avatar;

  /// Only for customers who booked you.
  final String? phone;
  final int enquiries;
  final int bookings;
  final int completed;
  final bool repeatCustomer;
  final DateTime? lastActivityAt;
  const PartnerCustomer({
    required this.id,
    required this.name,
    this.avatar,
    this.phone,
    this.enquiries = 0,
    this.bookings = 0,
    this.completed = 0,
    this.repeatCustomer = false,
    this.lastActivityAt,
  });
}

PartnerCustomer partnerCustomerFromJson(Map<String, dynamic> j) => PartnerCustomer(
      id: _s(j['id']),
      name: _s(j['name'], 'Client'),
      avatar: _sn(j['avatar']),
      phone: _sn(j['phone']),
      enquiries: _i(j['enquiries']),
      bookings: _i(j['bookings']),
      completed: _i(j['completed']),
      repeatCustomer: j['repeat_customer'] == true,
      lastActivityAt: _dt(j['last_activity_at']),
    );

/// One page of a list endpoint.
class EnquiryPage<T> {
  final List<T> items;
  final int page;
  final int totalPages;
  const EnquiryPage(this.items, this.page, this.totalPages);
  bool get hasMore => page < totalPages;
}
