import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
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
import 'partners_screen.dart';
import 'vendor_detail_screen.dart';

/// Search: suggestions while typing (GET /search/suggest), full results on
/// enter (GET /search).
class SearchScreen extends StatefulWidget {
  /// Opens straight on the results for this text (a banner link).
  final String? initial;
  const SearchScreen({super.key, this.initial});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _search = TextEditingController(text: widget.initial ?? '');
  late String _query = _search.text.trim();

  /// Showing full results instead of suggestions.
  late bool _submitted = _query.isNotEmpty;
  Suggestions? _suggestions;
  String? _suggestError;
  Timer? _debounce;

  static const _minChars = 2;

  @override
  void initState() {
    super.initState();
    if (_submitted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(context.read<AppState>().search(_query));
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    final q = v.trim();
    if (q == _query && !_submitted) return;
    _debounce?.cancel();
    setState(() {
      _query = q;
      _submitted = false;
      _suggestError = null;
      if (q.length < _minChars) _suggestions = null;
    });
    if (q.length >= _minChars) _debounce = Timer(const Duration(milliseconds: 250), () => _suggest(q));
  }

  Future<void> _suggest(String q) async {
    Suggestions? found;
    String? error;
    try {
      found = await context.read<AppState>().suggest(q);
    } on ApiException catch (e) {
      error = e.userMessage;
    }
    // Typed on since: a newer call is on its way.
    if (!mounted || q != _query) return;
    setState(() {
      _suggestions = found;
      _suggestError = error;
    });
  }

  void _submit(String v) {
    final q = v.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    FocusScope.of(context).unfocus();
    setState(() {
      _query = q;
      _submitted = true;
    });
    unawaited(context.read<AppState>().search(q));
  }

  void _clear() {
    _search.clear();
    _onChanged('');
  }

  void _open(Widget page) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(fadeRoute(page));
  }

  List<Widget> _resultSlivers(AppState state) {
    final r = state.searchResults;
    if (r == null || (state.searching && r.isEmpty)) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  const ShimmerBox(height: 90, radius: 20),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ];
    }
    if (state.searchError != null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: ErrorRetry(
              message: state.searchError!,
              onRetry: () => _submit(_query),
            ),
          ),
        ),
      ];
    }
    if (r.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: tr('Nothing for "{0}" yet', [_query]),
              subtitle: tr('No partner offers this yet. New studios, freelancers and creators are joining every week.'),
            ),
          ),
        ),
      ];
    }
    Widget header(String title, int count) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 10),
      child: Row(
        children: [
          Text(title, style: Txt.h2),
          const SizedBox(width: 8),
          Text('$count', style: Txt.small.copyWith(color: AppColors.muted)),
        ],
      ),
    );
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          child: Text(
            tr('{0} {1} · {2} {3} for "{4}"', [r.packages.length, r.packages.length == 1 ? tr('package') : tr('packages'), r.vendorCount, r.vendorCount == 1 ? tr('listing') : tr('listings'), _query]),
            style: Txt.small.copyWith(color: AppColors.muted),
          ),
        ),
      ),
      if (r.packages.isNotEmpty) ...[
        SliverToBoxAdapter(child: header(tr('Packages'), r.packages.length)),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: r.packages.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => SizedBox(
                width: 220,
                child: _PackageHitCard(r.packages[i]),
              ).animate().fadeIn(delay: (40 * i).ms, duration: 300.ms),
            ),
          ),
        ),
      ],
      for (final e in r.byType.entries)
        if (e.value.isNotEmpty) ...[
          SliverToBoxAdapter(child: header(e.key.plural, e.value.length)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.separated(
              itemCount: e.value.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) =>
                  VendorListCard(e.value[i])
                      .animate()
                      .fadeIn(delay: (40 * i).ms, duration: 300.ms),
            ),
          ),
        ],
    ];
  }

  /// Before two characters: categories to start from.
  List<Widget> _startSlivers(AppState state) => [
        if (state.categories.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('BROWSE'), style: Txt.tiny),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final c in state.categories)
                    ChoicePill(label: c.nameIn(state.lang), onTap: () => _open(PartnersScreen.category(c, state.lang))),
                ]),
              ]),
            ),
          ),
      ];

  List<Widget> _suggestSlivers(AppState state) {
    final s = _suggestions;
    Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 4), child: Text(t, style: Txt.tiny));
    return [
      SliverList.list(children: [
        _SuggestRow(
          leading: const _RoundIcon(Icons.search_rounded),
          title: tr('Search for "{0}"', [_query]),
          onTap: () => _submit(_query),
        ),
        if (_suggestError != null)
          Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: Text(_suggestError!, style: Txt.small)),
        if (s != null) ...[
          if (s.categories.isNotEmpty) ...[
            head(tr('CATEGORIES')),
            for (final c in s.categories)
              _SuggestRow(
                leading: CategoryIcon(c, size: 36),
                title: c.nameIn(state.lang),
                onTap: () => _open(PartnersScreen.category(c, state.lang)),
              ),
          ],
          if (s.partners.isNotEmpty) ...[
            head(tr('PARTNERS')),
            for (final v in s.partners)
              _SuggestRow(
                leading: Avatar(url: v.avatar.isEmpty ? null : v.avatar, name: v.name, size: 36),
                title: v.name,
                subtitle: '${v.type.label} · ${v.area}',
                verified: v.verified,
                onTap: () => _open(VendorDetailScreen(vendor: v)),
              ),
          ],
          if (s.areas.isNotEmpty) ...[
            head(tr('AREAS')),
            for (final (area, n) in s.areas)
              _SuggestRow(
                leading: const _RoundIcon(Icons.location_on_outlined),
                title: area,
                subtitle: tr('{0} partner{1}', [n, n == 1 ? '' : 's']),
                onTap: () => _open(PartnersScreen(title: area, query: PartnerQuery(area: area))),
              ),
          ],
        ],
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 20, 4),
            child: Row(children: [
              const BackBtn(),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  controller: _search,
                  autofocus: widget.initial == null,
                  textInputAction: TextInputAction.search,
                  onChanged: _onChanged,
                  onSubmitted: _submit,
                  style: Txt.body,
                  decoration: InputDecoration(
                    hintText: tr('Try "kids photographer" or "haldi"'),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(tooltip: tr('Clear search'), icon: const Icon(Icons.close_rounded, size: 18), onPressed: _clear),
                  ),
                ),
              ),
            ]),
          ),
          Expanded(
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (_submitted)
                  ..._resultSlivers(state)
                else if (_query.length < _minChars)
                  ..._startSlivers(state)
                else
                  ..._suggestSlivers(state),
                const SliverToBoxAdapter(child: SizedBox(height: 40)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  final IconData icon;
  const _RoundIcon(this.icon);

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: AppColors.surface2, shape: BoxShape.circle),
        child: Icon(icon, size: 18, color: AppColors.text),
      );
}

class _SuggestRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle;
  final bool verified;
  final VoidCallback onTap;
  const _SuggestRow({required this.leading, required this.title, this.subtitle, this.verified = false, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          color: Colors.transparent, // the whole row is tappable
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(title, style: Txt.body, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (verified) ...[const SizedBox(width: 4), Icon(Icons.verified_rounded, size: 14, color: AppColors.text)],
                ]),
                if (subtitle != null) Text(subtitle!, style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
          ]),
        ),
      );
}

/// A bookable package (or one event inside it, e.g. Haldi) from search.
class _PackageHitCard extends StatelessWidget {
  final PackageHit hit;
  const _PackageHitCard(this.hit);

  @override
  Widget build(BuildContext context) {
    final v = hit.vendor;
    final lines = hit.part?.deliverablesLine ?? hit.package.deliverablesLine;
    return Pressable(
      onTap: () =>
          Navigator.of(context).push(fadeRoute(VendorDetailScreen(vendor: v))),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 92,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImg(v.portfolio.isNotEmpty ? v.portfolio.first : v.cover),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        v.type.label,
                        style: Txt.tiny.copyWith(
                          color: Colors.black,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hit.title,
                    style: Txt.h3,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    v.name,
                    style: Txt.small.copyWith(color: AppColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(money(hit.price), style: Txt.h3),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          lines,
                          style: Txt.tiny.copyWith(color: AppColors.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
