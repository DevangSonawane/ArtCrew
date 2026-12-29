import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/comms.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../enquiries/client_enquiries_screens.dart';
import '../enquiries/partner_enquiries_screens.dart';
import 'booking_detail_screen.dart';
import 'call_screen.dart';

/// One booking's chat between the client and the partner.
///
/// Messages arrive live over the socket while this is open, and are marked
/// read as they arrive. Sending always goes through REST.
class ChatScreen extends StatefulWidget {
  final String threadId;
  const ChatScreen({super.key, required this.threadId});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final AppState _state = context.read<AppState>();
  bool _hasText = false;
  String? _error;
  bool _picking = false;

  /// Photo links last an hour; a failed image reloads the page once a minute at most.
  DateTime? _relinkedAt;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      var t = _state.threadById(widget.threadId);
      t ??= await _state.loadThread(widget.threadId);
      final log = _state.logFor(t.id);
      final stale = log.fetchedAt == null || DateTime.now().difference(log.fetchedAt!) > Duration(seconds: (t.imageUrlTtl * 0.8).round());
      if (!log.loaded || stale) await _state.loadMessages(t.id);
      if (mounted) _state.chatOpened(t.id);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  @override
  void didUpdateWidget(ChatScreen old) {
    super.didUpdateWidget(old);
    if (old.threadId != widget.threadId) {
      _state.chatClosed(old.threadId);
      _input.clear();
      _hasText = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());
    }
  }

  @override
  void dispose() {
    _state.chatClosed(widget.threadId);
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  void _onScroll() {
    // The list is reversed: older messages are at the far end.
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
      final log = _state.logFor(widget.threadId);
      if (log.hasMore && !log.loading) _state.loadMessages(widget.threadId, older: true).catchError((_) {});
    }
  }

  Future<void> _send(ChatThread t) async {
    final msg = _input.text.trim();
    if (msg.isEmpty) return;
    _input.clear();
    setState(() => _hasText = false);
    try {
      await _state.sendText(t, msg);
    } on ApiException catch (e) {
      if (mounted) _explain(e);
    }
  }

  Future<void> _attach(ChatThread t) async {
    if (_picking) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Column(children: [
          Text(tr('Send a photo'), style: Txt.h2),
          const SizedBox(height: 6),
          Text(tr('Only the two of you can see it.'), style: Txt.bodyMuted),
          const SizedBox(height: 16),
          _SheetRow(Icons.photo_camera_outlined, tr('Take a photo'), () => Navigator.pop(ctx, ImageSource.camera)),
          _SheetRow(Icons.photo_library_outlined, tr('Choose from gallery'), () => Navigator.pop(ctx, ImageSource.gallery)),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    _picking = true;
    try {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 2000, imageQuality: 85);
      if (x == null || !mounted) return;
      final bytes = await x.readAsBytes();
      await _state.sendPhoto(t, bytes);
    } on ApiException catch (e) {
      if (mounted) _explain(e);
    } on PlatformException {
      if (mounted) showToast(context, tr('Couldn\'t open the camera or gallery.'), icon: Icons.error_outline_rounded);
    } finally {
      _picking = false;
    }
  }

  void _explain(ApiException e) {
    final msg = switch (e.code) {
      'CHAT_CLOSED' => tr('This {0} is closed.', [tIsEnquiry ? tr('enquiry') : tr('booking')]),
      'ALREADY_SENT' => tr('That photo was already sent.'),
      'INVALID_IMAGE' => tr('Please choose a JPEG, PNG, WebP or HEIC photo.'),
      _ => e.userMessage,
    };
    showToast(context, msg, icon: Icons.error_outline_rounded);
  }

  Future<void> _failedOptions(ChatThread t, ChatMessage m) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Column(children: [
          Text(tr('Not sent'), style: Txt.h2),
          const SizedBox(height: 16),
          _SheetRow(Icons.refresh_rounded, tr('Try again'), () => Navigator.pop(ctx, 'retry')),
          _SheetRow(Icons.delete_outline_rounded, tr('Delete'), () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!mounted) return;
    if (choice == 'delete') _state.discardMessage(t, m);
    if (choice == 'retry') {
      try {
        await _state.retryMessage(t, m);
      } on ApiException catch (e) {
        if (mounted) _explain(e);
      }
    }
  }

  void _relink() {
    final now = DateTime.now();
    if (_relinkedAt != null && now.difference(_relinkedAt!) < const Duration(minutes: 1)) return;
    _relinkedAt = now;
    _state.loadMessages(widget.threadId).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.threadById(widget.threadId);
    if (t == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(children: [
            const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.fromLTRB(8, 4, 0, 0), child: BackBtn())),
            Expanded(
              child: Center(
                child: _error == null ? CircularProgressIndicator(strokeWidth: 2, color: AppColors.text) : ErrorRetry(message: _error!, onRetry: _open),
              ),
            ),
          ]),
        ),
      );
    }
    final log = state.logFor(t.id);
    final msgs = log.messages;

    return Scaffold(
      body: Column(children: [
        _Header(
          t: t,
          showCall: t.canCall && state.callsAvailable,
          onCall: () => startBookingCall(context, bookingId: t.bookingId, name: t.other.name, avatar: t.other.avatar),
          onOpenParent: () {
            if (t.isEnquiry) {
              final partner = state.role == Role.vendor;
              Navigator.of(context).push(
                fadeRoute(partner ? PartnerEnquiryScreen(enquiryId: t.enquiryId) : EnquiryDetailScreen(enquiryId: t.enquiryId)),
              );
            } else {
              Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: t.bookingId)));
            }
          },
        ),
        Expanded(
          child: !log.loaded
              ? Center(
                  child: log.error != null || _error != null
                      ? ErrorRetry(message: log.error ?? _error!, onRetry: _open)
                      : CircularProgressIndicator(strokeWidth: 2, color: AppColors.text),
                )
              : ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  itemCount: msgs.length + 1,
                  itemBuilder: (_, i) {
                    if (i == msgs.length) {
                      return log.hasMore
                          ? Padding(
                              padding: const EdgeInsets.all(16),
                              child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted))),
                            )
                          : _Intro(t: t);
                    }
                    final m = msgs[i];
                    // Newest first: index i+1 is older (above), index i-1 is newer (below).
                    final older = i + 1 < msgs.length ? msgs[i + 1] : null;
                    final newer = i > 0 ? msgs[i - 1] : null;
                    final newDay = older == null || !sameDay(older.createdAt, m.createdAt);
                    final sameNext = newer != null && sameDay(newer.createdAt, m.createdAt) && newer.isMine == m.isMine;
                    final seen = m.isMine && m.state == MsgState.sent && t.otherReadAt != null && !m.createdAt.isAfter(t.otherReadAt!);
                    return Column(
                      key: ValueKey(m.id),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (newDay) _DayLabel(m.createdAt),
                        _Bubble(
                          m: m,
                          seen: seen,
                          groupedWithNext: sameNext,
                          onFailedTap: () => _failedOptions(t, m),
                          onImageError: _relink,
                        ),
                      ],
                    );
                  },
                ),
        ),
        if (!t.canSend)
          _ClosedBar(
            t: t,
            onOpenBookingChat: () => _openBookedChat(context, state, t),
          )
        else
          Container(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + MediaQuery.of(context).padding.bottom),
            decoration: BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Semantics(
                label: tr('Send a photo'),
                button: true,
                child: Pressable(
                  onTap: () => _attach(t),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.bg,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Icon(Icons.add_photo_alternate_outlined, size: 20, color: AppColors.text),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _input,
                  style: Txt.body,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: chatMaxChars,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (s) {
                    if (s.trim().isNotEmpty != _hasText) setState(() => _hasText = s.trim().isNotEmpty);
                  },
                  decoration: InputDecoration(
                    hintText: tr('Message…'),
                    counterText: '',
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.bg,
                    constraints: const BoxConstraints(minHeight: 44),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: AppColors.border)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: AppColors.text)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                label: tr('Send'),
                button: true,
                child: Pressable(
                  onTap: _hasText ? () => _send(t) : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: _hasText ? AppColors.text : AppColors.surface2),
                    child: Icon(Icons.arrow_upward_rounded, size: 20, color: _hasText ? AppColors.bg : AppColors.muted),
                  ),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
  bool get tIsEnquiry => _state.threadById(widget.threadId)?.isEnquiry ?? false;

  Future<void> _openBookedChat(BuildContext context, AppState state, ChatThread t) async {
    var bookingId = t.enquiryBookingId ?? (t.bookingId.isNotEmpty ? t.bookingId : null);
    bookingId ??= state.enquiryById(t.enquiryId)?.bookingId;
    if (bookingId == null || bookingId.isEmpty) {
      try {
        final enq = state.role == Role.vendor
            ? await ArtCrewApi.partnerEnquiry(t.enquiryId)
            : await ArtCrewApi.enquiry(t.enquiryId);
        bookingId = enq.bookingId;
      } catch (e) {
        if (context.mounted) showError(context, e);
        return;
      }
    }
    if (!context.mounted) return;
    if (bookingId == null || bookingId.isEmpty) {
      showToast(context, tr('Booking chat is not ready yet.'), icon: Icons.info_outline_rounded);
      return;
    }
    await openBookingChat(context, bookingId);
  }
}

class _ClosedBar extends StatelessWidget {
  final ChatThread t;
  final VoidCallback onOpenBookingChat;
  const _ClosedBar({required this.t, required this.onOpenBookingChat});

  @override
  Widget build(BuildContext context) {
    final booked = t.isEnquiry && t.enquiryStatus == 'booked';
    final msg = !t.isEnquiry
        ? tr('This booking was cancelled. You can still read the chat.')
        : booked
            ? tr('This enquiry was booked. Continue in the booking chat.')
            : tr('This enquiry is closed.');
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, 14, 20, 14 + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.lock_outline_rounded, size: 18, color: AppColors.muted),
            const SizedBox(width: 10),
            Expanded(child: Text(msg, style: Txt.small)),
          ]),
          if (booked) ...[
            const SizedBox(height: 10),
            OutlineBtn(
              label: tr('Open booking chat'),
              icon: Icons.chat_bubble_outline_rounded,
              height: 40,
              onTap: onOpenBookingChat,
            ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final ChatThread t;
  final bool showCall;
  final VoidCallback onCall;
  final VoidCallback onOpenParent;
  const _Header({required this.t, required this.showCall, required this.onCall, required this.onOpenParent});

  @override
  Widget build(BuildContext context) {
    final subLabel = t.isEnquiry
        ? [
            if (t.enquiryCode.isNotEmpty) tr('Enquiry {0}', [t.enquiryCode]) else tr('Enquiry'),
            if (t.enquiryShootType.isNotEmpty) t.enquiryShootType,
            if (t.dates.isNotEmpty) dateLabel(t.dates.first),
          ].join(' · ')
        : [
            tr('Booking {0}', [t.bookingCode]),
            if (t.dates.isNotEmpty) dateLabel(t.dates.first),
          ].join(' · ');

    return Container(
      padding: EdgeInsets.fromLTRB(8, MediaQuery.of(context).padding.top + 6, 12, 10),
      decoration: BoxDecoration(color: AppColors.surface, border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(children: [
        const BackBtn(),
        const SizedBox(width: 4),
        Expanded(
          child: Semantics(
            button: true,
            label: t.isEnquiry ? tr('Open enquiry {0}', [t.enquiryCode]) : tr('Open booking {0}', [t.bookingCode]),
            child: InkWell(
              onTap: onOpenParent,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Avatar(url: t.other.avatar, name: t.other.name, size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.other.name, style: Txt.h3, overflow: TextOverflow.ellipsis),
                      Text(
                        subLabel,
                        style: Txt.small.copyWith(fontSize: 11.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
        if (showCall) Semantics(label: tr('Call {0}', [t.other.name]), button: true, child: IconBtn(icon: Icons.call_outlined, onTap: onCall)),
      ]),
    );
  }
}

/// Top of the chat: what it's for, and that contact details are hidden.
class _Intro extends StatelessWidget {
  final ChatThread t;
  const _Intro({required this.t});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.shield_outlined, size: 18, color: AppColors.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                t.isEnquiry
                    ? tr('This chat is for enquiry {0}. Phone numbers, emails and UPI IDs are hidden to keep your enquiry protected.', [t.enquiryCode])
                    : tr('This chat is for booking {0}. Phone numbers, emails and UPI IDs are hidden to keep your booking protected.', [t.bookingCode]),
                style: Txt.small.copyWith(height: 1.4),
              ),
            ),
          ]),
        ),
      );
}

class _DayLabel extends StatelessWidget {
  final DateTime d;
  const _DayLabel(this.d);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(relativeDay(d).toUpperCase(), style: Txt.tiny.copyWith(letterSpacing: Txt.sp(0.9), fontSize: 10)),
          ),
        ),
      );
}

class _Bubble extends StatelessWidget {
  final ChatMessage m;
  final bool seen;
  final bool groupedWithNext;
  final VoidCallback onFailedTap;
  final VoidCallback onImageError;
  const _Bubble({
    required this.m,
    required this.seen,
    this.groupedWithNext = false,
    required this.onFailedTap,
    required this.onImageError,
  });

  @override
  Widget build(BuildContext context) {
    final mine = m.isMine;
    final fg = mine ? AppColors.bg : AppColors.text;
    final failed = m.state == MsgState.failed;
    final maxBubbleWidth = MediaQuery.of(context).size.width * 0.76;

    final meta = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(timeLabel(m.createdAt), style: Txt.tiny.copyWith(fontSize: 10, color: fg.withValues(alpha: 0.65))),
      if (mine) ...[
        const SizedBox(width: 4),
        Icon(
          switch (m.state) {
            MsgState.sending => Icons.schedule_rounded,
            MsgState.failed => Icons.error_outline_rounded,
            MsgState.sent => seen ? Icons.done_all_rounded : Icons.done_rounded,
          },
          size: 13,
          color: fg.withValues(alpha: 0.75),
          semanticLabel: switch (m.state) {
            MsgState.sending => tr('Sending'),
            MsgState.failed => tr('Not sent'),
            MsgState.sent => seen ? tr('Seen') : tr('Sent'),
          },
        ),
      ],
    ]);

    final content = m.isImage
        ? _Photo(m: m, onError: onImageError)
        : Text(m.text ?? '', style: Txt.body.copyWith(color: fg, height: 1.4));

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxBubbleWidth),
      padding: m.isImage ? const EdgeInsets.all(4) : const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: mine ? AppColors.text : AppColors.surface,
        border: mine ? null : Border.all(color: AppColors.border),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(mine ? 18 : 6),
          bottomRight: Radius.circular(mine ? 6 : 18),
        ),
      ),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: content),
            const SizedBox(height: 3),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(padding: m.isImage ? const EdgeInsets.fromLTRB(0, 0, 8, 4) : EdgeInsets.zero, child: meta),
            ),
          ],
        ),
      ),
    );

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.only(bottom: groupedWithNext ? 4 : 10),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
          child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
            Opacity(
              opacity: m.state == MsgState.sending ? 0.7 : 1,
              child: failed ? GestureDetector(onTap: onFailedTap, child: bubble) : bubble,
            ),
            if (failed)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 4),
                child: GestureDetector(onTap: onFailedTap, child: Text(tr('Not sent. Tap to retry.'), style: Txt.tiny.copyWith(color: AppColors.danger))),
              ),
            if (m.masked)
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(Icons.shield_outlined, size: 12, color: AppColors.muted),
                  ),
                  const SizedBox(width: 4),
                  Flexible(child: Text(tr(maskedNote), style: Txt.tiny.copyWith(fontSize: 10.5))),
                ]),
              ),
          ]),
        ),
      ),
    ).animate().fadeIn(duration: 200.ms).slideY(begin: 0.15, duration: 250.ms, curve: Curves.easeOutCubic);
  }
}

class _Photo extends StatelessWidget {
  final ChatMessage m;
  final VoidCallback onError;
  const _Photo({required this.m, required this.onError});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width * 0.6;
    final local = m.localBytes;
    final Widget img = local != null && m.imageUrl == null
        ? Image.memory(Uint8List.fromList(local), width: w, height: w, fit: BoxFit.cover)
        : Image.network(
            m.imageUrl ?? '',
            width: w,
            height: w,
            fit: BoxFit.cover,
            loadingBuilder: (_, child, p) => p == null ? child : SizedBox(width: w, height: w, child: const ShimmerBox(height: double.infinity, radius: 14)),
            errorBuilder: (_, _, _) {
              // Links last an hour: fetch the page again for fresh ones.
              WidgetsBinding.instance.addPostFrameCallback((_) => onError());
              return Container(
                width: w,
                height: w,
                color: AppColors.surface2,
                child: Icon(Icons.image_not_supported_outlined, color: AppColors.muted),
              );
            },
          );
    return Semantics(
      image: true,
      button: true,
      label: tr('Photo. Tap to open.'),
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(fadeRoute(_PhotoViewer(m: m))),
        child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Hero(tag: 'chat-${m.id}', child: img)),
      ),
    );
  }
}

class _PhotoViewer extends StatelessWidget {
  final ChatMessage m;
  const _PhotoViewer({required this.m});

  @override
  Widget build(BuildContext context) {
    final local = m.localBytes;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: InteractiveViewer(
            maxScale: 4,
            child: Center(
              child: Hero(
                tag: 'chat-${m.id}',
                child: local != null && m.imageUrl == null
                    ? Image.memory(Uint8List.fromList(local))
                    : Image.network(m.imageUrl ?? '', errorBuilder: (_, _, _) => const Icon(Icons.image_not_supported_outlined, color: Colors.white54)),
              ),
            ),
          ),
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + 8,
          left: 8,
          child: IconButton(
            tooltip: tr('Close'),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
        ),
      ]),
    );
  }
}

class _SheetRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SheetRow(this.icon, this.label, this.onTap);

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Row(children: [
            Icon(icon, size: 20, color: AppColors.text),
            const SizedBox(width: 14),
            Text(label, style: Txt.body.copyWith(fontWeight: FontWeight.w500)),
          ]),
        ),
      );
}

/// Opens the chat of [bookingId] (the "Chat" button on a booking).
Future<void> openBookingChat(BuildContext context, String bookingId) async {
  final state = context.read<AppState>();
  try {
    final t = await state.openBookingChat(bookingId);
    if (context.mounted) unawaited(Navigator.of(context).push(fadeRoute(ChatScreen(threadId: t.id))));
  } on ApiException catch (e) {
    if (!context.mounted) return;
    showToast(
      context,
      e.code == 'CHAT_NOT_AVAILABLE' ? tr('Chat opens once the advance is paid.') : e.userMessage,
      icon: Icons.chat_bubble_outline_rounded,
    );
  }
}

/// Opens the pre-booking chat of [enquiryId] (the "Chat" button on an enquiry).
Future<void> openEnquiryChat(BuildContext context, String enquiryId) async {
  final state = context.read<AppState>();
  try {
    final t = await state.openEnquiryChat(enquiryId);
    if (context.mounted) unawaited(Navigator.of(context).push(fadeRoute(ChatScreen(threadId: t.id))));
  } on ApiException catch (e) {
    if (!context.mounted) return;
    showError(context, e);
  }
}
