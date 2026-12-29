import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/enquiries.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'client_enquiries_screens.dart';
import 'enquiry_widgets.dart';

const _shootTypes = ['Wedding', 'Pre-wedding', 'Engagement', 'Birthday', 'Event', 'Maternity', 'Portrait', 'Product', 'Fashion', 'Brand collab'];
const maxEnquiryPartners = 5;

/// "Get quotes": one request to 1–5 partners (POST /enquiries).
class SendEnquiryScreen extends StatefulWidget {
  final List<Vendor> partners;
  final String? shootType;
  final String? details;
  const SendEnquiryScreen({super.key, required this.partners, this.shootType, this.details});

  @override
  State<SendEnquiryScreen> createState() => _SendEnquiryScreenState();
}

class _PhotoSlot {
  final File file;
  String? url;
  bool failed = false;
  _PhotoSlot(this.file);
}

class _SendEnquiryScreenState extends State<SendEnquiryScreen> {
  late final List<Vendor> _partners = widget.partners.take(maxEnquiryPartners).toList();
  late final _shootType = TextEditingController(text: widget.shootType ?? '');
  late final _details = TextEditingController(text: widget.details ?? '');
  final _location = TextEditingController();
  final _area = TextEditingController();
  final _guests = TextEditingController();
  final _budgetMin = TextEditingController();
  final _budgetMax = TextEditingController();
  final _dates = <DateTime>[];
  final _photos = <_PhotoSlot>[];
  int? _startHour;
  int? _hours;
  bool _sending = false;
  ApiException? _error;

  bool get _anyStudio => _partners.any((v) => v.isStudio);

  @override
  void dispose() {
    for (final c in [_shootType, _details, _location, _area, _guests, _budgetMin, _budgetMax]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _num(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), ''));

  /// The first problem to fix, or null when it can be sent.
  String? get _problem {
    if (_partners.isEmpty) return tr('Pick at least one partner');
    final t = _shootType.text.trim().length;
    if (t < 2 || t > 80) return tr('Say what kind of shoot it is');
    if (_dates.isEmpty) return tr('Add at least one date');
    if (_details.text.trim().length < 10) return tr('Tell them a little more (10+ characters)');
    final lo = _num(_budgetMin), hi = _num(_budgetMax);
    if (lo != null && hi != null && hi < lo) return tr('The maximum budget must be at least the minimum');
    if (_photos.any((p) => p.url == null && !p.failed)) return tr('Photos are still uploading');
    return null;
  }

  Future<void> _addDate() async {
    final today = dayOnly(DateTime.now());
    final d = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 2, today.month, today.day),
      initialDate: _dates.isEmpty ? today.add(const Duration(days: 7)) : _dates.last.add(const Duration(days: 1)),
      helpText: tr('Shoot date'),
    );
    if (d == null || !mounted) return;
    setState(() {
      if (!_dates.any((x) => sameDay(x, d))) _dates.add(dayOnly(d));
      _dates.sort();
    });
  }

  Future<void> _addPartners() async {
    final picked = await showModalBottomSheet<List<Vendor>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PartnerPicker(selected: _partners),
    );
    if (picked != null && mounted) {
      setState(() => _partners
        ..clear()
        ..addAll(picked));
    }
  }

  Future<void> _addPhotos() async {
    final left = 10 - _photos.length;
    if (left <= 0) return;
    final picked = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 2400, limit: left);
    if (picked.isEmpty || !mounted) return;
    final slots = [for (final x in picked.take(left)) _PhotoSlot(File(x.path))];
    setState(() => _photos.addAll(slots));
    for (final s in slots) {
      await _upload(s);
    }
  }

  Future<void> _upload(_PhotoSlot s) async {
    final state = context.read<AppState>();
    setState(() => s.failed = false);
    try {
      s.url = await state.uploadReferencePhoto(s.file);
    } catch (e) {
      s.failed = true;
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() {});
  }

  Future<void> _send() async {
    final problem = _problem;
    if (problem != null) return showToast(context, problem, icon: Icons.info_outline_rounded);
    final state = context.read<AppState>();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final sent = await state.sendEnquiry(EnquiryRequest(
        partnerIds: [for (final v in _partners) v.id],
        shootType: _shootType.text,
        dates: _dates,
        startHour: _anyStudio ? _startHour : null,
        hours: _anyStudio ? _hours : null,
        location: _location.text,
        area: _area.text,
        guests: _num(_guests),
        budgetMin: _num(_budgetMin),
        budgetMax: _num(_budgetMax),
        details: _details.text,
        referenceImages: [for (final p in _photos) ?p.url],
      ));
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(fadeRoute(_SentScreen(partners: List.of(_partners), enquiries: sent)));
    } on ApiException catch (e) {
      if (!mounted) return;
      _handle(e);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _handle(ApiException e) {
    String names(List<String> ids) {
      final hit = _partners.where((v) => ids.contains(v.id)).map((v) => v.name).toList();
      return hit.isEmpty ? tr('one of these partners') : hit.join(', ');
    }

    switch (e.code) {
      case 'ENQUIRY_EXISTS' || 'PARTNER_UNAVAILABLE':
        final ids = e.partnerIds;
        final who = names(ids);
        final msg = e.code == 'ENQUIRY_EXISTS'
            ? tr('You already asked {0}. We took them off this request.', [who])
            : tr('{0} {1} taking enquiries right now. We took them off this request.', [who, ids.length == 1 ? tr('isn\'t') : tr('aren\'t')]);
        setState(() => _partners.removeWhere((v) => ids.contains(v.id)));
        showToast(context, _partners.isEmpty ? msg : tr('{0} Send it to the rest?', [msg]), icon: Icons.info_outline_rounded);
      case 'FOREIGN_IMAGE':
        setState(_photos.clear);
        showToast(context, tr('Please add your reference photos again.'), icon: Icons.photo_library_outlined);
      case 'ENQUIRY_LIMIT':
        showToast(context, tr('You\'ve sent a lot of requests today. Please try again tomorrow.'), icon: Icons.schedule_rounded);
      case 'VALIDATION_ERROR':
        setState(() => _error = e);
        showToast(context, e.userMessage, icon: Icons.error_outline_rounded);
      default:
        showError(context, e);
    }
  }

  String? _fe(String field) => _error?.fieldError(field);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          ScreenHeader(tr('Get quotes')),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Text(tr('Tell partners about your shoot'), style: Txt.display),
                const SizedBox(height: 6),
                Text(tr('Each one replies with a quotation made for you. Compare them, then book the one you like.'), style: Txt.bodyMuted),
                const SizedBox(height: 22),
                _label(tr('Partners'), '${_partners.length}/$maxEnquiryPartners'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final v in _partners)
                    InputChip(
                      avatar: Avatar(url: v.avatar.isEmpty ? null : v.avatar, name: v.name, size: 24),
                      label: Text(v.name),
                      onDeleted: () => setState(() => _partners.remove(v)),
                    ),
                  if (_partners.length < maxEnquiryPartners)
                    ActionChip(avatar: const Icon(Icons.add_rounded, size: 18), label: Text(tr('Add partners')), onPressed: _addPartners),
                ]),
                if (_fe('partner_ids') != null) _err(_fe('partner_ids')!),
                const SizedBox(height: 22),
                _label(tr('Kind of shoot')),
                TextField(
                  controller: _shootType,
                  maxLength: 80,
                  onChanged: (_) => setState(() {}),
                  style: Txt.body,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(counterText: '', hintText: tr('Wedding, birthday, product shoot…'), errorText: _fe('shoot_type')),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _shootTypes.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => ChoiceChip(
                      label: Text(tr(_shootTypes[i])),
                      showCheckmark: false,
                      selected: _shootType.text.trim() == _shootTypes[i],
                      onSelected: (_) => setState(() => _shootType.text = _shootTypes[i]),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _label(tr('Dates'), '${_dates.length}/10'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final d in _dates) InputChip(label: Text(dateLabel(d)), onDeleted: () => setState(() => _dates.remove(d))),
                  if (_dates.length < 10)
                    ActionChip(avatar: const Icon(Icons.event_rounded, size: 18), label: Text(tr('Add date')), onPressed: _addDate),
                ]),
                if (_fe('dates') != null) _err(_fe('dates')!),
                if (_anyStudio) ...[
                  const SizedBox(height: 22),
                  _label(tr('Studio time (optional)')),
                  Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<int?>(
                        initialValue: _startHour,
                        decoration: InputDecoration(hintText: tr('Start')),
                        items: [
                          DropdownMenuItem(value: null, child: Text(tr('Any time'))),
                          for (var h = 6; h <= 22; h++) DropdownMenuItem(value: h, child: Text(hourLabel(h))),
                        ],
                        onChanged: (v) => setState(() => _startHour = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<int?>(
                        initialValue: _hours,
                        decoration: InputDecoration(hintText: tr('Hours')),
                        items: [
                          DropdownMenuItem(value: null, child: Text(tr('Not sure'))),
                          for (var h = 1; h <= 12; h++) DropdownMenuItem(value: h, child: Text(tr('{0} hr{1}', [h, h == 1 ? '' : 's']))),
                        ],
                        onChanged: (v) => setState(() => _hours = v),
                      ),
                    ),
                  ]),
                ],
                const SizedBox(height: 22),
                _label(tr('Where (optional)')),
                TextField(
                  controller: _location,
                  maxLength: 300,
                  style: Txt.body,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    counterText: '',
                    prefixIcon: Icon(Icons.location_on_outlined, color: AppColors.accent),
                    hintText: tr('Venue or address'),
                    errorText: _fe('location'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _area,
                      maxLength: 80,
                      style: Txt.body,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(counterText: '', hintText: tr('Area'), errorText: _fe('area')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _guests,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                      style: Txt.body,
                      decoration: InputDecoration(hintText: tr('Guests'), errorText: _fe('guests')),
                    ),
                  ),
                ]),
                const SizedBox(height: 22),
                _label(tr('Budget (optional)')),
                Row(children: [
                  Expanded(child: _moneyField(_budgetMin, tr('Min'), _fe('budget_min'))),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('–', style: Txt.bodyMuted)),
                  Expanded(child: _moneyField(_budgetMax, tr('Max'), _fe('budget_max'))),
                ]),
                const SizedBox(height: 22),
                _label(tr('Details'), '${_details.text.trim().length}/2000'),
                TextField(
                  controller: _details,
                  minLines: 4,
                  maxLines: 8,
                  maxLength: 2000,
                  onChanged: (_) => setState(() {}),
                  style: Txt.body,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: tr('Functions and timings, style (candid, traditional), what you need delivered…'),
                    errorText: _fe('details'),
                  ),
                ),
                const SizedBox(height: 22),
                _label(tr('Reference photos (optional)'), '${_photos.length}/10'),
                SizedBox(
                  height: 84,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final p in _photos) ...[_photoTile(p), const SizedBox(width: 8)],
                    if (_photos.length < 10)
                      Pressable(
                        onTap: _addPhotos,
                        child: Container(
                          width: 84,
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Icon(Icons.add_photo_alternate_outlined, color: AppColors.muted),
                        ),
                      ),
                  ]),
                ),
                if (_fe('reference_images') != null) _err(_fe('reference_images')!),
              ],
            ),
          ),
          BottomBar(children: [
            GradientButton(
              label: _partners.length > 1 ? tr('Send to {0} partners', [_partners.length]) : tr('Send request'),
              icon: Icons.send_rounded,
              loading: _sending,
              onTap: _problem == null ? _send : () => showToast(context, _problem!, icon: Icons.info_outline_rounded),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _label(String text, [String? trailing]) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(text, style: Txt.h3)),
          if (trailing != null) Text(trailing, style: Txt.small),
        ]),
      );

  Widget _err(String msg) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(msg, style: Txt.small.copyWith(color: AppColors.danger)),
      );

  Widget _moneyField(TextEditingController c, String hint, String? error) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
        onChanged: (_) => setState(() {}),
        style: Txt.body,
        decoration: InputDecoration(prefixText: '₹ ', hintText: hint, errorText: error),
      );

  Widget _photoTile(_PhotoSlot p) => Stack(children: [
        ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(p.file, width: 84, height: 84, fit: BoxFit.cover)),
        if (p.url == null)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(12)),
              child: Center(
                child: p.failed
                    ? IconButton(icon: const Icon(Icons.refresh_rounded, color: Colors.white), onPressed: () => _upload(p))
                    : const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
              ),
            ),
          ),
        Positioned(
          top: 2,
          right: 2,
          child: GestureDetector(
            onTap: () => setState(() => _photos.remove(p)),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
              child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
            ),
          ),
        ),
      ]);
}

/// Saved partners and everyone listed, up to [maxEnquiryPartners] picked.
class _PartnerPicker extends StatefulWidget {
  final List<Vendor> selected;
  const _PartnerPicker({required this.selected});

  @override
  State<_PartnerPicker> createState() => _PartnerPickerState();
}

class _PartnerPickerState extends State<_PartnerPicker> {
  late final List<Vendor> _picked = List.of(widget.selected);
  String _q = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadVendors();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final seen = <String>{};
    final saved = [for (final v in state.favouriteVendors) if (seen.add(v.id)) v];
    final others = [for (final v in state.vendors) if (seen.add(v.id)) v];
    bool match(Vendor v) => _q.isEmpty || '${v.name} ${v.area} ${v.typeLabel}'.toLowerCase().contains(_q.toLowerCase());
    final list = [
      if (saved.any(match)) (tr('Saved'), saved.where(match).toList()),
      if (others.any(match)) (tr('All partners'), others.where(match).toList()),
    ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      // A Material, so the rows can draw their tap effect on it.
      builder: (_, scroll) => Material(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(tr('Ask up to {0} partners', [maxEnquiryPartners]), style: Txt.h1)),
                Text('${_picked.length}/$maxEnquiryPartners', style: Txt.small),
              ]),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) => setState(() => _q = v.trim()),
                style: Txt.body,
                decoration: InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: tr('Search by name or area')),
              ),
            ]),
          ),
          Expanded(
            child: list.isEmpty && state.loadingVendors
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : list.isEmpty
                ? EmptyState(icon: Icons.search_off_rounded, title: tr('No partners found'), subtitle: tr('Try another name, or save partners you like.'))
                : ListView(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    children: [
                      for (final (title, vs) in list) ...[
                        Padding(padding: const EdgeInsets.fromLTRB(8, 12, 8, 4), child: Text(title.toUpperCase(), style: Txt.tiny)),
                        for (final v in vs) _row(v),
                      ],
                    ],
                  ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + MediaQuery.of(context).padding.bottom),
            child: GradientButton(label: tr('Done'), onTap: () => Navigator.pop(context, _picked)),
          ),
        ]),
      ),
    );
  }

  Widget _row(Vendor v) {
    final on = _picked.any((x) => x.id == v.id);
    final full = _picked.length >= maxEnquiryPartners;
    return CheckboxListTile(
      value: on,
      onChanged: !on && full
          ? null
          : (x) => setState(() => x == true ? _picked.add(v) : _picked.removeWhere((p) => p.id == v.id)),
      activeColor: AppColors.primary,
      checkColor: AppColors.onPrimary,
      controlAffinity: ListTileControlAffinity.trailing,
      secondary: Avatar(url: v.avatar.isEmpty ? null : v.avatar, name: v.name, size: 40),
      title: Text(v.name, style: Txt.h3),
      subtitle: Text([v.typeLabel, if (v.area.isNotEmpty) v.area, if (!v.isNew) '★ ${v.rating}'].join(' · '), style: Txt.small),
    );
  }
}

/// After sending: what happens next.
class _SentScreen extends StatelessWidget {
  final List<Vendor> partners;
  final List<Enquiry> enquiries;
  const _SentScreen({required this.partners, required this.enquiries});

  @override
  Widget build(BuildContext context) {
    final n = partners.length;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 60, 24, 24),
          child: Column(children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.text),
              child: const Icon(Icons.mark_email_read_rounded, color: Color(0xFFE9C46A), size: 34),
            ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
            const SizedBox(height: 24),
            Text(tr('Request sent'), style: Txt.h1).animate().fadeIn(delay: 200.ms),
            const SizedBox(height: 8),
            Text(
              n == 1
                  ? tr('{0} will reply with a quotation. We\'ll let you know when it arrives.', [partners.first.name])
                  : tr('We sent it to {0} partners. Each will reply with a quotation, and you can compare them side by side.', [n]),
              textAlign: TextAlign.center,
              style: Txt.bodyMuted,
            ).animate().fadeIn(delay: 300.ms),
            const SizedBox(height: 24),
            Card2(
              child: Column(children: [
                for (final (i, v) in partners.indexed) ...[
                  if (i > 0) Divider(height: 18, color: AppColors.border),
                  Row(children: [
                    Avatar(url: v.avatar.isEmpty ? null : v.avatar, name: v.name, size: 34),
                    const SizedBox(width: 10),
                    Expanded(child: Text(v.name, style: Txt.h3)),
                    Pill(tr('Waiting for quote'), AppColors.secondary),
                  ]),
                ],
              ]),
            ).animate().fadeIn(delay: 400.ms),
            const Spacer(),
            GradientButton(
              label: tr('See my requests'),
              onTap: () => Navigator.of(context).pushReplacement(fadeRoute(const MyEnquiriesScreen())),
            ),
            const SizedBox(height: 10),
            OutlineBtn(label: tr('Done'), onTap: () => Navigator.of(context).pop()),
          ]),
        ),
      ),
    );
  }
}
