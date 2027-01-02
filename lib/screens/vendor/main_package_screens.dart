import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/catalogue_widgets.dart';
import '../../widgets/common.dart';
import '../../widgets/package_widgets.dart';
import '../enquiries/enquiry_widgets.dart' show ScreenHeader;
import 'packages_screen.dart';

Future<void> _edit(BuildContext context, PackageGroup g) =>
    Navigator.of(context).push(fadeRoute(MainPackageFormScreen(existing: g)));

/// Edit, reorder, hide or delete a main package.
class MainPackageMenu extends StatelessWidget {
  final PackageGroup g;
  final bool first, last;

  /// After it has been deleted.
  final VoidCallback? onDeleted;
  const MainPackageMenu(this.g, {super.key, this.first = true, this.last = true, this.onDeleted});

  Future<void> _delete(BuildContext context) async {
    final s = context.read<AppState>();
    final ok = await confirmDialog(
      context,
      title: tr('Delete {0}?', [g.name]),
      body: tr('Its packages and add-ons must be moved or removed first.'),
      action: tr('Delete'),
    );
    if (!ok || !context.mounted) return;
    // While it still has something in it, the server says how much.
    if (await runAction(context, () => s.removeGroup(g.id), done: tr('{0} removed', [g.name]), icon: Icons.delete_outline_rounded)) {
      onDeleted?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert_rounded, size: 20, color: AppColors.muted),
      onSelected: (k) => switch (k) {
        'edit' => _edit(context, g),
        'up' => runAction(context, () => s.moveGroup(g.id, -1)),
        'down' => runAction(context, () => s.moveGroup(g.id, 1)),
        'show' => runAction(context, () => s.saveGroup(g.copyWith(active: !g.active)),
            done: g.active ? tr('Hidden from clients') : tr('Clients can see it now')),
        _ => _delete(context),
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
        if (!first) PopupMenuItem(value: 'up', child: Text(tr('Move up'))),
        if (!last) PopupMenuItem(value: 'down', child: Text(tr('Move down'))),
        PopupMenuItem(value: 'show', child: Text(g.active ? tr('Hide from clients') : tr('Show to clients'))),
        PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
      ],
    );
  }
}

/// Partner: one main package with its sub packages and add-ons.
class MainPackageScreen extends StatelessWidget {
  final String groupId;
  const MainPackageScreen({super.key, required this.groupId});

  @override
  Widget build(BuildContext context) {
    final all = context.watch<AppState>().myCatalogue;
    final g = all.groups.where((g) => g.id == groupId).firstOrNull;
    // Deleted while this screen is still animating away.
    if (g == null) return const Scaffold();
    final packages = all.packagesIn(g.id);
    final addOns = [for (final a in all.addOns) if (a.groupId == g.id || packages.any((p) => p.id == a.packageId)) a];
    Widget title(String t, int n) => Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 10),
          child: Row(children: [Expanded(child: Text(t, style: Txt.tiny)), Text('$n', style: Txt.small)]),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          ScreenHeader(g.name, trailing: MainPackageMenu(g, onDeleted: () => Navigator.of(context).pop())),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 60),
              children: [
                if (g.coverUrl != null) ...[
                  NetImg(g.coverUrl!, height: 150, width: double.infinity, radius: BorderRadius.circular(16)),
                  const SizedBox(height: 12),
                ],
                if (!g.active) ...[
                  Text(tr('Hidden from clients'), style: Txt.small.copyWith(color: AppColors.danger)),
                  const SizedBox(height: 6),
                ],
                if (g.description.isNotEmpty) Text(g.description, style: Txt.bodyMuted),
                if (g.bookingAmount != null) ...[
                  const SizedBox(height: 8),
                  Text(tr('Booking amount {0}', [money(g.bookingAmount!)]), style: Txt.h3),
                ],
                title(tr('PACKAGES'), packages.length),
                if (packages.isEmpty) ...[
                  Text(tr('Add what clients choose between, e.g. Classic and Signature. Clients see this once it has one.'), style: Txt.bodyMuted),
                  const SizedBox(height: 10),
                ],
                for (final p in packages)
                  Padding(key: ValueKey(p.id), padding: const EdgeInsets.only(bottom: 10), child: MyPackageCard(p)),
                OutlineBtn(label: tr('Add a package'), icon: Icons.add_rounded, onTap: () => editPackage(context, group: g)),
                title(tr('ADD-ONS'), addOns.length),
                for (final a in addOns)
                  Padding(key: ValueKey(a.id), padding: const EdgeInsets.only(bottom: 8), child: AddOnRow(a)),
                OutlineBtn(
                  label: tr('Add an add-on'),
                  icon: Icons.add_rounded,
                  onTap: () => showAddOnEditor(context, groupId: g.id),
                ),
                title(tr('WHAT\'S INCLUDED'), g.facilities.length),
                if (g.facilities.isNotEmpty) ...[FacilityList(g.facilities), const SizedBox(height: 10)],
                if (g.terms.isNotEmpty) ...[title(tr('TERMS & CONDITIONS'), g.terms.length), TermsList(g.terms), const SizedBox(height: 10)],
                OutlineBtn(label: tr('Edit details & terms'), icon: Icons.edit_outlined, onTap: () => _edit(context, g)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Partner: create or edit a main package. Pops with the saved one.
class MainPackageFormScreen extends StatefulWidget {
  final PackageGroup? existing;
  const MainPackageFormScreen({super.key, this.existing});

  @override
  State<MainPackageFormScreen> createState() => _MainPackageFormScreenState();
}

class _MainPackageFormScreenState extends State<MainPackageFormScreen> {
  late final _old = widget.existing;
  late final _name = TextEditingController(text: _old?.name ?? '');
  late final _description = TextEditingController(text: _old?.description ?? '');
  late final _amount = TextEditingController(text: '${_old?.bookingAmount ?? ''}');
  late String? _category = _old?.category;
  late String? _cover = _old?.coverUrl;
  late bool _active = _old?.active ?? true;
  late final _facilities = [...?_old?.facilities];
  late final _terms = [...?_old?.terms];
  bool _uploading = false, _saving = false;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().loadCategories();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().length >= 2 && !_uploading && !_saving;

  Future<void> _pickCover() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 2400);
    if (x == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final url = await context.read<AppState>().uploadPartnerImage(File(x.path), kind: 'cover');
      if (mounted) setState(() => _cover = url);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final saved = await context.read<AppState>().saveGroup(PackageGroup(
            id: _old?.id ?? '',
            name: _name.text.trim(),
            category: _category,
            description: _description.text.trim(),
            coverUrl: _cover,
            facilities: _facilities,
            terms: _terms,
            bookingAmount: int.tryParse(_amount.text),
            active: _active,
            sortOrder: _old?.sortOrder ?? 0,
          ));
      if (!mounted) return;
      showToast(context, tr('{0} saved', [saved.name]));
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showError(context, e);
    }
  }

  /// Puts [v] at [i] (or at the end), when a sheet was saved.
  void _put<T>(List<T> list, int? i, T? v) {
    if (v == null || !mounted) return;
    setState(() => i == null ? list.add(v) : list[i] = v);
  }

  Future<T?> _sheet<T>(Widget w) =>
      showModalBottomSheet<T>(context: context, isScrollControlled: true, backgroundColor: Colors.transparent, builder: (_) => w);

  Widget _label(String t, [String? hint]) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Row(children: [
          Expanded(child: Text(t, style: Txt.h3)),
          if (hint != null) Text(hint, style: Txt.small),
        ]),
      );

  Widget _row(String title, String sub, VoidCallback onTap, VoidCallback onRemove) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Card2(
          onTap: onTap,
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Txt.body),
                if (sub.isNotEmpty) Text(sub, style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            IconButton(
              tooltip: tr('Remove'),
              icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
              onPressed: onRemove,
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final categories = categoryChoices(context.watch<AppState>());
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(_old == null ? tr('New main package') : tr('Edit main package')),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Pressable(
                  onTap: _uploading ? null : _pickCover,
                  child: Container(
                    height: 140,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: _uploading
                        ? Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent))
                        : _cover != null
                            ? NetImg(_cover!, width: double.infinity)
                            : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Icon(Icons.add_photo_alternate_outlined, color: AppColors.muted),
                                const SizedBox(height: 6),
                                Text(tr('Add a cover photo'), style: Txt.small),
                              ]),
                  ),
                ),
                if (_cover != null && !_uploading)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => setState(() => _cover = null),
                      child: Text(tr('Remove photo'), style: Txt.small),
                    ),
                  ),
                _label(tr('Name')),
                TextField(
                  controller: _name,
                  onChanged: (_) => setState(() {}),
                  style: Txt.body,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: tr('e.g. Maternity Shoots'), counterText: ''),
                ),
                _label(tr('Description'), tr('Optional')),
                TextField(
                  controller: _description,
                  style: Txt.body,
                  minLines: 2,
                  maxLines: 6,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: tr('What these shoots are like'), counterText: ''),
                ),
                if (categories.isNotEmpty) ...[
                  _label(tr('Category'), tr('Optional')),
                  CategoryChips(categories, value: _category, onChanged: (c) => setState(() => _category = c)),
                ],
                _label(tr('What\'s included'), '${_facilities.length}/${PackageGroup.maxFacilities}'),
                for (final (i, f) in _facilities.indexed)
                  _row(
                    f.name,
                    [if (f.optional) tr('Optional'), if (f.description.isNotEmpty) f.description].join(' · '),
                    () async => _put(_facilities, i, await _sheet<Facility>(_FacilitySheet(f))),
                    () => setState(() => _facilities.removeAt(i)),
                  ),
                if (_facilities.length < PackageGroup.maxFacilities)
                  OutlineBtn(
                    label: tr('Add what\'s included'),
                    icon: Icons.add_rounded,
                    onTap: () async => _put(_facilities, null, await _sheet<Facility>(const _FacilitySheet(null))),
                  ),
                _label(tr('Terms & conditions'), tr('Optional')),
                for (final (i, t) in _terms.indexed)
                  _row(
                    t.title,
                    t.points.join(' · '),
                    () async => _put(_terms, i, await _sheet<TermsSection>(_TermsSheet(t))),
                    () => setState(() => _terms.removeAt(i)),
                  ),
                if (_terms.length < PackageGroup.maxTerms)
                  OutlineBtn(
                    label: tr('Add a section'),
                    icon: Icons.add_rounded,
                    onTap: () async => _put(_terms, null, await _sheet<TermsSection>(const _TermsSheet(null))),
                  ),
                _label(tr('Booking amount'), tr('Optional')),
                TextField(
                  controller: _amount,
                  style: Txt.body,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
                  decoration: InputDecoration(hintText: tr('In rupees, e.g. 2000')),
                ),
                const SizedBox(height: 6),
                Text(tr('Only shown to clients. Bookings in the app still charge the usual advance.'), style: Txt.small),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Show to clients'), style: Txt.body),
                  activeThumbColor: AppColors.onPrimary,
                  activeTrackColor: AppColors.primary,
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: GradientButton(
              label: _old == null ? tr('Create main package') : tr('Save changes'),
              icon: Icons.check_rounded,
              loading: _saving,
              onTap: _valid ? _save : null,
            ),
          ),
        ]),
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final VoidCallback? onSave;
  const _Sheet({required this.title, required this.children, required this.onSave});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SheetContainer(
          child: Flexible(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: Txt.h2),
                const SizedBox(height: 14),
                ...children,
                const SizedBox(height: 18),
                GradientButton(label: tr('Done'), icon: Icons.check_rounded, onTap: onSave),
              ]),
            ),
          ),
        ),
      );
}

class _FacilitySheet extends StatefulWidget {
  final Facility? existing;
  const _FacilitySheet(this.existing);

  @override
  State<_FacilitySheet> createState() => _FacilitySheetState();
}

class _FacilitySheetState extends State<_FacilitySheet> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _description = TextEditingController(text: widget.existing?.description ?? '');
  late bool _optional = widget.existing?.optional ?? false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Sheet(
        title: tr('What\'s included'),
        onSave: _name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, Facility(_name.text.trim(), description: _description.text.trim(), optional: _optional)),
        children: [
          TextField(
            controller: _name,
            onChanged: (_) => setState(() {}),
            style: Txt.body,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('e.g. Studio setups'), counterText: ''),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _description,
            style: Txt.body,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('Short description (optional)'), counterText: ''),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Optional extra'), style: Txt.body),
            subtitle: Text(tr('Not included by default'), style: Txt.small),
            activeThumbColor: AppColors.onPrimary,
            activeTrackColor: AppColors.primary,
            value: _optional,
            onChanged: (v) => setState(() => _optional = v),
          ),
        ],
      );
}

class _TermsSheet extends StatefulWidget {
  final TermsSection? existing;
  const _TermsSheet(this.existing);

  @override
  State<_TermsSheet> createState() => _TermsSheetState();
}

class _TermsSheetState extends State<_TermsSheet> {
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
  late final _points = [...?widget.existing?.points];

  /// Typed but not added yet; Done keeps it.
  late final _point = TextEditingController()..addListener(() => setState(() {}));

  @override
  void dispose() {
    _title.dispose();
    _point.dispose();
    super.dispose();
  }

  bool get _full => _points.length >= PackageGroup.maxPoints;
  List<String> get _all => [..._points, if (_point.text.trim().isNotEmpty && !_full) _point.text.trim()];

  void _add() {
    _points.replaceRange(0, _points.length, _all);
    _point.clear();
  }

  @override
  Widget build(BuildContext context) => _Sheet(
        title: tr('Terms section'),
        onSave: _title.text.trim().isEmpty || _all.isEmpty
            ? null
            : () => Navigator.pop(context, TermsSection(_title.text.trim(), _all)),
        children: [
          TextField(
            controller: _title,
            onChanged: (_) => setState(() {}),
            style: Txt.body,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('Title, e.g. Delivery'), counterText: ''),
          ),
          const SizedBox(height: 10),
          for (final (i, p) in _points.indexed)
            Row(children: [
              Expanded(child: Text('•  $p', style: Txt.body.copyWith(fontSize: 13))),
              IconButton(
                tooltip: tr('Remove'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                onPressed: () => setState(() => _points.removeAt(i)),
              ),
            ]),
          if (!_full) AddLineField(controller: _point, maxLength: 300, hint: tr('e.g. Edited photos in 10 working days'), onAdd: _add),
        ],
      );
}
