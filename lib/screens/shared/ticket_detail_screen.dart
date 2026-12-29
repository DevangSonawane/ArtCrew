import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/support.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'booking_detail_screen.dart';
import 'booking_sheets.dart';
import 'raise_ticket_screen.dart';
import 'support_widgets.dart';

/// Conversation and lifecycle actions for one support ticket (`GET /tickets/{id}`).
///
/// Opening marks support's replies as read.
class TicketDetailScreen extends StatefulWidget {
  final String ticketId;
  const TicketDetailScreen({super.key, required this.ticketId});

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  final _reply = TextEditingController();
  final _scroll = ScrollController();
  final List<PickedSupportFile> _files = [];
  late final AppState _state = context.read<AppState>();

  bool _loading = true;
  bool _sending = false;
  bool _acting = false;
  String? _error;
  DateTime? _relinkedAt;

  @override
  void initState() {
    super.initState();
    _state.ticketOpened(widget.ticketId);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(TicketDetailScreen old) {
    super.didUpdateWidget(old);
    if (old.ticketId != widget.ticketId) {
      _state.ticketClosed(old.ticketId);
      _state.ticketOpened(widget.ticketId);
      _reply.clear();
      _files.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  @override
  void dispose() {
    _state.ticketClosed(widget.ticketId);
    _reply.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool scrollToBottom = true}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _state.loadTicket(widget.ticketId);
      if (!mounted) return;
      setState(() => _loading = false);
      if (scrollToBottom) _scrollDown();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
    }
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _relink() {
    final now = DateTime.now();
    if (_relinkedAt != null && now.difference(_relinkedAt!) < const Duration(minutes: 1)) return;
    _relinkedAt = now;
    _state.refreshTicket(widget.ticketId).catchError((_) {});
  }

  Future<void> _pickFile() async {
    if (_files.length >= supportMaxAttachments) {
      showToast(context, tr('Up to {0} files per reply.', [supportMaxAttachments]), icon: Icons.info_outline_rounded);
      return;
    }
    final f = await pickSupportAttachment(context);
    if (f == null || !mounted) return;
    setState(() => _files.add(f));
  }

  Future<void> _sendReply(SupportTicket t) async {
    final text = _reply.text.trim();
    if ((text.isEmpty && _files.isEmpty) || _sending) return;
    setState(() => _sending = true);
    try {
      await _state.replyTicket(
        t.id,
        body: text.isEmpty ? null : text,
        attachments: [for (final f in _files) (bytes: f.bytes, contentType: f.contentType)],
      );
      if (!mounted) return;
      _reply.clear();
      _files.clear();
      setState(() => _sending = false);
      _scrollDown();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showError(context, e);
      if (e.code == 'INVALID_STATUS') await _load(scrollToBottom: false);
    }
  }

  Future<void> _close(SupportTicket t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(tr('Close this ticket?'), style: Txt.h2),
        content: Text(tr('Mark {0} as solved & closed? ("My problem is fixed")', [t.code]), style: Txt.bodyMuted),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'), style: Txt.body)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Close ticket'), style: Txt.h3)),
        ],
      ),
    );
    if (ok != true || !mounted || _acting) return;
    setState(() => _acting = true);
    try {
      await _state.closeTicket(t.id);
      if (mounted) showToast(context, tr('Ticket closed'));
    } on ApiException catch (e) {
      if (mounted) {
        showError(context, e);
        if (e.code == 'INVALID_STATUS') await _load(scrollToBottom: false);
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _reopen(SupportTicket t) async {
    final reason = await askReason(
      context,
      title: tr('Reopen {0}?', [t.code]),
      body: tr('Tell support what still needs help (optional).'),
      confirm: tr('Reopen ticket'),
      hint: tr('Reason (optional)'),
      maxLength: supportReopenReasonMax,
    );
    if (reason == null || !mounted || _acting) return;
    setState(() => _acting = true);
    try {
      await _state.reopenTicket(t.id, reason: reason.isEmpty ? null : reason);
      if (mounted) {
        showToast(context, tr('Ticket reopened'));
        _scrollDown();
      }
    } on ApiException catch (e) {
      if (mounted) {
        showError(context, e);
        if (e.code == 'INVALID_STATUS') await _load(scrollToBottom: false);
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _rate(SupportTicket t) async {
    final res = await showModalBottomSheet<({int rating, String comment})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FeedbackSheet(code: t.code),
    );
    if (res == null || !mounted || _acting) return;
    setState(() => _acting = true);
    try {
      await _state.rateTicket(t.id, rating: res.rating, comment: res.comment.isEmpty ? null : res.comment);
      if (mounted) showToast(context, tr('Thanks for your feedback!'));
    } on ApiException catch (e) {
      if (mounted) {
        showError(context, e);
        if (e.code == 'ALREADY_RATED' || e.code == 'INVALID_STATUS') await _load(scrollToBottom: false);
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  void _raiseNew(SupportTicket t) {
    Navigator.of(context).push(
      fadeRoute(
        RaiseTicketScreen(
          initialCategory: t.category,
          initialBookingId: t.booking?.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.ticketById(widget.ticketId);

    if (t == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Padding(padding: EdgeInsets.fromLTRB(8, 4, 0, 0), child: BackBtn()),
              ),
              Expanded(
                child: Center(
                  child: _error != null
                      ? ErrorRetry(message: _error!, onRetry: _load)
                      : CircularProgressIndicator(strokeWidth: 2, color: AppColors.text),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final showReply = t.isOpenForReply;
    final canSend = (_reply.text.trim().isNotEmpty || _files.isNotEmpty) && !_sending;

    return Scaffold(
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            _Header(
              ticket: t,
              onBookingTap: t.booking == null
                  ? null
                  : () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: t.booking!.id))),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.text,
                onRefresh: () => _load(scrollToBottom: false),
                child: _loading && t.messages.isEmpty
                    ? Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))
                    : ListView(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                        children: [
                          _SubjectCard(ticket: t),
                          const SizedBox(height: 14),
                          for (final (i, m) in t.messages.indexed) ...[
                            if (i == 0 || !sameDay(t.messages[i - 1].createdAt, m.createdAt))
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Center(
                                  child: Text(relativeDay(m.createdAt).toUpperCase(), style: Txt.tiny.copyWith(letterSpacing: Txt.sp(1))),
                                ),
                              ),
                            _MessageItem(
                              message: m,
                              onImageError: _relink,
                              onPdfExpired: () => _load(scrollToBottom: false),
                            ),
                          ],
                          if (t.satisfactionRating != null) ...[
                            const SizedBox(height: 8),
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.star_rounded, size: 15, color: AppColors.secondary),
                                    const SizedBox(width: 5),
                                    Text(tr('You rated support {0}/5', [t.satisfactionRating]), style: Txt.small),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
            _BottomBar(
              ticket: t,
              showReply: showReply,
              replyController: _reply,
              files: _files,
              sending: _sending,
              acting: _acting,
              canSend: canSend,
              onReplyChanged: () => setState(() {}),
              onPickFile: _pickFile,
              onRemoveFile: (i) => setState(() => _files.removeAt(i)),
              onSend: () => _sendReply(t),
              onClose: () => _close(t),
              onReopen: () => _reopen(t),
              onRate: () => _rate(t),
              onRaiseNew: () => _raiseNew(t),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final SupportTicket ticket;
  final VoidCallback? onBookingTap;
  const _Header({required this.ticket, this.onBookingTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(8, MediaQuery.of(context).padding.top + 6, 16, 10),
      decoration: BoxDecoration(color: AppColors.surface, border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(
        children: [
          const BackBtn(),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(ticket.code, style: Txt.h3),
                    const SizedBox(width: 8),
                    Flexible(child: Text(ticket.category.label, style: Txt.small, overflow: TextOverflow.ellipsis)),
                  ],
                ),
                if (ticket.booking != null)
                  GestureDetector(
                    onTap: onBookingTap,
                    child: Text(
                      tr('Booking {0} ›', [ticket.booking!.code]),
                      style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 185),
            child: TicketStatusPill(ticket.status),
          ),
        ],
      ),
    );
  }
}

class _SubjectCard extends StatelessWidget {
  final SupportTicket ticket;
  const _SubjectCard({required this.ticket});

  @override
  Widget build(BuildContext context) {
    return Card2(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ticket.subject, style: Txt.h3),
          const SizedBox(height: 4),
          Text(
            tr('Opened {0} at {1}', [dateLabel(ticket.createdAt), timeLabel(ticket.createdAt)]),
            style: Txt.small,
          ),
        ],
      ),
    );
  }
}

class _MessageItem extends StatelessWidget {
  final TicketMessage message;
  final VoidCallback onImageError;
  final Future<void> Function() onPdfExpired;
  const _MessageItem({
    required this.message,
    required this.onImageError,
    required this.onPdfExpired,
  });

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (m.authorRole == TicketAuthorRole.system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Center(
          child: Text(
            m.body ?? '',
            textAlign: TextAlign.center,
            style: Txt.small.copyWith(color: AppColors.muted),
          ),
        ),
      );
    }

    final mine = m.authorRole == TicketAuthorRole.user;
    final fg = mine ? AppColors.bg : AppColors.text;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (!mine)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Text(tr('Art Crew Support'), style: Txt.tiny.copyWith(color: AppColors.accent, fontWeight: FontWeight.w700)),
            ),
          Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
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
            child: Column(
              crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m.attachments.isNotEmpty)
                  for (final (idx, att) in m.attachments.indexed) ...[
                    if (idx > 0) const SizedBox(height: 8),
                    _AttachmentTile(
                      att: att,
                      heroTag: 'ticket-att-${m.id}-$idx',
                      mine: mine,
                      onImageError: onImageError,
                      onPdfExpired: onPdfExpired,
                    ),
                  ],
                if (m.body != null && m.body!.isNotEmpty) ...[
                  if (m.attachments.isNotEmpty) const SizedBox(height: 8),
                  Text(m.body!, style: Txt.body.copyWith(color: fg, height: 1.4)),
                ],
                const SizedBox(height: 4),
                Text(
                  timeLabel(m.createdAt),
                  style: Txt.tiny.copyWith(fontSize: 10, color: fg.withValues(alpha: 0.65)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  final TicketAttachment att;
  final String heroTag;
  final bool mine;
  final VoidCallback onImageError;
  final Future<void> Function() onPdfExpired;
  const _AttachmentTile({
    required this.att,
    required this.heroTag,
    required this.mine,
    required this.onImageError,
    required this.onPdfExpired,
  });

  @override
  Widget build(BuildContext context) {
    if (att.isPdf) {
      final fg = mine ? AppColors.bg : AppColors.text;
      return InkWell(
        onTap: () => openSupportPdf(context, att.url, onExpired: onPdfExpired),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: (mine ? AppColors.bg : AppColors.surface2).withValues(alpha: mine ? 0.14 : 1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.picture_as_pdf_outlined, size: 18, color: fg),
              const SizedBox(width: 8),
              Flexible(
                child: Text(tr('PDF attachment · Tap to open'), style: Txt.small.copyWith(color: fg, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      );
    }

    final w = MediaQuery.of(context).size.width * 0.56;
    return GestureDetector(
      onTap: () => Navigator.of(context).push(fadeRoute(SupportPhotoViewer(url: att.url, heroTag: heroTag))),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Hero(
          tag: heroTag,
          child: Image.network(
            att.url,
            width: w,
            height: 160,
            fit: BoxFit.cover,
            loadingBuilder: (_, child, p) => p == null ? child : SizedBox(width: w, height: 160, child: const ShimmerBox(radius: 12)),
            errorBuilder: (_, _, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) => onImageError());
              return Container(
                width: w,
                height: 120,
                color: AppColors.surface2,
                child: Icon(Icons.image_not_supported_outlined, color: AppColors.muted),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final SupportTicket ticket;
  final bool showReply;
  final TextEditingController replyController;
  final List<PickedSupportFile> files;
  final bool sending;
  final bool acting;
  final bool canSend;
  final VoidCallback onReplyChanged;
  final VoidCallback onPickFile;
  final ValueChanged<int> onRemoveFile;
  final VoidCallback onSend;
  final VoidCallback onClose;
  final VoidCallback onReopen;
  final VoidCallback onRate;
  final VoidCallback onRaiseNew;

  const _BottomBar({
    required this.ticket,
    required this.showReply,
    required this.replyController,
    required this.files,
    required this.sending,
    required this.acting,
    required this.canSend,
    required this.onReplyChanged,
    required this.onPickFile,
    required this.onRemoveFile,
    required this.onSend,
    required this.onClose,
    required this.onReopen,
    required this.onRate,
    required this.onRaiseNew,
  });

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    // Action buttons per SUPPORT_APP_API.md section 6:
    // - open / in_progress / waiting_on_user: Reply box · "Close ticket"
    // - resolved: Reply box (reopens) · "Rate support" if can_rate · "Close"
    // - closed: "Reopen" if can_reopen · "Rate support" if can_rate · otherwise "Raise a new ticket"
    final actions = <Widget>[
      if (t.status == TicketStatus.resolved && t.canRate)
        Expanded(
          child: GradientButton(
            label: tr('Rate support'),
            icon: Icons.star_outline_rounded,
            height: 44,
            onTap: acting ? null : onRate,
          ),
        ),
      if (t.status == TicketStatus.resolved && t.canRate) const SizedBox(width: 8),
      if (t.status == TicketStatus.open || t.status == TicketStatus.inProgress || t.status == TicketStatus.waitingOnUser)
        Expanded(
          child: OutlineBtn(
            label: tr('Close ticket'),
            icon: Icons.check_circle_outline_rounded,
            height: 42,
            onTap: acting ? null : onClose,
          ),
        )
      else if (t.status == TicketStatus.resolved)
        Expanded(
          child: OutlineBtn(
            label: tr('Close'),
            icon: Icons.check_circle_outline_rounded,
            height: 44,
            onTap: acting ? null : onClose,
          ),
        )
      else if (t.status == TicketStatus.closed) ...[
        if (t.canReopen)
          Expanded(
            child: OutlineBtn(
              label: tr('Reopen'),
              icon: Icons.refresh_rounded,
              height: 48,
              onTap: acting ? null : onReopen,
            ),
          ),
        if (t.canReopen && t.canRate) const SizedBox(width: 10),
        if (t.canRate)
          Expanded(
            child: GradientButton(
              label: tr('Rate support'),
              icon: Icons.star_outline_rounded,
              height: 48,
              onTap: acting ? null : onRate,
            ),
          ),
        if (!t.canReopen) ...[
          if (t.canRate) const SizedBox(width: 10),
          Expanded(
            child: OutlineBtn(
              label: tr('Raise a new ticket'),
              icon: Icons.add_rounded,
              height: 48,
              onTap: acting ? null : onRaiseNew,
            ),
          ),
        ],
      ],
    ];

    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + bottomPad),
      decoration: BoxDecoration(
        color: AppColors.bg,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (actions.isNotEmpty) ...[
            Row(children: actions),
            if (showReply) const SizedBox(height: 10),
          ],
          if (showReply) ...[
            if (t.status == TicketStatus.resolved)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(tr('Replying will reopen this ticket.'), style: Txt.tiny),
              ),
            if (files.isNotEmpty) ...[
              PickedAttachmentsStrip(files: files, onRemove: onRemoveFile),
              const SizedBox(height: 8),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Semantics(
                  label: tr('Attach screenshot or PDF'),
                  button: true,
                  child: IconBtn(icon: Icons.attach_file_rounded, onTap: sending ? null : onPickFile),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: replyController,
                    style: Txt.body,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: supportReplyMax,
                    maxLengthEnforcement: MaxLengthEnforcement.enforced,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => onReplyChanged(),
                    decoration: InputDecoration(
                      hintText: tr('Reply to support…'),
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: AppColors.border)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: AppColors.text)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  label: tr('Send'),
                  button: true,
                  child: Pressable(
                    onTap: canSend ? onSend : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: canSend ? AppColors.text : AppColors.surface2,
                      ),
                      child: sending
                          ? Padding(
                              padding: const EdgeInsets.all(13),
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.bg),
                            )
                          : Icon(Icons.arrow_upward_rounded, size: 22, color: canSend ? AppColors.bg : AppColors.muted),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FeedbackSheet extends StatefulWidget {
  final String code;
  const _FeedbackSheet({required this.code});

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  final _comment = TextEditingController();
  int _rating = 0;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Rate support for {0}', [widget.code]), style: Txt.h1),
            const SizedBox(height: 6),
            Text(tr('How helpful was our team?'), style: Txt.bodyMuted),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: tr('{0} star{1}', [i, i == 1 ? '' : 's']),
                    onPressed: () => setState(() => _rating = i),
                    icon: Icon(
                      i <= _rating ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: 36,
                      color: i <= _rating ? AppColors.secondary : AppColors.muted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _comment,
              maxLines: 3,
              maxLength: supportFeedbackCommentMax,
              textCapitalization: TextCapitalization.sentences,
              style: Txt.body,
              decoration: InputDecoration(
                hintText: tr('Anything else to share? (optional)'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            GradientButton(
              label: tr('Submit rating'),
              onTap: _rating == 0 ? null : () => Navigator.pop(context, (rating: _rating, comment: _comment.text.trim())),
            ),
          ],
        ),
      ),
    );
  }
}
