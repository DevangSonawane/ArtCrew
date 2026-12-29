import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/discovery.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';
import '../../widgets/discovery_widgets.dart';

/// A list of partners with filters and endless scrolling (GET /partners):
/// categories, areas and every "See all" on the home screen.
class PartnersScreen extends StatefulWidget {
  final String title;

  /// Starting filters. The category always stays; the rest can be changed.
  final PartnerQuery query;

  /// Partner types to offer; empty means all.
  final Set<VendorType> types;
  const PartnersScreen({super.key, required this.title, this.query = const PartnerQuery(), this.types = const {}});

  factory PartnersScreen.category(ServiceCategory c, AppLang lang, {VendorType? type}) => PartnersScreen(
        title: c.nameIn(lang),
        query: PartnerQuery(category: c.slug, type: type, sort: PartnerSort.rating),
        types: c.partnerTypes,
      );

  @override
  State<PartnersScreen> createState() => _PartnersScreenState();
}

class _PartnersScreenState extends State<PartnersScreen> {
  late PartnerQuery _q = widget.query;
  final _scroll = ScrollController();

  List<Vendor> _list = const [];
  int _page = 0, _totalPages = 1;
  int? _total;
  bool _loading = false;
  String? _error;

  /// Bumped when the filters change, so answers for the old ones are dropped.
  int _seq = 0;

  /// Areas seen so far, offered in the filters.
  late final Set<String> _areas = {?widget.query.area};

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400 && _error == null) _more();
    });
    _reload(clear: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload({bool clear = false}) {
    _seq++;
    _loading = false;
    if (clear) {
      _list = const [];
      _total = null;
    }
    _page = 0;
    _totalPages = 1;
    return _more();
  }

  Future<void> _more() async {
    if (_loading || _page >= _totalPages) return;
    final seq = _seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await context.read<AppState>().fetchPartners(_q, page: _page + 1);
      if (!mounted || seq != _seq) return;
      setState(() {
        _page++;
        _totalPages = r.totalPages;
        _total = r.total;
        final seen = <String>{};
        _list = [for (final v in [if (_page > 1) ..._list, ...r.partners]) if (seen.add(v.id)) v];
        _areas.addAll([for (final v in r.partners) if (v.area.isNotEmpty) v.area]);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
    }
  }

  void _apply(PartnerQuery q) {
    setState(() => _q = q);
    _reload(clear: true);
  }

  Future<void> _filters() async {
    final q = await showModalBottomSheet<PartnerQuery>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FilterSheet(query: _q, areas: _areas.toList()..sort()),
    );
    if (q != null && mounted) _apply(q);
  }

  int get _filterCount => [_q.area, _q.priceMin ?? _q.priceMax].nonNulls.length;

  @override
  Widget build(BuildContext context) {
    final offered = [for (final t in VendorType.values) if (widget.types.isEmpty || widget.types.contains(t)) t];
    // "Studios" → See all is already one type.
    final fixedType = widget.query.category == null && widget.query.type != null;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
            child: Row(children: [
              const BackBtn(),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ChoicePill(
                    label: _filterCount == 0 ? tr('Filter & sort') : tr('Filter & sort · {0}', [_filterCount]),
                    icon: Icons.tune_rounded,
                    onTap: _filters,
                  ),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Flexible(child: Text(widget.title, style: Txt.display, maxLines: 2, overflow: TextOverflow.ellipsis)),
              if ((_total ?? 0) > 0) ...[const SizedBox(width: 8), Text('$_total', style: Txt.small)],
            ]),
          ),
          if (!fixedType && offered.length > 1)
            TypePills(types: offered, selected: _q.type, onChanged: (t) => _apply(_q.withType(t))),
          const SizedBox(height: 6),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.text,
              onRefresh: _reload,
              child: ListView.separated(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                itemCount: _list.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, i) => i < _list.length ? VendorListCard(_list[i]) : _footer(),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _footer() {
    if (_error != null) return ErrorRetry(message: _error!, onRetry: _more);
    if (_loading) {
      return Column(children: [
        for (var i = 0; i < (_list.isEmpty ? 5 : 1); i++)
          const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 86, radius: 18)),
      ]);
    }
    if (_list.isNotEmpty) return const SizedBox.shrink();
    final narrowed = _filterCount > 0 || _q.type != widget.query.type;
    return EmptyState(
      icon: Icons.storefront_outlined,
      title: tr('No partners here yet'),
      subtitle: narrowed ? tr('Try fewer filters.') : tr('New studios, freelancers and creators are joining every week.'),
    );
  }
}

/// All · Studios · Freelancers · Creators.
class TypePills extends StatelessWidget {
  final List<VendorType> types;
  final VendorType? selected;
  final ValueChanged<VendorType?> onChanged;
  const TypePills({
    super.key,
    this.types = const [VendorType.studio, VendorType.photographer, VendorType.creator],
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(children: [
          for (final t in [null, ...types])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoicePill(label: t?.plural ?? tr('All'), selected: t == selected, onTap: () => onChanged(t)),
            ),
        ]),
      );
}

class _FilterSheet extends StatefulWidget {
  final PartnerQuery query;
  final List<String> areas;
  const _FilterSheet({required this.query, required this.areas});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late PartnerSort? _sort = widget.query.sort;
  late String? _area = widget.query.area;
  late final _min = TextEditingController(text: widget.query.priceMin?.toString() ?? '');
  late final _max = TextEditingController(text: widget.query.priceMax?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _done() {
    final lo = int.tryParse(_min.text), hi = int.tryParse(_max.text);
    if (lo != null && hi != null && hi < lo) {
      return setState(() => _error = tr('The highest price must be at least {0}', [money(lo)]));
    }
    Navigator.pop(
      context,
      PartnerQuery(type: widget.query.type, category: widget.query.category, area: _area, priceMin: lo, priceMax: hi, sort: _sort),
    );
  }

  void _reset() => setState(() {
        _sort = null;
        _area = null;
        _min.clear();
        _max.clear();
        _error = null;
      });

  Widget _price(TextEditingController c, String hint) => Expanded(
        child: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
          onChanged: (_) => setState(() => _error = null),
          style: Txt.body,
          decoration: InputDecoration(hintText: hint, prefixText: '₹ '),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetContainer(
        child: Flexible(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(tr('Filter & sort'), style: Txt.h1)),
                TextButton(onPressed: _reset, child: Text(tr('Reset'), style: Txt.small)),
              ]),
              const SizedBox(height: 12),
              Text(tr('SORT BY'), style: Txt.tiny),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in PartnerSort.values)
                  ChoicePill(label: s.label, selected: s == _sort, onTap: () => setState(() => _sort = s)),
              ]),
              const SizedBox(height: 22),
              Text(tr('STARTING PRICE'), style: Txt.tiny),
              const SizedBox(height: 10),
              Row(children: [_price(_min, tr('Min')), const SizedBox(width: 10), _price(_max, tr('Max'))]),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(_error!, style: Txt.small.copyWith(color: AppColors.danger)),
              ],
              if (widget.areas.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text(tr('AREA'), style: Txt.tiny),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ChoicePill(label: tr('Anywhere'), selected: _area == null, onTap: () => setState(() => _area = null)),
                  for (final a in widget.areas)
                    ChoicePill(label: a, selected: a == _area, onTap: () => setState(() => _area = a)),
                ]),
              ],
              const SizedBox(height: 24),
              GradientButton(label: tr('Show partners'), height: 52, onTap: _done),
            ]),
          ),
        ),
      ),
    );
  }
}
