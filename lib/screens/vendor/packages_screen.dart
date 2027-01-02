import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart' show ApiException;
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../../widgets/package_widgets.dart';
import '../../widgets/catalogue_widgets.dart';
import '../auth/creator_signup_screen.dart';
import 'main_package_screens.dart';

/// Vendor-side: base rates + the add-ons (lighting, props, extra wallpaper…)
/// that clients can pick while booking.
class PackagesScreen extends StatefulWidget {
  const PackagesScreen({super.key});

  @override
  State<PackagesScreen> createState() => _PackagesScreenState();
}

class _PackagesScreenState extends State<PackagesScreen> {
  @override
  void initState() {
    super.initState();
    context.read<AppState>().loadCategories();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final v = state.myVendorProfile;
    final all = state.myCatalogue;
    final packages = all.loosePackages;
    // A main package's own add-ons are on its screen.
    final addOns = [for (final a in all.addOns) if (a.isGeneral || packages.any((p) => p.id == a.packageId)) a];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
            child: Row(children: [
              const BackBtn(),
              const SizedBox(width: 4),
              Expanded(child: Text(tr('Packages & add-ons'), style: Txt.h3)),
            ]),
          ),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
              children: [
                Text(v.isStudio ? tr('BASE RATES') : tr('BASE RATE'), style: Txt.tiny),
                const SizedBox(height: 8),
                if (v.isStudio)
                  Row(children: [
                    Expanded(child: _RateCard(tr('Hourly'), money(v.hourlyRate), Icons.schedule_rounded)),
                    const SizedBox(width: 10),
                    Expanded(child: _RateCard(tr('Full day'), money(v.dayRate), Icons.wb_sunny_rounded)),
                  ]).animate().fadeIn(duration: 300.ms)
                else
                  _RateCard(tr('Full day'), money(v.dayRate), Icons.wb_sunny_rounded).animate().fadeIn(duration: 300.ms),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(fadeRoute(const CreatorSignupScreen(startAt: 'pricing'))),
                    child: Text(tr('Edit rates'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
                  ),
                ),
                if (!v.isStudio) ...[
                  const SizedBox(height: 24),
                  Row(children: [
                    Expanded(child: Text(tr('MAIN PACKAGES'), style: Txt.tiny)),
                    Text('${all.groups.length}', style: Txt.small),
                  ]),
                  const SizedBox(height: 4),
                  Text(tr('Like a price list: Maternity Shoots, with Classic and Signature inside.'), style: Txt.small),
                  const SizedBox(height: 10),
                  for (final (i, g) in all.groups.indexed)
                    Padding(
                      key: ValueKey(g.id),
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GroupCard(
                        g,
                        catalogue: all,
                        fallbackCover: v.cover,
                        onTap: () => Navigator.of(context).push(fadeRoute(MainPackageScreen(groupId: g.id))),
                        trailing: MainPackageMenu(g, first: i == 0, last: i == all.groups.length - 1),
                      ),
                    ),
                  if (all.groups.length < PackageGroup.maxGroups)
                    OutlineBtn(
                      label: tr('Create a main package'),
                      icon: Icons.add_rounded,
                      onTap: () async {
                        final g = await Navigator.of(context).push<PackageGroup>(fadeRoute(const MainPackageFormScreen()));
                        if (g != null && context.mounted) await Navigator.of(context).push(fadeRoute(MainPackageScreen(groupId: g.id)));
                      },
                    ),
                  const SizedBox(height: 24),
                  Row(children: [
                    Expanded(child: Text(all.groups.isEmpty ? tr('PACKAGES') : tr('OTHER PACKAGES'), style: Txt.tiny)),
                    Text('${packages.length}', style: Txt.small),
                  ]),
                  const SizedBox(height: 4),
                  Text(tr('Occasion bundles clients book by date — reels, posts, photos and extras.'), style: Txt.small),
                  const SizedBox(height: 10),
                  for (final p in packages)
                    Padding(
                      key: ValueKey(p.id),
                      padding: const EdgeInsets.only(bottom: 10),
                      child: MyPackageCard(p),
                    ),
                  OutlineBtn(label: tr('Create a package'), icon: Icons.add_rounded, onTap: () => editPackage(context)),
                ],
                const SizedBox(height: 24),
                Row(children: [
                  Expanded(child: Text(tr('ADD-ONS'), style: Txt.tiny)),
                  Text('${addOns.length}', style: Txt.small),
                ]),
                const SizedBox(height: 4),
                Text(tr('Clients pick these in the booking details step. Charged once per booking.'), style: Txt.small),
                const SizedBox(height: 10),
                if (addOns.isEmpty)
                  Card2(
                    child: Row(children: [
                      Icon(Icons.inventory_2_outlined, color: AppColors.muted),
                      const SizedBox(width: 12),
                      Expanded(child: Text(tr('No add-ons yet. Add lighting, props or extra wallpaper to earn more per booking.'), style: Txt.bodyMuted)),
                    ]),
                  )
                else
                  for (final (i, a) in addOns.indexed)
                    Padding(
                      key: ValueKey(a.id),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AddOnRow(a).animate().fadeIn(delay: (40 * i).ms).slideX(begin: 0.05),
                    ),
                const SizedBox(height: 8),
                OutlineBtn(
                  label: tr('Add an add-on'),
                  icon: Icons.add_rounded,
                  onTap: () => showAddOnEditor(context),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _RateCard extends StatelessWidget {
  final String label, value;
  final IconData icon;
  const _RateCard(this.label, this.value, this.icon);

  @override
  Widget build(BuildContext context) {
    return Card2(
      child: Row(children: [
        Icon(icon, size: 20, color: AppColors.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Txt.small),
            Text(value, style: Txt.h3),
          ]),
        ),
      ]),
    );
  }
}

/// Opens the editor with this partner's main packages and categories, then saves.
Future<void> editPackage(BuildContext context, {Package? existing, PackageGroup? group}) async {
  final s = context.read<AppState>();
  final p = await showPackageEditor(
    context,
    existing: existing,
    group: group,
    groups: s.myGroups,
    categories: categoryChoices(s),
  );
  if (p == null || !context.mounted) return;
  await runAction(context, () => s.savePackage(p), done: existing == null ? tr('{0} saved', [p.name]) : tr('{0} updated', [p.name]));
}

/// (slug, name) of the categories this kind of partner can use.
List<(String, String)> categoryChoices(AppState s) => [
      for (final c in s.categories)
        if (c.partnerTypes.isEmpty || c.partnerTypes.contains(s.partnerType)) (c.slug, c.nameIn(s.lang)),
    ];

/// A partner's own package, with edit and remove.
class MyPackageCard extends StatelessWidget {
  final Package p;
  const MyPackageCard(this.p, {super.key});

  @override
  Widget build(BuildContext context) => PackageCard(
        p,
        trailing: PopupMenuButton<String>(
          icon: Icon(Icons.more_vert_rounded, size: 20, color: AppColors.muted),
          onSelected: (k) => k == 'edit'
              ? editPackage(context, existing: p)
              : runAction(context, () => context.read<AppState>().removePackage(p.id),
                  done: tr('{0} removed', [p.name]), icon: Icons.delete_outline_rounded),
          itemBuilder: (_) => [
            PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
            PopupMenuItem(value: 'delete', child: Text(tr('Remove'))),
          ],
        ),
      );
}

class AddOnRow extends StatelessWidget {
  final AddOn a;
  const AddOnRow(this.a, {super.key});

  @override
  Widget build(BuildContext context) {
    final only = a.packageId == null ? null : context.watch<AppState>().myPackages.where((p) => p.id == a.packageId).firstOrNull;
    return Card2(
      onTap: () => showAddOnEditor(context, existing: a),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
          child: Icon(a.icon, size: 20, color: AppColors.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.name, style: Txt.h3),
            Text([a.kindName, if (only != null) tr('Only {0}', [only.name]), if (a.description.isNotEmpty) a.description].join(' · '),
                style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const SizedBox(width: 8),
        Text(money(a.price), style: Txt.h3),
        IconButton(
          tooltip: tr('Remove'),
          icon: Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.muted),
          onPressed: () => runAction(context, () => context.read<AppState>().removeAddOn(a.id),
              done: tr('{0} removed', [a.name]), icon: Icons.delete_outline_rounded),
        ),
      ]),
    );
  }
}

/// Bottom sheet to create or edit an add-on. Saves to the signed-in creator unless [onSave] is given.
/// A new one starts out belonging to main package [groupId], if given.
Future<void> showAddOnEditor(BuildContext context, {AddOn? existing, String? groupId, ValueChanged<AddOn>? onSave}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AddOnEditor(existing: existing, groupId: groupId, onSave: onSave),
  );
}

class _AddOnEditor extends StatefulWidget {
  final AddOn? existing;
  final String? groupId;
  final ValueChanged<AddOn>? onSave;
  const _AddOnEditor({this.existing, this.groupId, this.onSave});

  @override
  State<_AddOnEditor> createState() => _AddOnEditorState();
}

class _AddOnEditorState extends State<_AddOnEditor> {
  late AddOnKind _kind = widget.existing?.kind ?? AddOnKind.lighting;
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _desc = TextEditingController(text: widget.existing?.description ?? '');
  late final _price = TextEditingController(text: widget.existing == null ? '' : '${widget.existing!.price}');

  static const _suggested = {
    AddOnKind.lighting: 'Lighting charges',
    AddOnKind.props: 'Props charges',
    AddOnKind.wallpaper: 'Extra wallpaper',
    AddOnKind.makeup: 'Hair & makeup',
    AddOnKind.reel: 'Extra reel',
    AddOnKind.album: 'Photo album',
    AddOnKind.travel: 'Travel charges',
    AddOnKind.delivery: 'Express delivery',
    AddOnKind.other: '',
  };

  /// Which packages it's for; neither means every package.
  late ({String? group, String? package}) _scope;

  @override
  void initState() {
    super.initState();
    if (widget.existing == null) _name.text = _suggested[_kind]!;
    final s = context.read<AppState>();
    final group = widget.existing == null ? widget.groupId : widget.existing!.groupId;
    _scope = (
      group: s.myGroups.any((g) => g.id == group) ? group : null,
      package: s.myPackages.any((p) => p.id == widget.existing?.packageId) ? widget.existing!.packageId : null,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _price.dispose();
    super.dispose();
  }

  int? get _priceValue => int.tryParse(_price.text.trim());
  bool get _valid => _name.text.trim().isNotEmpty && (_priceValue ?? 0) > 0;

  void _pickKind(AddOnKind k) => setState(() {
        // Swap the suggested name only if the vendor hasn't typed their own.
        if (_name.text.trim().isEmpty || _suggested.values.contains(_name.text.trim())) {
          _name.text = _suggested[k]!;
        }
        _kind = k;
      });

  bool _busy = false;

  /// Shown inside the sheet: a toast would be hidden behind it.
  String? _error;

  Future<void> _save() async {
    final a = AddOn(
      id: widget.existing?.id ?? 'a${DateTime.now().millisecondsSinceEpoch}',
      name: _name.text.trim(),
      description: _desc.text.trim(),
      price: _priceValue!,
      kind: _kind,
      groupId: _scope.group,
      packageId: _scope.package,
    );
    if (widget.onSave != null) {
      widget.onSave!(a);
      Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().saveAddOn(a);
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, widget.existing == null ? tr('{0} added', [a.name]) : tr('{0} updated', [a.name]));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException ? e.userMessage : tr('Something went wrong. Please try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = context.read<AppState>().myCatalogue;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        child: Flexible(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.existing == null ? tr('New add-on') : tr('Edit add-on'), style: Txt.h2),
          const SizedBox(height: 16),
          Text(tr('Type'), style: Txt.h3),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in AddOnKind.values)
              Pressable(
                onTap: () => _pickKind(k),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    gradient: _kind == k ? AppColors.gradient : null,
                    color: _kind == k ? null : AppColors.surface2,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(AddOn.kindIcon(k), size: 15, color: _kind == k ? AppColors.onPrimary : AppColors.accent),
                    const SizedBox(width: 6),
                    Text(AddOn.kindLabel(k),
                        style: Txt.small.copyWith(color: _kind == k ? AppColors.onPrimary : AppColors.text, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 18),
          TextField(
            controller: _name,
            onChanged: (_) => setState(() {}),
            style: Txt.body,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('Name, e.g. Extra wallpaper')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _desc,
            style: Txt.body,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('Short description (optional)')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _price,
            onChanged: (_) => setState(() {}),
            style: Txt.body,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            decoration: InputDecoration(
              hintText: tr('Price per booking'),
              prefixIcon: Padding(
                padding: EdgeInsets.only(left: 14, right: 6),
                child: Text('₹', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              prefixIconConstraints: BoxConstraints(minWidth: 0, minHeight: 0),
            ),
          ),
          if (mine.groups.isNotEmpty || mine.packages.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(tr('Offer it with'), style: Txt.h3),
            const SizedBox(height: 10),
            DropdownButtonFormField<({String? group, String? package})>(
              initialValue: _scope,
              isExpanded: true,
              style: Txt.body,
              dropdownColor: AppColors.surface,
              items: [
                DropdownMenuItem(value: (group: null, package: null), child: Text(tr('Every package'))),
                for (final g in mine.groups)
                  DropdownMenuItem(
                    value: (group: g.id, package: null),
                    child: Text(tr('All of {0}', [g.name]), overflow: TextOverflow.ellipsis),
                  ),
                for (final p in mine.packages)
                  DropdownMenuItem(
                    value: (group: null, package: p.id),
                    child: Text(tr('Only {0}', [p.name]), overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _scope = v ?? _scope),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: Txt.small.copyWith(color: AppColors.danger)),
          ],
          const SizedBox(height: 20),
          GradientButton(
            label: widget.existing == null ? tr('Add to my packages') : tr('Save changes'),
            icon: Icons.check_rounded,
            loading: _busy,
            onTap: _valid && !_busy ? _save : null,
          ),
        ]))),
      ),
    );
  }
}
