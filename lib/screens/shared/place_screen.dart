import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/discovery.dart';
import '../../state/app_state.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/common.dart';

/// Language, and city once there is more than one. Asked on the first launch
/// after the splash, and changed later from Profile.
class PlaceScreen extends StatefulWidget {
  /// First launch: where to go next. Null when opened from Profile.
  final VoidCallback? onDone;
  const PlaceScreen({super.key, this.onDone});

  @override
  State<PlaceScreen> createState() => _PlaceScreenState();
}

class _PlaceScreenState extends State<PlaceScreen> {
  late AppLang _lang = context.read<AppState>().lang;
  late AppCity? _city = context.read<AppState>().city;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    if (s.cities.isEmpty) s.loadCities();
  }

  void _save() {
    context.read<AppState>().setPlace(lang: _lang, city: _city);
    widget.onDone != null ? widget.onDone!() : Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final first = widget.onDone != null;
    final city = _city?.slug ?? state.cities.firstOrNull?.slug;
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
            child: SizedBox(
              height: 48,
              child: Align(alignment: Alignment.centerLeft, child: first ? const SizedBox.shrink() : const BackBtn()),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              children: [
                if (first) ...[const Align(alignment: Alignment.centerLeft, child: ArtCrewWordmark(size: 26)), const SizedBox(height: 28)],
                Text(state.canPickCity ? tr('Language and city') : tr('Choose your language'), style: Txt.display),
                const SizedBox(height: 8),
                Text(tr('You can change this any time from Profile.'), style: Txt.bodyMuted),
                const SizedBox(height: 24),
                for (final l in AppLang.values)
                  _Option(
                    title: l.native,
                    subtitle: l == AppLang.en ? null : l.english,
                    selected: l == _lang,
                    onTap: () => setState(() => _lang = l),
                  ),
                if (state.canPickCity) ...[
                  const SizedBox(height: 20),
                  Text(tr('YOUR CITY'), style: Txt.tiny),
                  const SizedBox(height: 10),
                  for (final c in state.cities)
                    _Option(title: c.name, subtitle: c.state, selected: c.slug == city, onTap: () => setState(() => _city = c)),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: GradientButton(label: first ? tr('Continue') : tr('Save'), height: 52, onTap: _save),
          ),
        ]),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  const _Option({required this.title, this.subtitle, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Semantics(
          button: true,
          selected: selected,
          child: Pressable(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: selected ? AppColors.text : AppColors.border),
              ),
              child: Row(children: [
                Expanded(child: Text(title, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (subtitle?.isNotEmpty ?? false) Text(subtitle!, style: Txt.small),
                const SizedBox(width: 10),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 20,
                  color: selected ? AppColors.text : AppColors.border,
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Quick city switch from the home screen.
void showCitySheet(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final state = context.watch<AppState>();
        return SheetContainer(
          child: Flexible(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Your city'), style: Txt.h1),
                const SizedBox(height: 16),
                for (final c in state.cities)
                  _Option(
                    title: c.name,
                    subtitle: c.state,
                    selected: c.slug == state.city?.slug,
                    onTap: () {
                      state.setPlace(city: c);
                      Navigator.pop(context);
                    },
                  ),
              ]),
            ),
          ),
        );
      },
    );
