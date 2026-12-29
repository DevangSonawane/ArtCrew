import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/mock_data.dart';
import '../data/models.dart';
import 'common.dart';

/// A photographer's package: occasion, price, countable deliverables
/// (reels, posts, photos), what's included, and any free bonus.
class PackageCard extends StatefulWidget {
  final Package p;
  final bool selected;
  final VoidCallback? onTap;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Secondary action shown beside the main one, e.g. "Enquire".
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final Widget? trailing;
  final bool startExpanded;

  /// Keep event details out of dense pickers; they appear after the package is chosen.
  final bool showParts;

  /// Render inside a parent package panel without creating another card layer.
  final bool flat;

  /// Tap the package header to reveal its deliverables and services.
  final bool collapsible;

  const PackageCard(
    this.p, {
    super.key,
    this.selected = false,
    this.onTap,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.trailing,
    this.startExpanded = false,
    this.showParts = true,
    this.flat = false,
    this.collapsible = false,
  });

  @override
  State<PackageCard> createState() => _PackageCardState();
}

class _PackageCardState extends State<PackageCard> {
  late bool _open = widget.startExpanded;
  static const _preview = 3;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final sel = widget.selected;
    final lines = _open ? p.inclusions : p.inclusions.take(_preview).toList();
    final hidden = p.inclusions.length - _preview + p.bonuses.length;
    final showDetails = !widget.collapsible || _open;

    final body = AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: widget.flat ? EdgeInsets.zero : const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: widget.flat
              ? Colors.transparent
              : (sel ? AppColors.accentSoft : AppColors.surface),
          borderRadius: BorderRadius.circular(16),
          border: widget.flat
              ? null
              : Border.all(
                  color: sel ? AppColors.accent : AppColors.border,
                  width: sel ? 1.6 : 1,
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: sel ? AppColors.surface : AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(p.icon, size: 20, color: AppColors.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: Txt.h3.copyWith(fontSize: 15)),
                      const SizedBox(height: 2),
                      Text('${tr(p.occasion)} · ${tr(p.duration)}', style: Txt.small),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(money(p.price), style: Txt.h3.copyWith(fontSize: 15)),
                    Text(
                      p.hasParts
                          ? tr('total of {0} services', [p.parts.length])
                          : tr('per package'),
                      style: Txt.small.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
                if (widget.trailing != null) widget.trailing!,
                if (widget.onTap != null) ...[
                  const SizedBox(width: 10),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: sel ? AppColors.gradient : null,
                      border: Border.all(
                        color: sel ? Colors.transparent : AppColors.muted,
                        width: 1.5,
                      ),
                    ),
                    child: sel
                        ? Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: AppColors.onPrimary,
                          )
                        : null,
                  ),
                ],
                if (widget.collapsible) ...[
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ],
            ),
            if (showDetails && p.deliverables.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(tr('DELIVERABLES'), style: Txt.tiny),
              const SizedBox(height: 6),
              for (final d in p.deliverables)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 15,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          d.toString(),
                          style: Txt.body.copyWith(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (showDetails && p.hasParts && widget.showParts) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(tr('BOOK INDIVIDUALLY'), style: Txt.tiny),
                  const Spacer(),
                  Text(
                    tr('Total {0}', [money(p.price)]),
                    style: Txt.small.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final (i, e) in p.parts.indexed) ...[
                if (i > 0) Divider(height: 1, color: AppColors.border),
                SubPackageRow(e),
              ],
            ],
            if (showDetails && lines.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(tr('INCLUDED'), style: Txt.tiny),
              const SizedBox(height: 6),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: AppColors.success,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(tr(l), style: Txt.body.copyWith(fontSize: 13)),
                      ),
                    ],
                  ),
                ),
            ],
            if (showDetails &&
                p.bonuses.isNotEmpty &&
                (_open || p.inclusions.length <= _preview)) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: sel ? AppColors.surface : AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.redeem_rounded,
                          size: 15,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          tr('FREE BONUS'),
                          style: Txt.tiny.copyWith(color: AppColors.accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final b in p.bonuses)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '•  $b',
                          style: Txt.small.copyWith(color: AppColors.text),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (showDetails &&
                !_open &&
                hidden > 0 &&
                p.inclusions.length > _preview)
              GestureDetector(
                onTap: () => setState(() => _open = true),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 2),
                  child: Text(
                    tr('Show all ({0} more)', [hidden]),
                    style: Txt.small.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (showDetails && widget.actionLabel != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (widget.secondaryLabel != null) ...[
                    Expanded(
                      flex: 2,
                      child: OutlineBtn(
                        label: widget.secondaryLabel!,
                        icon: Icons.chat_bubble_outline_rounded,
                        height: 44,
                        onTap: widget.onSecondary,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 3,
                    child: GradientButton(
                      label: widget.actionLabel!,
                      height: 44,
                      icon: Icons.arrow_forward_rounded,
                      onTap: widget.onAction,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
    if (widget.collapsible) {
      return Pressable(
        onTap: () => setState(() => _open = !_open),
        scale: 0.99,
        child: body,
      );
    }
    return widget.onTap == null
        ? body
        : Pressable(onTap: widget.onTap, scale: 0.98, child: body);
  }
}

/// One event inside a package: name, duration, deliverables and its own price.
/// With [selected] non-null it becomes a checkbox row for the booking flow.
class SubPackageRow extends StatelessWidget {
  final SubPackage e;
  final bool? selected;
  final VoidCallback? onTap;
  final Widget? trailing;
  const SubPackageRow(
    this.e, {
    super.key,
    this.selected,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selected != null) ...[
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(top: 1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                gradient: selected! ? AppColors.gradient : null,
                border: Border.all(
                  color: selected! ? Colors.transparent : AppColors.muted,
                  width: 1.5,
                ),
              ),
              child: selected!
                  ? Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: AppColors.onPrimary,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: tr(e.name), style: Txt.h3),
                      TextSpan(text: '  ·  ${tr(e.duration)}', style: Txt.small),
                    ],
                  ),
                ),
                if (e.deliverables.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    e.deliverablesLine,
                    style: Txt.small.copyWith(color: AppColors.text),
                  ),
                ],
                if (e.inclusions.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    e.inclusions.map(tr).join(' · '),
                    style: Txt.small.copyWith(fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(money(e.price), style: Txt.h3),
          ?trailing,
        ],
      ),
    );
    return onTap == null
        ? row
        : Pressable(onTap: onTap, scale: 0.99, child: row);
  }
}

// ───────────────────────── Package editor ─────────────────────────

/// [usual] rows plus one for every other deliverable in [counts], so custom
/// ones ("edited photos") can be edited and aren't lost on save.
List<(String, int)> _deliverableRows(List<(String, int)> usual, Map<String, int> counts) => [
  ...usual,
  for (final k in counts.keys)
    if (!usual.any((c) => c.$1 == k)) (k, k.contains('photo') ? 5 : 1),
];

/// Bottom sheet to create or edit a package. Returns the package, or null if dismissed.
Future<Package?> showPackageEditor(BuildContext context, {Package? existing}) {
  return showModalBottomSheet<Package>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _PackageEditor(existing: existing),
  );
}

class _PackageEditor extends StatefulWidget {
  final Package? existing;
  const _PackageEditor({this.existing});

  @override
  State<_PackageEditor> createState() => _PackageEditorState();
}

class _PackageEditorState extends State<_PackageEditor> {
  static const _durations = [
    '1–2 hours',
    '2–3 hours',
    '4 hours',
    'Half day',
    'Full day',
    '2 days',
  ];
  static const _countables = [
    ('reels', 1),
    ('posts', 1),
    ('edited HD photos', 5),
    ('cinematic film', 1),
    ('photo album', 1),
  ];
  static const _suggestedInclusions = [
    'Makeup artist',
    'Celebrations coverage',
    'Props included',
    'Outfits included',
    'Decor coverage',
    'Drone shots',
    'Couple & family photos',
    'Indoor + outdoor setups',
  ];
  static const _templates = [pkgMaternity, pkgNewborn, pkgBirthday, pkgWedding];

  late String _occasion;
  late final TextEditingController _name;
  late final TextEditingController _price;
  late String _duration;
  late Map<String, int> _counts;
  late List<String> _inclusions;
  late List<String> _bonuses;
  late List<SubPackage> _parts;
  final _custom = TextEditingController();
  final _bonus = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load(widget.existing);
  }

  void _load(Package? p) {
    _occasion = p?.occasion ?? 'Birthday';
    _name = TextEditingController(text: p?.name ?? 'Birthday Shoot');
    _price = TextEditingController(text: p == null ? '' : '${p.price}');
    _duration = p?.duration ?? '2–3 hours';
    _counts = {for (final c in _countables) c.$1: 0};
    for (final d in p?.deliverables ?? const <Deliverable>[]) {
      _counts[d.label] = d.count;
    }
    _inclusions = List.of(p?.inclusions ?? const []);
    _bonuses = List.of(p?.bonuses ?? const []);
    _parts = List.of(p?.parts ?? const []);
  }

  void _applyTemplate(Package t) => setState(() {
    _occasion = t.occasion;
    _name.text = t.name;
    _price.text = '${t.price}';
    _duration = t.duration;
    _counts = {for (final c in _countables) c.$1: 0};
    for (final d in t.deliverables) {
      _counts[d.label] = d.count;
    }
    _inclusions = List.of(t.inclusions);
    _bonuses = List.of(t.bonuses);
    _parts = List.of(t.parts);
  });

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _custom.dispose();
    _bonus.dispose();
    super.dispose();
  }

  /// The usual deliverables, then any others this package already has.
  List<(String, int)> get _rows => _deliverableRows(_countables, _counts);

  int? get _priceValue => int.tryParse(_price.text.trim());
  int get _partsSum => _parts.fold(0, (s, e) => s + e.price);

  /// With services, the package price is always their total.
  int? get _effectivePrice => _parts.isNotEmpty ? _partsSum : _priceValue;
  bool get _valid => _name.text.trim().isNotEmpty && (_effectivePrice ?? 0) > 0;

  void _pickOccasion(String o) => setState(() {
    final suggested = '$_occasion Shoot';
    if (_name.text.trim().isEmpty || _name.text.trim() == suggested) {
      _name.text = '$o Shoot';
    }
    _occasion = o;
  });

  void _addCustom(TextEditingController c, List<String> into) {
    final t = c.text.trim();
    if (t.isEmpty || into.contains(t)) return;
    setState(() => into.add(t));
    c.clear();
  }

  void _save() {
    final p = Package(
      id: widget.existing?.id ?? 'pk${DateTime.now().millisecondsSinceEpoch}',
      name: _name.text.trim(),
      occasion: _occasion,
      price: _effectivePrice!,
      duration: _duration,
      deliverables: [
        for (final c in _rows)
          if ((_counts[c.$1] ?? 0) > 0) Deliverable(_counts[c.$1]!, c.$1),
      ],
      inclusions: List.of(_inclusions),
      bonuses: List.of(_bonuses),
      parts: List.of(_parts),
    );
    Navigator.pop(context, p);
  }

  Widget _chip(String label, bool sel, VoidCallback onTap, {IconData? icon}) =>
      Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            gradient: sel ? AppColors.gradient : null,
            color: sel ? null : AppColors.surface2,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: sel ? AppColors.onPrimary : AppColors.accent,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                tr(label),
                style: Txt.small.copyWith(
                  color: sel ? AppColors.onPrimary : AppColors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );

  Widget _label(String t, [String? hint]) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: Row(
      children: [
        Text(t, style: Txt.h3),
        if (hint != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hint,
              style: Txt.small,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: mq.size.height * 0.92),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null ? tr('New package') : tr('Edit package'),
                      style: Txt.h2,
                    ),
                  ),
                  Text(
                    _effectivePrice == null ? '' : money(_effectivePrice!),
                    style: Txt.h3.copyWith(color: AppColors.accent),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.existing == null) ...[
                      _label(tr('Start from a template')),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _templates.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, i) => _chip(
                            _templates[i].name,
                            false,
                            () => _applyTemplate(_templates[i]),
                            icon: _templates[i].icon,
                          ),
                        ),
                      ),
                    ],
                    _label(tr('Occasion')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final o in Package.occasions)
                          _chip(
                            o,
                            _occasion == o,
                            () => _pickOccasion(o),
                            icon: Package.occasionIcon(o),
                          ),
                      ],
                    ),
                    _label(tr('Name & price')),
                    TextField(
                      controller: _name,
                      onChanged: (_) => setState(() {}),
                      style: Txt.body,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        hintText: tr('e.g. Maternity Shoot'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_parts.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.accentSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.functions_rounded,
                              size: 18,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tr('Package price = total of {0} services', [_parts.length]),
                                style: Txt.small.copyWith(
                                  color: AppColors.text,
                                ),
                              ),
                            ),
                            Text(money(_partsSum), style: Txt.h3),
                          ],
                        ),
                      )
                    else
                      TextField(
                        controller: _price,
                        onChanged: (_) => setState(() {}),
                        style: Txt.body,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(7),
                        ],
                        decoration: InputDecoration(
                          hintText: tr('Package price'),
                          prefixIcon: Padding(
                            padding: EdgeInsets.only(left: 14, right: 6),
                            child: Text(
                              '₹',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          prefixIconConstraints: BoxConstraints(
                            minWidth: 0,
                            minHeight: 0,
                          ),
                        ),
                      ),
                    _label(tr('Shoot duration')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final d in _durations)
                          _chip(
                            d,
                            _duration == d,
                            () => setState(() => _duration = d),
                          ),
                      ],
                    ),
                    _label(tr('Deliverables'), tr('What the client gets')),
                    Card2(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          for (final (i, c) in _rows.indexed) ...[
                            if (i > 0)
                              Divider(height: 1, color: AppColors.border),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tr(c.$1[0].toUpperCase() + c.$1.substring(1)),
                                      style: Txt.body,
                                    ),
                                  ),
                                  CountStepper(
                                    value: _counts[c.$1]!,
                                    step: c.$2,
                                    onChanged: (v) =>
                                        setState(() => _counts[c.$1] = v),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    _label(tr('What\'s included'), tr('Tap or add your own')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in {
                          ..._suggestedInclusions,
                          ..._inclusions,
                        })
                          _chip(
                            s,
                            _inclusions.contains(s),
                            () => setState(
                              () => _inclusions.contains(s)
                                  ? _inclusions.remove(s)
                                  : _inclusions.add(s),
                            ),
                            icon: _inclusions.contains(s)
                                ? Icons.check_rounded
                                : Icons.add_rounded,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _AddLineField(
                      controller: _custom,
                      hint: tr('Add your own, e.g. 3 outfit changes'),
                      onAdd: () => _addCustom(_custom, _inclusions),
                    ),
                    _label(
                      tr('Events / sub-packages'),
                      tr('e.g. Haldi, Mehendi, Reception'),
                    ),
                    if (_parts.isNotEmpty)
                      Card2(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 2,
                        ),
                        child: Column(
                          children: [
                            for (final (i, e) in _parts.indexed) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  color: AppColors.border,
                                ),
                              SubPackageRow(
                                e,
                                onTap: () async {
                                  final edited = await showSubPackageEditor(
                                    context,
                                    existing: e,
                                  );
                                  if (edited != null) {
                                    setState(() => _parts[i] = edited);
                                  }
                                },
                                trailing: GestureDetector(
                                  onTap: () =>
                                      setState(() => _parts.removeAt(i)),
                                  child: Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (_parts.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        tr('{0} = {1}. Clients can untick services and pay only for the rest.', [_parts.map((e) => '${e.name} ${money(e.price)}').join(' + '), money(_partsSum)]),
                        style: Txt.small,
                      ),
                    ],
                    const SizedBox(height: 8),
                    OutlineBtn(
                      label: tr('Add a service'),
                      icon: Icons.add_rounded,
                      height: 44,
                      onTap: () async {
                        final e = await showSubPackageEditor(context);
                        if (e != null) setState(() => _parts.add(e));
                      },
                    ),
                    _label(tr('Free bonus'), tr('Optional')),
                    for (final b in _bonuses)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Icon(
                              Icons.redeem_rounded,
                              size: 16,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                b,
                                style: Txt.body.copyWith(fontSize: 13),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() => _bonuses.remove(b)),
                              child: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    _AddLineField(
                      controller: _bonus,
                      hint: tr('e.g. Framed 16"×24" poster'),
                      onAdd: () => _addCustom(_bonus, _bonuses),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(22, 8, 22, 16 + mq.padding.bottom),
              child: GradientButton(
                label: widget.existing == null ? tr('Add package') : tr('Save package'),
                icon: Icons.check_rounded,
                onTap: _valid ? _save : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddLineField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final VoidCallback onAdd;
  const _AddLineField({
    required this.controller,
    required this.hint,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      style: Txt.body,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => onAdd(),
      decoration: InputDecoration(
        hintText: hint,
        suffixIcon: IconButton(
          tooltip: tr('Add'),
          icon: Icon(Icons.add_circle_rounded, color: AppColors.accent),
          onPressed: onAdd,
        ),
      ),
    );
  }
}

/// Small − value + control.
class CountStepper extends StatelessWidget {
  final int value;
  final int step;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final String Function(int)? format;
  const CountStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.step = 1,
    this.min = 0,
    this.max = 999,
    this.format,
  });

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData i, bool enabled, VoidCallback f) => Pressable(
      onTap: enabled
          ? () {
              HapticFeedback.selectionClick();
              f();
            }
          : null,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: enabled ? AppColors.surface2 : AppColors.surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          i,
          size: 16,
          color: enabled
              ? AppColors.text
              : AppColors.muted.withValues(alpha: 0.4),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn(
          Icons.remove_rounded,
          value > min,
          () => onChanged((value - step).clamp(min, max)),
        ),
        SizedBox(
          width: 54,
          child: Text(
            format?.call(value) ?? '$value',
            textAlign: TextAlign.center,
            style: Txt.h3.copyWith(
              color: value == 0 ? AppColors.muted : AppColors.text,
            ),
          ),
        ),
        btn(
          Icons.add_rounded,
          value < max,
          () => onChanged((value + step).clamp(min, max)),
        ),
      ],
    );
  }
}

// ───────────────────────── Event (sub-package) editor ─────────────────────────

Future<SubPackage?> showSubPackageEditor(
  BuildContext context, {
  SubPackage? existing,
}) {
  return showModalBottomSheet<SubPackage>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SubPackageEditor(existing: existing),
  );
}

class _SubPackageEditor extends StatefulWidget {
  final SubPackage? existing;
  const _SubPackageEditor({this.existing});

  @override
  State<_SubPackageEditor> createState() => _SubPackageEditorState();
}

class _SubPackageEditorState extends State<_SubPackageEditor> {
  static const _names = [
    'Haldi',
    'Mehendi',
    'Sangeet',
    'Wedding',
    'Reception',
    'Engagement',
    'Cocktail',
  ];
  static const _durations = [
    '2 hours',
    '3 hours',
    '4 hours',
    '5 hours',
    'Half day',
    'Full day',
  ];
  static const _countables = [
    ('edited photos', 10),
    ('reels', 1),
    ('cinematic film', 1),
  ];

  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _price = TextEditingController(
    text: widget.existing == null ? '' : '${widget.existing!.price}',
  );
  late String _duration = widget.existing?.duration ?? '3 hours';
  late final Map<String, int> _counts = {
    for (final c in _countables) c.$1: 0,
    for (final d in widget.existing?.deliverables ?? const <Deliverable>[])
      d.label: d.count,
  };
  late final List<String> _inclusions = List.of(
    widget.existing?.inclusions ?? const [],
  );
  final _incl = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _incl.dispose();
    super.dispose();
  }

  int? get _priceValue => int.tryParse(_price.text.trim());
  bool get _valid => _name.text.trim().isNotEmpty && (_priceValue ?? 0) > 0;

  Widget _chip(String label, bool sel, VoidCallback onTap) => Pressable(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: sel ? AppColors.gradient : null,
        color: sel ? null : AppColors.surface2,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        tr(label),
        style: Txt.small.copyWith(
          color: sel ? AppColors.onPrimary : AppColors.text,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: mq.size.height * 0.88),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.existing == null ? tr('New service') : tr('Edit service'),
                      style: Txt.h2,
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final n in _names)
                          _chip(
                            n,
                            _name.text == n,
                            () => setState(() => _name.text = n),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _name,
                      onChanged: (_) => setState(() {}),
                      style: Txt.body,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        hintText: tr('Event name, e.g. Haldi'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _price,
                      onChanged: (_) => setState(() {}),
                      style: Txt.body,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(7),
                      ],
                      decoration: InputDecoration(
                        hintText: tr('Price for this service'),
                        prefixIcon: Padding(
                          padding: EdgeInsets.only(left: 14, right: 6),
                          child: Text(
                            '₹',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        prefixIconConstraints: BoxConstraints(
                          minWidth: 0,
                          minHeight: 0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(tr('Duration'), style: Txt.h3),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final d in _durations)
                          _chip(
                            d,
                            _duration == d,
                            () => setState(() => _duration = d),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(tr('Deliverables'), style: Txt.h3),
                    const SizedBox(height: 6),
                    for (final c in _deliverableRows(_countables, _counts))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr(c.$1[0].toUpperCase() + c.$1.substring(1)),
                                style: Txt.body,
                              ),
                            ),
                            CountStepper(
                              value: _counts[c.$1] ?? 0,
                              step: c.$2,
                              onChanged: (v) =>
                                  setState(() => _counts[c.$1] = v),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text(tr('Included'), style: Txt.h3),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final x in _inclusions)
                          _chip(
                            '${tr(x)}  ✕',
                            true,
                            () => setState(() => _inclusions.remove(x)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _AddLineField(
                      controller: _incl,
                      hint: tr('e.g. Family portraits'),
                      onAdd: () {
                        final t = _incl.text.trim();
                        if (t.isEmpty || _inclusions.contains(t)) return;
                        setState(() => _inclusions.add(t));
                        _incl.clear();
                      },
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(22, 8, 22, 16 + mq.padding.bottom),
              child: GradientButton(
                label: widget.existing == null ? tr('Add service') : tr('Save service'),
                icon: Icons.check_rounded,
                onTap: _valid
                    ? () => Navigator.pop(
                        context,
                        SubPackage(
                          id:
                              widget.existing?.id ??
                              'sp${DateTime.now().millisecondsSinceEpoch}',
                          name: _name.text.trim(),
                          price: _priceValue!,
                          duration: _duration,
                          deliverables: [
                            for (final c in _countables)
                              if ((_counts[c.$1] ?? 0) > 0)
                                Deliverable(_counts[c.$1]!, c.$1),
                            for (final e in _counts.entries)
                              if (!_countables.any((c) => c.$1 == e.key) &&
                                  e.value > 0)
                                Deliverable(e.value, e.key),
                          ],
                          inclusions: List.of(_inclusions),
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
