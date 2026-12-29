import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/discovery.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../../widgets/discovery_widgets.dart';
import 'partners_screen.dart';

/// Every category, optionally for one partner type (GET /categories).
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  VendorType? _type;
  final Map<VendorType?, List<ServiceCategory>> _byType = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    final known = context.read<AppState>().categories;
    if (known.isNotEmpty) _byType[null] = known;
    _load();
  }

  Future<void> _load() async {
    final type = _type;
    try {
      final list = await context.read<AppState>().fetchCategories(type: type);
      if (mounted) {
        setState(() {
          _byType[type] = list;
          if (type == _type) _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted && type == _type) setState(() => _error = e.userMessage);
    }
  }

  void _pick(VendorType? t) {
    setState(() {
      _type = t;
      _error = null;
    });
    if (!_byType.containsKey(t)) _load();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.select<AppState, AppLang>((s) => s.lang);
    final list = _byType[_type];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.fromLTRB(8, 4, 20, 0), child: BackBtn()),
          Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 14), child: Text(tr('Categories'), style: Txt.display)),
          TypePills(selected: _type, onChanged: _pick),
          const SizedBox(height: 6),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.text,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  if (list == null && _error != null)
                    ErrorRetry(message: _error!, onRetry: _load)
                  else if (list == null)
                    for (var i = 0; i < 6; i++)
                      const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 64, radius: 16))
                  else if (list.isEmpty)
                    EmptyState(icon: Icons.category_outlined, title: tr('No categories yet'), subtitle: tr('Check back soon.'))
                  else
                    for (final c in list)
                      _CategoryRow(c, lang: lang, dim: isEmptyCategory(c, list), onTap: () {
                        Navigator.of(context).push(fadeRoute(PartnersScreen.category(c, lang, type: _type)));
                      }),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final ServiceCategory c;
  final AppLang lang;
  final bool dim;
  final VoidCallback onTap;
  const _CategoryRow(this.c, {required this.lang, required this.dim, required this.onTap});

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: dim ? 0.45 : 1,
        child: Pressable(
          onTap: onTap,
          child: Container(
            color: Colors.transparent,
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(children: [
              // The wide picture when there is one, else the icon.
              c.imageUrl == null
                  ? CategoryIcon(c, size: 48)
                  : SizedBox(width: 48, height: 48, child: NetImg(c.imageUrl!, radius: BorderRadius.circular(24))),
              const SizedBox(width: 14),
              Expanded(child: Text(c.nameIn(lang), style: Txt.h3)),
              if (c.partnerCount > 0) Text('${c.partnerCount}', style: Txt.small),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
            ]),
          ),
        ),
      );
}
