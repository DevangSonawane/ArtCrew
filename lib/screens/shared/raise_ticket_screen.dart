import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/models.dart';
import '../../data/support.dart';
import '../../state/app_state.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/common.dart';
import 'support_tickets_screen.dart';
import 'support_widgets.dart';
import 'ticket_detail_screen.dart';

/// Raise a support ticket (`POST /tickets` + optional `POST /tickets/uploads`).
///
/// When opened from a booking screen, [initialBookingId] and
/// [initialCategory] (`TicketCategory.booking`) are pre-filled.
class RaiseTicketScreen extends StatefulWidget {
  final String? initialBookingId;
  final TicketCategory? initialCategory;

  /// When true, pops with the created [SupportTicket] so the caller can open it.
  final bool fromTicketsList;

  const RaiseTicketScreen({
    super.key,
    this.initialBookingId,
    this.initialCategory,
    this.fromTicketsList = false,
  });

  @override
  State<RaiseTicketScreen> createState() => _RaiseTicketScreenState();
}

class _RaiseTicketScreenState extends State<RaiseTicketScreen> {
  late TicketCategory _category = widget.initialCategory ?? (widget.initialBookingId != null ? TicketCategory.booking : TicketCategory.payment);
  late String? _bookingId = widget.initialBookingId;

  final _subject = TextEditingController();
  final _description = TextEditingController();
  final List<PickedSupportFile> _files = [];

  bool _submitting = false;
  bool _tooManyOpen = false;
  String? _tooManyOpenMsg;
  Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (!state.bookingsLoaded && !state.loadingBookings) {
        state.loadBookings().catchError((_) {});
      }
    });
  }

  @override
  void dispose() {
    _subject.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _addFile() async {
    if (_files.length >= supportMaxAttachments) {
      showToast(context, tr('You can attach up to {0} files.', [supportMaxAttachments]), icon: Icons.info_outline_rounded);
      return;
    }
    final f = await pickSupportAttachment(context);
    if (f == null || !mounted) return;
    setState(() {
      _files.add(f);
      _errors.remove('attachments');
    });
  }

  Future<void> _pickBooking() async {
    FocusScope.of(context).unfocus();
    final state = context.read<AppState>();
    if (!state.bookingsLoaded && !state.loadingBookings) {
      await state.loadBookings().catchError((_) {});
    }
    if (!mounted) return;
    final bookings = state.myBookings;
    final isPartner = state.role == Role.vendor;

    final picked = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SheetContainer(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.65),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Which booking?'), style: Txt.h2),
              const SizedBox(height: 4),
              Text(tr('Link a booking so support has the full context (optional).'), style: Txt.small),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.not_interested_rounded, color: AppColors.muted),
                      title: Text(tr('No booking'), style: Txt.body),
                      trailing: _bookingId == null ? Icon(Icons.check_rounded, color: AppColors.text) : null,
                      onTap: () => Navigator.pop(ctx, ''),
                    ),
                    if (bookings.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(tr('No bookings found.'), style: Txt.bodyMuted, textAlign: TextAlign.center),
                      )
                    else
                      for (final b in bookings) ...[
                        Divider(height: 1, color: AppColors.border),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${b.code} · ${isPartner ? b.clientName : b.partnerName}', style: Txt.body),
                          subtitle: Text('${b.datesShort} · ${b.status.name}', style: Txt.small),
                          trailing: _bookingId == b.id ? Icon(Icons.check_rounded, color: AppColors.text) : null,
                          onTap: () => Navigator.pop(ctx, b.id),
                        ),
                      ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _bookingId = picked.isEmpty ? null : picked;
      _errors.remove('booking_id');
    });
  }

  bool get _canSubmit {
    final s = _subject.text.trim();
    final d = _description.text.trim();
    return !_submitting &&
        s.length >= supportSubjectMin &&
        s.length <= supportSubjectMax &&
        d.length >= supportDescriptionMin &&
        d.length <= supportDescriptionMax;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final s = _subject.text.trim();
    final d = _description.text.trim();
    final localErrors = <String, String>{};
    if (s.length < supportSubjectMin || s.length > supportSubjectMax) {
      localErrors['subject'] = tr('Subject must be {0}–{1} characters.', [supportSubjectMin, supportSubjectMax]);
    }
    if (d.length < supportDescriptionMin || d.length > supportDescriptionMax) {
      localErrors['description'] = tr('Description must be {0}–{1} characters.', [supportDescriptionMin, supportDescriptionMax]);
    }
    if (localErrors.isNotEmpty) {
      setState(() => _errors = localErrors);
      return;
    }

    setState(() {
      _submitting = true;
      _tooManyOpen = false;
      _tooManyOpenMsg = null;
      _errors = {};
    });

    try {
      final created = await context.read<AppState>().createTicket(
            category: _category,
            subject: s,
            description: d,
            bookingId: _bookingId,
            attachments: [for (final f in _files) (bytes: f.bytes, contentType: f.contentType)],
          );
      if (!mounted) return;
      showToast(context, tr('Ticket {0} submitted', [created.code]));
      if (widget.fromTicketsList) {
        Navigator.of(context).pop(created);
      } else {
        await Navigator.of(context).pushReplacement(fadeRoute(TicketDetailScreen(ticketId: created.id)));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errors = {for (final f in e.errors) f.field: f.message};
        if (e.code == 'TOO_MANY_OPEN') {
          _tooManyOpen = true;
          _tooManyOpenMsg = e.message;
        }
      });
      if (_errors.isEmpty && !_tooManyOpen) {
        showError(context, e);
      } else if (_errors.isNotEmpty) {
        showToast(context, e.userMessage, icon: Icons.error_outline_rounded);
      }
    }
  }

  void _openMyTickets() {
    if (widget.fromTicketsList) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(fadeRoute(const SupportTicketsScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final Booking? linkedBooking = _bookingId == null ? null : state.bookingById(_bookingId!);
    final isPartner = state.role == Role.vendor;

    return Scaffold(
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
                child: Row(children: [
                  const BackBtn(),
                  const SizedBox(width: 4),
                  Expanded(child: Text(tr('Raise a ticket'), style: Txt.h3)),
                ]),
              ),
              Expanded(
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  children: [
                    if (_tooManyOpen) ...[
                      Card2(
                        color: AppColors.danger.withValues(alpha: 0.08),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Icon(Icons.info_outline_rounded, color: AppColors.danger, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _tooManyOpenMsg ?? tr('You already have 5 open tickets.'),
                                  style: Txt.body.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ]),
                            const SizedBox(height: 8),
                            Text(tr('Close a solved ticket before opening a new one.'), style: Txt.small),
                            const SizedBox(height: 10),
                            OutlineBtn(
                              label: tr('Go to My tickets'),
                              icon: Icons.support_agent_rounded,
                              height: 40,
                              onTap: _openMyTickets,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    FieldLabel(tr('Category')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in TicketCategory.values)
                          ChoiceChip(
                            label: Text(c.label),
                            selected: _category == c,
                            onSelected: (_) => setState(() {
                              _category = c;
                              _errors.remove('category');
                            }),
                            labelStyle: Txt.small.copyWith(
                              color: _category == c ? AppColors.bg : AppColors.text,
                              fontWeight: _category == c ? FontWeight.w600 : FontWeight.w500,
                            ),
                            selectedColor: AppColors.text,
                            backgroundColor: AppColors.surface,
                            side: BorderSide(color: _category == c ? AppColors.text : AppColors.border),
                            showCheckmark: false,
                          ),
                      ],
                    ),
                    if (_errors['category'] != null) ...[
                      const SizedBox(height: 6),
                      Text(_errors['category']!, style: Txt.small.copyWith(color: AppColors.danger)),
                    ],
                    FieldLabel(tr('Booking (optional)')),
                    Card2(
                      onTap: _pickBooking,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          Icon(Icons.event_note_outlined, size: 19, color: AppColors.muted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _bookingId == null
                                ? Text(tr('Which booking is this about?'), style: Txt.bodyMuted)
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        linkedBooking != null
                                            ? '${linkedBooking.code} · ${isPartner ? linkedBooking.clientName : linkedBooking.partnerName}'
                                            : tr('Booking {0}', [_bookingId]),
                                        style: Txt.body.copyWith(fontWeight: FontWeight.w600),
                                      ),
                                      if (linkedBooking != null)
                                        Text(linkedBooking.datesShort, style: Txt.small),
                                    ],
                                  ),
                          ),
                          if (_bookingId != null)
                            IconButton(
                              tooltip: tr('Clear booking'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                              onPressed: () => setState(() {
                                _bookingId = null;
                                _errors.remove('booking_id');
                              }),
                            )
                          else
                            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                        ],
                      ),
                    ),
                    if (_errors['booking_id'] != null) ...[
                      const SizedBox(height: 6),
                      Text(_errors['booking_id']!, style: Txt.small.copyWith(color: AppColors.danger)),
                    ],
                    FieldLabel(tr('Subject')),
                    TextField(
                      controller: _subject,
                      maxLength: supportSubjectMax,
                      textCapitalization: TextCapitalization.sentences,
                      style: Txt.body,
                      onChanged: (_) => setState(() => _errors.remove('subject')),
                      decoration: InputDecoration(
                        hintText: tr('Short summary (5–150 characters)'),
                        counterText: '',
                        errorText: _errors['subject'],
                      ),
                    ),
                    FieldLabel(tr('Description')),
                    TextField(
                      controller: _description,
                      minLines: 4,
                      maxLines: 8,
                      maxLength: supportDescriptionMax,
                      textCapitalization: TextCapitalization.sentences,
                      style: Txt.body,
                      onChanged: (_) => setState(() => _errors.remove('description')),
                      decoration: InputDecoration(
                        hintText: tr('Explain what happened, when it happened, and any details that help us check.'),
                        counterText: '',
                        errorText: _errors['description'],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tr('Screenshots or PDFs'), style: Txt.h3),
                              Text(tr('Optional · up to {0} files, 10 MB each', [supportMaxAttachments]), style: Txt.small),
                            ],
                          ),
                        ),
                        OutlineBtn(
                          label: tr('Add'),
                          icon: Icons.attach_file_rounded,
                          height: 38,
                          onTap: _files.length < supportMaxAttachments && !_submitting ? _addFile : null,
                        ),
                      ],
                    ),
                    if (_errors['attachments'] != null) ...[
                      const SizedBox(height: 6),
                      Text(_errors['attachments']!, style: Txt.small.copyWith(color: AppColors.danger)),
                    ],
                    if (_files.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      PickedAttachmentsStrip(
                        files: _files,
                        onRemove: (i) => setState(() => _files.removeAt(i)),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: GradientButton(
                  label: tr('Submit ticket'),
                  height: 52,
                  loading: _submitting,
                  onTap: _canSubmit ? _submit : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
