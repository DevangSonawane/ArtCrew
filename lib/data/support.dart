// Help & Support (SUPPORT_APP_API.md): tickets, messages, attachments, and rules.
import '../core/l10n.dart';
import 'api/api_client.dart' show ApiException;

// ───────────────────────── Enums ─────────────────────────

enum TicketCategory {
  booking,
  payment,
  refund,
  account,
  partnerOnboarding,
  appBug,
  other,
}

extension TicketCategoryX on TicketCategory {
  String get api => switch (this) {
        TicketCategory.booking => 'booking',
        TicketCategory.payment => 'payment',
        TicketCategory.refund => 'refund',
        TicketCategory.account => 'account',
        TicketCategory.partnerOnboarding => 'partner_onboarding',
        TicketCategory.appBug => 'app_bug',
        TicketCategory.other => 'other',
      };

  String get label => switch (this) {
        TicketCategory.booking => tr('Booking'),
        TicketCategory.payment => tr('Payment'),
        TicketCategory.refund => tr('Refund'),
        TicketCategory.account => tr('Account'),
        TicketCategory.partnerOnboarding => tr('Partner onboarding'),
        TicketCategory.appBug => tr('App bug'),
        TicketCategory.other => tr('Other'),
      };

  static TicketCategory parse(String? s) => switch (s) {
        'booking' => TicketCategory.booking,
        'payment' => TicketCategory.payment,
        'refund' => TicketCategory.refund,
        'account' => TicketCategory.account,
        'partner_onboarding' => TicketCategory.partnerOnboarding,
        'app_bug' => TicketCategory.appBug,
        _ => TicketCategory.other,
      };
}

enum TicketStatus {
  open,
  inProgress,
  waitingOnUser,
  resolved,
  closed,
}

extension TicketStatusX on TicketStatus {
  String get api => switch (this) {
        TicketStatus.open => 'open',
        TicketStatus.inProgress => 'in_progress',
        TicketStatus.waitingOnUser => 'waiting_on_user',
        TicketStatus.resolved => 'resolved',
        TicketStatus.closed => 'closed',
      };

  /// User-facing labels from SUPPORT_APP_API.md section 4.
  String get label => switch (this) {
        TicketStatus.open => tr('Waiting for support'),
        TicketStatus.inProgress => tr('Support is working on it'),
        TicketStatus.waitingOnUser => tr('Support replied: your turn'),
        TicketStatus.resolved => tr('Solved'),
        TicketStatus.closed => tr('Closed'),
      };

  static TicketStatus parse(String? s) => switch (s) {
        'in_progress' => TicketStatus.inProgress,
        'waiting_on_user' => TicketStatus.waitingOnUser,
        'resolved' => TicketStatus.resolved,
        'closed' => TicketStatus.closed,
        _ => TicketStatus.open,
      };
}

enum TicketAuthorRole { user, staff, system }

extension TicketAuthorRoleX on TicketAuthorRole {
  static TicketAuthorRole parse(String? s) => switch (s) {
        'staff' => TicketAuthorRole.staff,
        'system' => TicketAuthorRole.system,
        _ => TicketAuthorRole.user,
      };
}

enum DisputeCategory {
  noShow,
  late,
  quality,
  deliverables,
  payment,
  behaviour,
  other,
}

extension DisputeCategoryX on DisputeCategory {
  String get api => switch (this) {
        DisputeCategory.noShow => 'no_show',
        DisputeCategory.late => 'late',
        DisputeCategory.quality => 'quality',
        DisputeCategory.deliverables => 'deliverables',
        DisputeCategory.payment => 'payment',
        DisputeCategory.behaviour => 'behaviour',
        DisputeCategory.other => 'other',
      };

  /// User-facing labels from SUPPORT_APP_API.md section 8a.
  String get label => switch (this) {
        DisputeCategory.noShow => tr('Didn\'t show up'),
        DisputeCategory.late => tr('Arrived late'),
        DisputeCategory.quality => tr('Poor photo / video quality'),
        DisputeCategory.deliverables => tr('Photos late or missing'),
        DisputeCategory.payment => tr('Payment problem'),
        DisputeCategory.behaviour => tr('Unprofessional behaviour'),
        DisputeCategory.other => tr('Something else'),
      };

  static DisputeCategory parse(String? s) => switch (s) {
        'no_show' => DisputeCategory.noShow,
        'late' => DisputeCategory.late,
        'quality' => DisputeCategory.quality,
        'deliverables' => DisputeCategory.deliverables,
        'payment' => DisputeCategory.payment,
        'behaviour' => DisputeCategory.behaviour,
        _ => DisputeCategory.other,
      };
}

enum DisputeStatus {
  open,
  inReview,
  resolved,
  rejected,
}

extension DisputeStatusX on DisputeStatus {
  String get api => switch (this) {
        DisputeStatus.open => 'open',
        DisputeStatus.inReview => 'in_review',
        DisputeStatus.resolved => 'resolved',
        DisputeStatus.rejected => 'rejected',
      };

  /// Compact badge label.
  String get shortLabel => switch (this) {
        DisputeStatus.open => trIn('status', 'Open'),
        DisputeStatus.inReview => tr('In review'),
        DisputeStatus.resolved => tr('Resolved'),
        DisputeStatus.rejected => tr('Closed without action'),
      };

  /// Full user-facing status description from SUPPORT_APP_API.md section 8b.
  String get label => switch (this) {
        DisputeStatus.open => tr('Received, waiting for the Art Crew team'),
        DisputeStatus.inReview => tr('The team is looking into it'),
        DisputeStatus.resolved => tr('Resolved'),
        DisputeStatus.rejected => tr('Closed without action'),
      };

  static DisputeStatus parse(String? s) => switch (s) {
        'in_review' => DisputeStatus.inReview,
        'resolved' => DisputeStatus.resolved,
        'rejected' => DisputeStatus.rejected,
        _ => DisputeStatus.open,
      };
}

// ───────────────────────── Models ─────────────────────────

class TicketBookingRef {
  final String id;
  final String code;
  final String status;
  const TicketBookingRef({required this.id, required this.code, this.status = ''});
}

class TicketAttachment {
  final String contentType;
  final String url;
  const TicketAttachment({required this.contentType, required this.url});

  bool get isPdf => contentType == 'application/pdf';
}

class TicketAuthor {
  final String id;
  final String name;
  const TicketAuthor({required this.id, required this.name});
}

class TicketMessage {
  final String id;
  final TicketAuthorRole authorRole;
  final TicketAuthor? author;
  final String? body;
  final List<TicketAttachment> attachments;
  final DateTime createdAt;

  const TicketMessage({
    required this.id,
    required this.authorRole,
    this.author,
    this.body,
    this.attachments = const [],
    required this.createdAt,
  });
}

class SupportTicket {
  final String id;
  final String code;
  final TicketCategory category;
  final String subject;
  final TicketStatus status;
  final TicketBookingRef? booking;
  final DateTime? lastMessageAt;
  final String? lastMessageBy;
  final DateTime? resolvedAt;
  final DateTime? closedAt;
  final int? satisfactionRating;
  final DateTime createdAt;
  final bool unread;
  final bool canReopen;
  final bool canRate;
  final List<TicketMessage> messages;

  /// When this ticket detail was fetched, for tracking 1-hour attachment URL expiry.
  final DateTime? fetchedAt;

  const SupportTicket({
    required this.id,
    required this.code,
    required this.category,
    required this.subject,
    required this.status,
    this.booking,
    this.lastMessageAt,
    this.lastMessageBy,
    this.resolvedAt,
    this.closedAt,
    this.satisfactionRating,
    required this.createdAt,
    this.unread = false,
    this.canReopen = false,
    this.canRate = false,
    this.messages = const [],
    this.fetchedAt,
  });

  bool get isOpenForReply =>
      status == TicketStatus.open ||
      status == TicketStatus.inProgress ||
      status == TicketStatus.waitingOnUser ||
      status == TicketStatus.resolved;

  DateTime get activityAt => lastMessageAt ?? createdAt;

  SupportTicket copyWith({
    TicketStatus? status,
    bool? unread,
    bool? canReopen,
    bool? canRate,
    int? satisfactionRating,
    List<TicketMessage>? messages,
    DateTime? lastMessageAt,
    String? lastMessageBy,
  }) =>
      SupportTicket(
        id: id,
        code: code,
        category: category,
        subject: subject,
        status: status ?? this.status,
        booking: booking,
        lastMessageAt: lastMessageAt ?? this.lastMessageAt,
        lastMessageBy: lastMessageBy ?? this.lastMessageBy,
        resolvedAt: resolvedAt,
        closedAt: closedAt,
        satisfactionRating: satisfactionRating ?? this.satisfactionRating,
        createdAt: createdAt,
        unread: unread ?? this.unread,
        canReopen: canReopen ?? this.canReopen,
        canRate: canRate ?? this.canRate,
        messages: messages ?? this.messages,
        fetchedAt: fetchedAt,
      );
}

class TicketPage {
  final List<SupportTicket> items;
  final int page;
  final int totalPages;
  final int total;
  const TicketPage(this.items, this.page, this.totalPages, this.total);
}

/// One slot returned by `POST /tickets/uploads`.
class TicketUploadSlot {
  final String uploadUrl;
  final String method;
  final Map<String, String> headers;
  final String key;
  final int expiresIn;
  const TicketUploadSlot({
    required this.uploadUrl,
    this.method = 'PUT',
    this.headers = const {},
    required this.key,
    this.expiresIn = 900,
  });
}

class DisputeBookingRef {
  final String id;
  final String code;
  final String status;
  final List<DateTime> dates;
  const DisputeBookingRef({
    required this.id,
    required this.code,
    this.status = '',
    this.dates = const [],
  });
}

class BookingDispute {
  final String id;
  final String code;
  final DisputeStatus status;
  final DisputeCategory category;
  final String description;
  final String raisedByRole;
  final bool raisedByMe;
  final DisputeBookingRef? booking;
  final String? resolution;
  final int refundAmount;
  final DateTime? closedAt;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const BookingDispute({
    required this.id,
    required this.code,
    required this.status,
    required this.category,
    required this.description,
    required this.raisedByRole,
    required this.raisedByMe,
    this.booking,
    this.resolution,
    this.refundAmount = 0,
    this.closedAt,
    required this.createdAt,
    this.updatedAt,
  });

  bool get isOpen => status == DisputeStatus.open || status == DisputeStatus.inReview;
  DateTime get activityAt => updatedAt ?? closedAt ?? createdAt;
}

class DisputePage {
  final List<BookingDispute> items;
  final int page;
  final int totalPages;
  final int total;
  const DisputePage(this.items, this.page, this.totalPages, this.total);
}

// ───────────────────────── Rules & constants ─────────────────────────

const supportMaxAttachments = 5;
const supportMaxFileBytes = 10 * 1024 * 1024;
const supportSubjectMin = 5;
const supportSubjectMax = 150;
const supportDescriptionMin = 10;
const supportDescriptionMax = 4000;
const supportReplyMax = 4000;
const supportReopenReasonMax = 1000;
const supportFeedbackCommentMax = 500;
const disputeDescriptionMin = 20;
const disputeDescriptionMax = 2000;
const disputeWindowDays = 30;

/// Sniffs JPG, PNG, WebP, HEIC or PDF from the file's leading bytes.
String supportContentTypeOf(List<int> b) {
  bool at(int i, List<int> sig) =>
      b.length >= i + sig.length && [for (var k = 0; k < sig.length; k++) b[i + k] == sig[k]].every((x) => x);
  if (at(0, const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf';
  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  if (at(4, const [0x66, 0x74, 0x79, 0x70])) return 'image/heic';
  throw const ApiException(
    status: 422,
    code: 'INVALID_ATTACHMENTS',
    message: 'Please choose a JPG, PNG, WebP, HEIC or PDF file.',
  );
}

// ───────────────────────── JSON mappers ─────────────────────────

String _s(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';
String? _sn(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
Map<String, dynamic> _map(dynamic v) => v is Map ? v.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};

TicketBookingRef? ticketBookingRefFromJson(dynamic v) {
  if (v is! Map) return null;
  final m = _map(v);
  final id = _sn(m['id']);
  if (id == null) return null;
  return TicketBookingRef(id: id, code: _s(m['code']), status: _s(m['status']));
}

TicketAttachment ticketAttachmentFromJson(Map<String, dynamic> j) => TicketAttachment(
      contentType: _s(j['content_type']),
      url: _s(j['url']),
    );

TicketMessage ticketMessageFromJson(Map<String, dynamic> j) {
  final a = j['author'];
  TicketAuthor? author;
  if (a is Map) {
    final am = _map(a);
    author = TicketAuthor(id: _s(am['id']), name: _s(am['name']));
  }
  return TicketMessage(
    id: _s(j['id']),
    authorRole: TicketAuthorRoleX.parse(_sn(j['author_role'])),
    author: author,
    body: _sn(j['body']),
    attachments: [
      for (final x in (j['attachments'] as List? ?? const []))
        if (x is Map) ticketAttachmentFromJson(_map(x)),
    ],
    createdAt: _dt(j['created_at']) ?? DateTime.now(),
  );
}

SupportTicket supportTicketFromJson(Map<String, dynamic> j, {DateTime? fetchedAt}) {
  final rawMsgs = j['messages'] as List? ?? const [];
  return SupportTicket(
    id: _s(j['id']),
    code: _s(j['code']),
    category: TicketCategoryX.parse(_sn(j['category'])),
    subject: _s(j['subject']),
    status: TicketStatusX.parse(_sn(j['status'])),
    booking: ticketBookingRefFromJson(j['booking']),
    lastMessageAt: _dt(j['last_message_at']),
    lastMessageBy: _sn(j['last_message_by']),
    resolvedAt: _dt(j['resolved_at']),
    closedAt: _dt(j['closed_at']),
    satisfactionRating: (j['satisfaction_rating'] as num?)?.toInt(),
    createdAt: _dt(j['created_at']) ?? DateTime.now(),
    unread: j['unread'] == true,
    canReopen: j['can_reopen'] == true,
    canRate: j['can_rate'] == true,
    messages: [for (final m in rawMsgs) if (m is Map) ticketMessageFromJson(_map(m))],
    fetchedAt: fetchedAt ?? (rawMsgs.isNotEmpty ? DateTime.now() : null),
  );
}

TicketUploadSlot ticketUploadSlotFromJson(Map<String, dynamic> j) => TicketUploadSlot(
      uploadUrl: _s(j['upload_url']),
      method: _s(j['method'], 'PUT'),
      headers: {for (final e in _map(j['headers']).entries) e.key: '${e.value}'},
      key: _s(j['key']),
      expiresIn: (j['expires_in'] as num?)?.toInt() ?? 900,
    );

DisputeBookingRef? disputeBookingRefFromJson(dynamic v) {
  if (v is! Map) return null;
  final m = _map(v);
  final id = _sn(m['id']);
  if (id == null) return null;
  final dates = <DateTime>[
    for (final raw in (m['dates'] as List? ?? const []))
      if (raw is String && DateTime.tryParse(raw) != null) DateTime.parse(raw).toLocal(),
  ];
  return DisputeBookingRef(
    id: id,
    code: _s(m['code']),
    status: _s(m['status']),
    dates: dates,
  );
}

BookingDispute bookingDisputeFromJson(Map<String, dynamic> j) => BookingDispute(
      id: _s(j['id']),
      code: _s(j['code']),
      status: DisputeStatusX.parse(_sn(j['status'])),
      category: DisputeCategoryX.parse(_sn(j['category'])),
      description: _s(j['description']),
      raisedByRole: _s(j['raised_by_role']),
      raisedByMe: j['raised_by_me'] == true,
      booking: disputeBookingRefFromJson(j['booking']),
      resolution: _sn(j['resolution']),
      refundAmount: (j['refund_amount'] as num?)?.toInt() ?? 0,
      closedAt: _dt(j['closed_at']),
      createdAt: _dt(j['created_at']) ?? DateTime.now(),
      updatedAt: _dt(j['updated_at']),
    );
