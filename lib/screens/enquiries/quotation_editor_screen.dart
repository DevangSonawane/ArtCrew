import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/enquiries.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'enquiry_widgets.dart';

/// Partner: write a quotation for an enquiry (POST /quotations), or revise /
/// renew one (PATCH /quotations/{id}, changes only). Pops with the saved one.
class QuotationEditorScreen extends StatefulWidget {
  final Enquiry? enquiry;
  final Quotation? quotation;
  const QuotationEditorScreen({super.key, this.enquiry, this.quotation}) : assert(enquiry != null || quotation != null);

  @override
  State<QuotationEditorScreen> createState() => _QuotationEditorScreenState();
}

class _Line {
  final name = TextEditingController();
  final description = TextEditingController();
  final quantity = TextEditingController(text: '1');
  final price = TextEditingController();

  _Line([QuoteItem? i]) {
    if (i == null) return;
    name.text = i.name;
    description.text = i.description ?? '';
    quantity.text = '${i.quantity}';
    price.text = i.unitPrice == 0 ? '' : '${i.unitPrice}';
  }

  int get qty => int.tryParse(quantity.text) ?? 1;
  int get unit => int.tryParse(price.text) ?? 0;
  bool get blank => name.text.trim().isEmpty && price.text.trim().isEmpty;

  QuoteItem get item => QuoteItem(
        name: name.text.trim(),
        description: description.text.trim().isEmpty ? null : description.text.trim(),
        quantity: qty < 1 ? 1 : qty,
        unitPrice: unit,
      );

  void dispose() {
    for (final c in [name, description, quantity, price]) {
      c.dispose();
    }
  }
}

class _QuotationEditorScreenState extends State<QuotationEditorScreen> {
  Quotation? get _was => widget.quotation;
  bool get _editing => _was != null;

  final _title = TextEditingController();
  final _discount = TextEditingController();
  final _terms = TextEditingController();
  final _lines = <_Line>[];
  final _dates = <DateTime>[];
  int _advance = 30;
  late DateTime _validUntil;
  bool _fullDay = false;
  int? _startHour;
  int? _hours;
  bool _saving = false;
  ApiException? _error;

  DateTime get _today => dayOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    final q = _was;
    final e = widget.enquiry;
    if (q != null) {
      _title.text = q.title;
      _discount.text = q.discount == 0 ? '' : '${q.discount}';
      _terms.text = q.terms;
      _lines.addAll(q.items.map(_Line.new));
      _dates.addAll(q.dates);
      _advance = q.advancePercent.clamp(10, 100);
      // An expired quotation is renewed with a new date.
      final v = q.validUntil;
      _validUntil = v == null || v.isBefore(_today) ? _today.add(const Duration(days: 7)) : v;
      _startHour = q.startHour;
      _hours = q.hours;
      _fullDay = !q.isHourly;
    } else {
      _title.text = e!.shootType.isEmpty ? '' : e.shootType;
      _dates.addAll(e.dates.where((d) => !d.isBefore(_today)));
      _validUntil = _today.add(const Duration(days: 7));
      _startHour = e.startHour;
      _hours = e.hours;
      _fullDay = e.startHour == null || e.hours == null;
    }
    if (_lines.isEmpty) _lines.add(_Line());
  }

  @override
  void dispose() {
    for (final c in [_title, _discount, _terms]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  QuotationDraft _draft(bool studio) => QuotationDraft(
        title: _title.text,
        items: [for (final l in _lines) if (!l.blank) l.item],
        discount: int.tryParse(_discount.text) ?? 0,
        advancePercent: _advance,
        validUntil: _validUntil,
        terms: _terms.text,
        dates: _dates,
        fullDay: studio && _fullDay,
        startHour: studio && !_fullDay ? _startHour : null,
        hours: studio && !_fullDay ? _hours : null,
      );

  String? _problem(QuotationDraft d, bool studio) {
    final filled = _lines.where((l) => !l.blank).toList();
    if (filled.isEmpty) return tr('Add at least one line');
    if (filled.any((l) => l.name.text.trim().isEmpty)) return tr('Every line needs a name');
    if (filled.any((l) => l.unit <= 0)) return tr('Every line needs a price');
    if (filled.length > 30) return tr('Up to 30 lines');
    if (d.discount >= d.subtotal) return tr('The discount must be less than the subtotal');
    if (_dates.isEmpty) return tr('Add at least one date');
    if (studio && !_fullDay && (_startHour == null || _hours == null)) return tr('Pick a start time and hours, or full day');
    return null;
  }

  Future<void> _pickValidUntil() async {
    final d = await showDatePicker(
      context: context,
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 60)),
      initialDate: _validUntil.isAfter(_today.add(const Duration(days: 60))) ? _today : _validUntil,
      helpText: tr('Valid till'),
    );
    if (d != null && mounted) setState(() => _validUntil = dayOnly(d));
  }

  Future<void> _addDate() async {
    final d = await showDatePicker(
      context: context,
      firstDate: _today,
      lastDate: DateTime(_today.year + 2, _today.month, _today.day),
      initialDate: _dates.isEmpty ? _today : _dates.last,
      helpText: tr('Shoot date'),
    );
    if (d == null || !mounted) return;
    setState(() {
      if (!_dates.any((x) => sameDay(x, d))) _dates.add(dayOnly(d));
      _dates.sort();
    });
  }

  Future<void> _save(bool studio) async {
    final d = _draft(studio);
    final problem = _problem(d, studio);
    if (problem != null) return showToast(context, problem, icon: Icons.info_outline_rounded);
    final state = context.read<AppState>();
    Map<String, dynamic>? changes;
    if (_editing) {
      changes = d.toPatchJson(_was!);
      if (changes.isEmpty) return showToast(context, tr('Nothing has changed yet.'), icon: Icons.info_outline_rounded);
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = _editing ? await state.reviseQuotation(_was!, changes!) : await state.createQuotation(widget.enquiry!, d);
      if (!mounted) return;
      showToast(context, _editing ? tr('Quotation updated. The client has been told.') : tr('Quotation sent to the client'));
      Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = switch (e.code) {
        'QUOTATION_EXISTS' => tr('There\'s already an active quotation for this enquiry. Revise that one instead.'),
        'INVALID_STATUS' => _editing ? tr('This quotation can no longer be changed.') : tr('This enquiry is closed or expired.'),
        'NOT_AVAILABLE' || 'SLOT_TAKEN' => tr('One of these dates isn\'t free in your calendar (day off, booked, or outside working hours).'),
        _ => e.userMessage,
      };
      setState(() => _error = e);
      showToast(context, msg, icon: Icons.error_outline_rounded);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _fe(String f) => _error?.fieldError(f);

  /// What the server said about one line. It counts only the filled lines.
  String? _lineError(_Line l) {
    final i = _lines.where((x) => !x.blank).toList().indexOf(l);
    if (i < 0) return null;
    for (final e in _error?.errors ?? const <FieldError>[]) {
      if (e.field.startsWith('items[$i]') || e.field.startsWith('items.$i.')) return e.message;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final v = state.myVendorProfile;
    final studio = v.isStudio;
    final d = _draft(studio);
    final open = v.openHour, close = v.closeHour > v.openHour ? v.closeHour : 24;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          ScreenHeader(_editing ? (_was!.status == QuotationStatus.expired ? tr('Renew quotation') : tr('Revise quotation')) : tr('New quotation')),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                if (widget.enquiry != null) ...[
                  Card2(
                    color: AppColors.surface2,
                    child: Row(children: [
                      Avatar(url: widget.enquiry!.client?.avatar, name: widget.enquiry!.client?.name ?? tr('Client'), size: 36),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(widget.enquiry!.client?.name ?? tr('Client'), style: Txt.h3),
                          Text(
                            [
                              if (widget.enquiry!.shootType.isNotEmpty) tr(widget.enquiry!.shootType),
                              if (budgetLabel(widget.enquiry!.budgetMin, widget.enquiry!.budgetMax) case final b?) tr('Budget {0}', [b]),
                            ].join(' · '),
                            style: Txt.small,
                          ),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 20),
                ],
                _label(tr('Title (optional)')),
                TextField(
                  controller: _title,
                  maxLength: 120,
                  style: Txt.body,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(counterText: '', hintText: studio ? tr('Studio hire for your shoot') : tr('Wedding: Haldi + Wedding + Reception'), errorText: _fe('title')),
                ),
                const SizedBox(height: 22),
                _label(tr('What\'s included'), '${_lines.length}/30'),
                for (final (i, l) in _lines.indexed) _lineEditor(i, l, studio),
                if (_fe('items') != null) _err(_fe('items')!),
                if (_lines.length < 30)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _lines.add(_Line())),
                      icon: Icon(Icons.add_rounded, color: AppColors.text),
                      label: Text(tr('Add a line'), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ),
                const SizedBox(height: 14),
                _label(tr('Discount (optional)')),
                TextField(
                  controller: _discount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
                  onChanged: (_) => setState(() {}),
                  style: Txt.body,
                  decoration: InputDecoration(prefixText: '₹ ', hintText: '0', errorText: _fe('discount')),
                ),
                const SizedBox(height: 22),
                _label(tr('Advance to book'), '$_advance%'),
                Slider(
                  value: _advance.toDouble(),
                  min: 10,
                  max: 100,
                  divisions: 18,
                  activeColor: AppColors.primary,
                  label: '$_advance%',
                  onChanged: (x) => setState(() => _advance = x.round()),
                ),
                Text(tr('Paid on Art Crew when the client books (at least 10%, the Art Crew fee). The rest is paid to you directly.'), style: Txt.small),
                const SizedBox(height: 22),
                _label(tr('Dates'), '${_dates.length}'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final x in _dates) InputChip(label: Text(dateLabel(x)), onDeleted: () => setState(() => _dates.remove(x))),
                  ActionChip(avatar: const Icon(Icons.event_rounded, size: 18), label: Text(tr('Add date')), onPressed: _addDate),
                ]),
                if (_fe('dates') != null) _err(_fe('dates')!),
                const SizedBox(height: 6),
                Text(tr('These must be free in your calendar.'), style: Txt.small),
                if (studio) ...[
                  const SizedBox(height: 22),
                  _label(tr('Studio time')),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _fullDay,
                    activeThumbColor: AppColors.primary,
                    title: Text(tr('Full day'), style: Txt.body),
                    onChanged: (x) => setState(() => _fullDay = x),
                  ),
                  if (!_fullDay)
                    Row(children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _startHour != null && _startHour! >= open && _startHour! < close ? _startHour : null,
                          decoration: InputDecoration(hintText: tr('Start'), errorText: _fe('start_hour')),
                          items: [for (var h = open; h < close; h++) DropdownMenuItem(value: h, child: Text(hourLabel(h)))],
                          onChanged: (x) => setState(() {
                            _startHour = x;
                            if (_hours != null && x != null && x + _hours! > close) _hours = null;
                          }),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _hours != null && (_startHour ?? open) + _hours! <= close ? _hours : null,
                          decoration: InputDecoration(hintText: tr('Hours'), errorText: _fe('hours')),
                          items: [
                            for (var h = 1; h <= close - (_startHour ?? open); h++) DropdownMenuItem(value: h, child: Text(tr('{0} hr{1}', [h, h == 1 ? '' : 's']))),
                          ],
                          onChanged: (x) => setState(() => _hours = x),
                        ),
                      ),
                    ]),
                ],
                const SizedBox(height: 22),
                _label(tr('Valid till')),
                Card2(
                  onTap: _pickValidUntil,
                  child: Row(children: [
                    Icon(Icons.event_available_outlined, size: 20, color: AppColors.accent),
                    const SizedBox(width: 10),
                    Expanded(child: Text(dateLabel(_validUntil), style: Txt.body)),
                    Text(tr('Change'), style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                  ]),
                ),
                if (_fe('valid_until') != null) _err(_fe('valid_until')!),
                const SizedBox(height: 22),
                _label(tr('Terms (optional)')),
                TextField(
                  controller: _terms,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 2000,
                  style: Txt.body,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(counterText: '', hintText: studio ? tr('Includes setup time. Extra hours are charged separately.') : tr('Raw photos within 7 days, edited album within 45 days.'), errorText: _fe('terms')),
                ),
                const SizedBox(height: 22),
                KvSection(title: tr('Summary'), rows: [
                  (tr('Subtotal'), money(d.subtotal)),
                  if (d.discount > 0) (tr('Discount'), '− ${money(d.discount)}'),
                  (tr('Total'), money(d.total < 0 ? 0 : d.total)),
                  (tr('Advance ({0}%)', [_advance]), money(d.total < 0 ? 0 : d.advance)),
                  (tr('Balance to you'), money(d.total < 0 ? 0 : d.total - d.advance)),
                ]),
                const SizedBox(height: 6),
                Text(tr('An estimate. Art Crew works out the final figures when you send it.'), style: Txt.small),
              ],
            ),
          ),
          BottomBar(children: [
            GradientButton(
              label: _editing ? tr('Save & notify client') : tr('Send quotation'),
              icon: Icons.send_rounded,
              loading: _saving,
              onTap: () => _save(studio),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _lineEditor(int i, _Line l, bool studio) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Card2(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(children: [
                TextField(
                  controller: l.name,
                  maxLength: 120,
                  onChanged: (_) => setState(() {}),
                  style: Txt.body.copyWith(fontWeight: FontWeight.w600),
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(counterText: '', hintText: studio ? tr('e.g. Studio hire with lights') : tr('e.g. Candid + traditional photography')),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: l.description,
                  maxLength: 300,
                  style: Txt.small.copyWith(color: AppColors.text),
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(counterText: '', hintText: tr('Details (optional)')),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  SizedBox(
                    width: 78,
                    child: TextField(
                      controller: l.quantity,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                      onChanged: (_) => setState(() {}),
                      style: Txt.body,
                      decoration: const InputDecoration(prefixText: '× ', hintText: '1'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: l.price,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
                      onChanged: (_) => setState(() {}),
                      style: Txt.body,
                      decoration: InputDecoration(prefixText: '₹ ', hintText: tr('Price each')),
                    ),
                  ),
                ]),
                if (l.qty > 1 && l.unit > 0)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(padding: const EdgeInsets.only(top: 6), child: Text('= ${money(l.qty * l.unit)}', style: Txt.small)),
                  ),
                if (_lineError(l) case final e?)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(e, style: Txt.small.copyWith(color: AppColors.danger))),
                  ),
              ]),
            ),
            IconButton(
              tooltip: tr('Remove line'),
              icon: Icon(Icons.close_rounded, size: 20, color: AppColors.muted),
              onPressed: _lines.length == 1
                  ? null
                  : () => setState(() {
                        _lines.removeAt(i).dispose();
                      }),
            ),
          ]),
        ),
      );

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
}
