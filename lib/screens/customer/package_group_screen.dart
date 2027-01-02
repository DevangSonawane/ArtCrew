import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/catalogue_widgets.dart';
import '../../widgets/common.dart';
import '../../widgets/package_widgets.dart';

/// Client: one main package. What's included, its sub packages, extras and terms.
class PackageGroupScreen extends StatelessWidget {
  final Vendor vendor;
  final String groupId;

  /// Null when a partner looks at their own profile.
  final ValueChanged<Package>? onBook;
  final ValueChanged<Package>? onEnquire;
  const PackageGroupScreen({super.key, required this.vendor, required this.groupId, this.onBook, this.onEnquire});

  @override
  Widget build(BuildContext context) {
    final all = context.watch<AppState>().catalogueFor(vendor.id);
    final g = all.groups.where((g) => g.id == groupId).firstOrNull;
    if (g == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.fromLTRB(8, 4, 20, 0), child: BackBtn()),
            Expanded(child: Center(child: Text(tr('This package is no longer offered.'), style: Txt.bodyMuted))),
          ]),
        ),
      );
    }
    final cover = g.coverUrl ?? vendor.cover;
    final from = all.startingPrice(g.id);
    final extras = [for (final a in all.addOns) if (a.groupId == g.id) a];
    Widget title(String t) => Padding(padding: const EdgeInsets.only(top: 26, bottom: 10), child: Text(t, style: Txt.h2));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
            child: Row(children: [
              const BackBtn(),
              const SizedBox(width: 4),
              Expanded(child: Text(vendor.name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          ),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(20, 12, 20, 32 + MediaQuery.paddingOf(context).bottom),
              children: [
                if (cover.isNotEmpty) ...[
                  NetImg(cover, height: 180, width: double.infinity, radius: BorderRadius.circular(18)),
                  const SizedBox(height: 16),
                ],
                Text(g.name, style: Txt.h1),
                if (from != null) ...[
                  const SizedBox(height: 4),
                  Text(tr('From {0}', [money(from)]), style: Txt.h3.copyWith(color: AppColors.accent)),
                ],
                if (g.description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(g.description, style: Txt.bodyMuted),
                ],
                if (g.facilities.isNotEmpty) ...[
                  title(tr('What\'s included')),
                  FacilityList(g.facilities),
                ],
                title(tr('Packages')),
                for (final p in all.packagesIn(g.id))
                  Padding(
                    key: ValueKey(p.id),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PackageCard(
                      p,
                      addOns: [for (final a in all.addOns) if (a.packageId == p.id) a],
                      actionLabel: onBook == null ? null : tr('Book'),
                      onAction: () => onBook?.call(p),
                      secondaryLabel: onEnquire == null ? null : tr('Enquire'),
                      onSecondary: () => onEnquire?.call(p),
                    ),
                  ),
                if (extras.isNotEmpty) ...[
                  title(tr('Add-ons')),
                  Card2(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), child: AddOnLines(extras)),
                  const SizedBox(height: 6),
                  Text(tr('Pick these while booking. Charged once per booking.'), style: Txt.small),
                ],
                if (g.bookingAmount != null || g.terms.isNotEmpty) title(tr('Terms & conditions')),
                if (g.bookingAmount != null) ...[
                  Row(children: [
                    Expanded(child: Text(tr('Booking amount'), style: Txt.body)),
                    Text(money(g.bookingAmount!), style: Txt.h3),
                  ]),
                  const SizedBox(height: 2),
                  Text(tr('Set by the partner. When you book here, you pay the advance shown at checkout.'), style: Txt.small),
                  const SizedBox(height: 12),
                ],
                if (g.terms.isNotEmpty) TermsList(g.terms),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
