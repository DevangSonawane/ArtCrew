// Phase 5: notifications, chat and masked calls (PHASE5_API.md).
// Models and their JSON readers live together here, like kyc.dart.

import '../core/l10n.dart';
import 'models.dart';

// ───────────────────────── small readers ─────────────────────────

String _s(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';
String? _sn(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
Map<String, dynamic> _map(dynamic v) => v is Map ? v.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};

// ───────────────────────── Notifications ─────────────────────────

/// Server `type` → the icon family used in the list and the banner.
NotifKind notifKindOf(String? type) => switch (type) {
      'booking_paid' || 'refund_initiated' || 'refund_processed' || 'payout_sent' => NotifKind.payment,
      'shoot_reminder' => NotifKind.reminder,
      'review_request' || 'review_received' || 'review_reply' => NotifKind.review,
      'shortlist_vote' => NotifKind.shortlist,
      'kyc_approved' || 'kyc_rejected' => NotifKind.kyc,
      'message' || 'chat' || 'chat_message' => NotifKind.message,
      'followup_due' => NotifKind.reminder,
      _ when type != null && (type.startsWith('gallery_') || type.startsWith('selection_') || type.startsWith('album_')) => NotifKind.gallery,
      _ when type != null && (type.startsWith('enquiry_') || type.startsWith('quotation_')) => NotifKind.enquiry,
      _ when type != null && (type.startsWith('ticket_') || type.startsWith('dispute_')) => NotifKind.support,
      _ => NotifKind.booking,
    };

/// `GET /notifications` item, or the `notification` of a live event.
AppNotification notificationFromJson(Map<String, dynamic> j) {
  final type = _s(j['type']);
  return AppNotification(
    id: _s(j['id']),
    type: type,
    kind: notifKindOf(type),
    title: _s(j['title'], 'Art Crew'),
    body: _s(j['body']),
    data: _map(j['data']).map((k, v) => MapEntry(k, v == null ? '' : '$v')),
    time: _dt(j['created_at']),
    read: j['read'] == true || j['read_at'] != null,
  );
}

class NotificationPage {
  final List<AppNotification> items;
  final int page;
  final int totalPages;

  /// `meta.unread`: the bell badge.
  final int unread;
  const NotificationPage(this.items, this.page, this.totalPages, this.unread);
}

// ───────────────────────── Chat ─────────────────────────

/// The person on the other side of a chat.
class ChatPeer {
  final String id;
  final String? partnerId;
  final String name;
  final String? avatar;

  /// `partner` or `client`.
  final String role;
  const ChatPeer({required this.id, this.partnerId, required this.name, this.avatar, this.role = ''});
}

enum ChatKind { booking, enquiry }

/// One chat: either a paid booking or an enquiry before booking.
class ChatThread {
  final String id;
  final ChatKind kind;
  final String bookingId;
  final String bookingCode;
  final BookingStatus bookingStatus;
  final String enquiryId;
  final String enquiryCode;
  final String enquiryStatus;
  final String enquiryShootType;
  final String? enquiryBookingId;
  final List<DateTime> dates;
  final ChatPeer other;
  String? lastPreview;
  DateTime? lastAt;
  int unread;
  bool canSend;

  /// Photo links stay valid this long (seconds).
  final int imageUrlTtl;

  /// When the other side last read the chat, if the server says.
  DateTime? otherReadAt;

  ChatThread({
    required this.id,
    this.kind = ChatKind.booking,
    this.bookingId = '',
    this.bookingCode = '',
    this.bookingStatus = BookingStatus.confirmed,
    this.enquiryId = '',
    this.enquiryCode = '',
    this.enquiryStatus = '',
    this.enquiryShootType = '',
    this.enquiryBookingId,
    required this.dates,
    required this.other,
    this.lastPreview,
    this.lastAt,
    this.unread = 0,
    this.canSend = true,
    this.imageUrlTtl = 3600,
    this.otherReadAt,
  });

  bool get isEnquiry => kind == ChatKind.enquiry;
  bool get isBooking => kind == ChatKind.booking;

  /// Calls work for upcoming booking chats only (not enquiry chats).
  bool get canCall => !isEnquiry && (bookingStatus == BookingStatus.pending || bookingStatus == BookingStatus.confirmed);

  String get subtitle {
    if (isEnquiry) {
      return [
        if (enquiryCode.isNotEmpty) tr('Enquiry {0}', [enquiryCode]) else tr('Enquiry'),
        if (enquiryShootType.isNotEmpty) enquiryShootType,
      ].join(' · ');
    }
    return [
      bookingCode,
      if (dates.isNotEmpty) dates.map((d) => '${d.day}/${d.month}').join(', '),
    ].join(' · ');
  }
}

BookingStatus _bookingStatus(String? s) => switch (s) {
      'held' => BookingStatus.held,
      'expired' => BookingStatus.expired,
      'pending' => BookingStatus.pending,
      'confirmed' => BookingStatus.confirmed,
      'completed' => BookingStatus.completed,
      _ => BookingStatus.cancelled,
    };

ChatThread chatThreadFromJson(Map<String, dynamic> j) {
  final b = _map(j['booking']);
  final e = _map(j['enquiry']);
  final isEnquiry = j['kind'] == 'enquiry' || (b.isEmpty && e.isNotEmpty);
  final o = _map(j['other']);
  final last = _map(j['last_message']);
  final dateSrc = isEnquiry ? e : b;
  return ChatThread(
    id: _s(j['id']),
    kind: isEnquiry ? ChatKind.enquiry : ChatKind.booking,
    bookingId: _s(b['id'] ?? j['booking_id']),
    bookingCode: _s(b['code']),
    bookingStatus: _bookingStatus(_sn(b['status'])),
    enquiryId: _s(e['id'] ?? j['enquiry_id']),
    enquiryCode: _s(e['code']),
    enquiryStatus: _s(e['status']),
    enquiryShootType: _s(e['shoot_type']),
    enquiryBookingId: _sn(e['booking_id']),
    dates: [
      for (final d in (dateSrc['dates'] as List? ?? const []))
        if (DateTime.tryParse('$d') case final x?) DateTime(x.year, x.month, x.day),
    ]..sort(),
    other: ChatPeer(
      id: _s(o['id']),
      partnerId: _sn(o['partner_id']),
      name: _s(o['name'], tr('Art Crew member')),
      avatar: _sn(o['avatar']),
      role: _s(o['role']),
    ),
    lastPreview: _sn(last['preview']),
    lastAt: _dt(last['at']),
    unread: (j['unread_count'] as num?)?.toInt() ?? 0,
    canSend: j['can_send'] != false,
    imageUrlTtl: (j['image_url_ttl'] as num?)?.toInt() ?? 3600,
    otherReadAt: _dt(j['other_read_at']),
  );
}

enum MsgState { sent, sending, failed }

class ChatMessage {
  final String id;
  final String threadId;
  final String senderId;
  final bool isMine;

  /// `text` or `image`.
  final String kind;
  final String? text;
  final String? imageUrl;
  final bool masked;
  final DateTime createdAt;

  /// Local only: a message on its way, or one that failed to send.
  final MsgState state;

  /// Local only: the picked photo, shown until the server's link arrives.
  final List<int>? localBytes;

  const ChatMessage({
    required this.id,
    required this.threadId,
    this.senderId = '',
    required this.isMine,
    this.kind = 'text',
    this.text,
    this.imageUrl,
    this.masked = false,
    required this.createdAt,
    this.state = MsgState.sent,
    this.localBytes,
  });

  bool get isImage => kind == 'image';

  ChatMessage copyWith({MsgState? state}) => ChatMessage(
        id: id,
        threadId: threadId,
        senderId: senderId,
        isMine: isMine,
        kind: kind,
        text: text,
        imageUrl: imageUrl,
        masked: masked,
        createdAt: createdAt,
        state: state ?? this.state,
        localBytes: localBytes,
      );

  /// Short line for the chat list.
  String get preview => isImage ? tr('Photo') : (text ?? '');
}

/// [myUserId] decides `is_mine` when the server leaves it out (live events
/// and the admin view).
ChatMessage chatMessageFromJson(Map<String, dynamic> j, {String? myUserId, String? threadId}) {
  final sender = _s(j['sender_id']);
  return ChatMessage(
    id: _s(j['id']),
    threadId: _s(j['thread_id'], threadId ?? ''),
    senderId: sender,
    isMine: j['is_mine'] is bool ? j['is_mine'] as bool : (myUserId != null && sender == myUserId),
    kind: _s(j['kind'], j['image_url'] != null ? 'image' : 'text'),
    text: _sn(j['text']),
    imageUrl: _sn(j['image_url']),
    masked: j['masked'] == true,
    createdAt: _dt(j['created_at']) ?? DateTime.now(),
  );
}

class MessagePage {
  /// Newest first.
  final List<ChatMessage> items;
  final bool hasMore;
  const MessagePage(this.items, this.hasMore);
}

class ThreadPage {
  final List<ChatThread> items;
  final int page;
  final int totalPages;

  /// `meta.unread_total`: the chat tab badge.
  final int unreadTotal;
  const ThreadPage(this.items, this.page, this.totalPages, this.unreadTotal);
}

/// `POST /threads/{id}/uploads`.
class ChatUploadTicket {
  final String uploadUrl;
  final Map<String, String> headers;
  final String key;
  const ChatUploadTicket(this.uploadUrl, this.headers, this.key);
}

ChatUploadTicket chatUploadFromJson(Map<String, dynamic> j) => ChatUploadTicket(
      _s(j['upload_url']),
      {for (final e in _map(j['headers']).entries) e.key: '${e.value}'},
      _s(j['key']),
    );

/// Shown under a message whose contact details were hidden.
const maskedNote = 'Contact details are hidden to keep your booking protected';

/// Longest text the server accepts.
const chatMaxChars = 2000;

// ───────────────────────── Calls ─────────────────────────

class CallStart {
  final String status;

  /// The number that will ring the caller.
  final String callerId;
  final String message;
  final int maxMinutes;
  const CallStart(this.status, this.callerId, this.message, this.maxMinutes);
}

CallStart callStartFromJson(Map<String, dynamic> j) => CallStart(
      _s(j['status'], 'connecting'),
      _s(j['caller_id']),
      _s(j['message'], tr('Your phone will ring in a few seconds. Pick up to be connected.')),
      (j['max_minutes'] as num?)?.toInt() ?? 30,
    );
