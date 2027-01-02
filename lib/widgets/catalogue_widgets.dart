import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/gallery.dart' show countLabel;
import '../data/models.dart';
import 'common.dart';

/// A main package in a list: cover, name, "3 packages · from ₹12,000".
class GroupCard extends StatelessWidget {
  final PackageGroup g;
  final Catalogue catalogue;

  /// Shown when the main package has no cover of its own.
  final String fallbackCover;
  final VoidCallback onTap;
  final Widget? trailing;
  const GroupCard(this.g, {super.key, required this.catalogue, this.fallbackCover = '', required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final cover = g.coverUrl ?? fallbackCover;
    final from = catalogue.startingPrice(g.id);
    final n = catalogue.packagesIn(g.id).length;
    return Card2(
      onTap: onTap,
      padding: EdgeInsets.fromLTRB(10, 10, trailing == null ? 12 : 0, 10),
      child: Row(children: [
        if (cover.isEmpty)
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.photo_library_outlined, color: AppColors.muted),
          )
        else
          NetImg(cover, width: 72, height: 72, radius: BorderRadius.circular(12)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(g.name, style: Txt.h3.copyWith(fontSize: 15), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(
              [
                if (!g.active) tr('Hidden from clients'),
                n == 0 ? tr('Nothing in it yet') : countLabel(n, 'package'),
              ].join(' · '),
              style: Txt.small,
            ),
            if (from != null) ...[
              const SizedBox(height: 4),
              Text(tr('From {0}', [money(from)]), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
        trailing ?? Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
      ]),
    );
  }
}

/// What a main package comes with; optional items are marked.
class FacilityList extends StatelessWidget {
  final List<Facility> facilities;
  const FacilityList(this.facilities, {super.key});

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final f in facilities)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(f.optional ? Icons.add_rounded : Icons.check_rounded, size: 16, color: f.optional ? AppColors.muted : AppColors.success),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f.name, style: Txt.body),
                  if (f.description.isNotEmpty) Text(f.description, style: Txt.small),
                ]),
              ),
              if (f.optional) ...[const SizedBox(width: 8), Text(tr('Optional'), style: Txt.small)],
            ]),
          ),
      ]);
}

/// Terms & conditions, one section to a row; tap to read it.
class TermsList extends StatelessWidget {
  final List<TermsSection> terms;
  const TermsList(this.terms, {super.key});

  @override
  Widget build(BuildContext context) => Card2(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, t) in terms.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border),
            ExpansionTile(
              title: Text(t.title, style: Txt.h3),
              shape: const Border(),
              collapsedShape: const Border(),
              iconColor: AppColors.muted,
              collapsedIconColor: AppColors.muted,
              tilePadding: const EdgeInsets.symmetric(horizontal: 14),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final p in t.points)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('•  ', style: Txt.bodyMuted),
                      Expanded(child: Text(p, style: Txt.bodyMuted)),
                    ]),
                  ),
              ],
            ),
          ],
        ]),
      );
}
