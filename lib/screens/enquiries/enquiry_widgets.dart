import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/enquiries.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';

/// "Sun, 14 Feb · Mon, 15 Feb", or the first two and "+3 more".
String datesLabel(List<DateTime> dates, {int show = 3}) {
  if (dates.isEmpty) return tr('No dates');
  final shown = dates.take(show).map(dateLabel).join(' · ');
  return dates.length > show ? tr('{0} +{1} more', [shown, dates.length - show]) : shown;
}

/// "₹80,000 – ₹1,50,000", "From ₹80,000", "Up to ₹1,50,000".
String? budgetLabel(int? min, int? max) {
  if (min != null && max != null) return min == max ? money(min) : '${money(min)} – ${money(max)}';
  if (min != null) return tr('From {0}', [money(min)]);
  if (max != null) return tr('Up to {0}', [money(max)]);
  return null;
}

/// "11:00 AM · 3 hrs" for studio enquiries.
String? hoursLabel(int? start, int? hours) {
  if (start == null && hours == null) return null;
  final parts = [
    if (start != null) hourLabel(start),
    if (hours != null) tr('{0} hr{1}', [hours, hours == 1 ? '' : 's']),
  ];
  return parts.join(' · ');
}

/// A small dot + label pill, in the same style as the booking status chip.
class Pill extends StatelessWidget {
  final String label;
  final Color color;
  const Pill(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(label, style: Txt.tiny.copyWith(color: color, letterSpacing: Txt.sp(0.2))),
        ]),
      );
}

Color enquiryColor(EnquiryStatus s) => switch (s) {
      EnquiryStatus.open => AppColors.secondary,
      EnquiryStatus.quoted => AppColors.info,
      EnquiryStatus.booked => AppColors.success,
      EnquiryStatus.declined || EnquiryStatus.cancelled => AppColors.danger,
      EnquiryStatus.closed || EnquiryStatus.expired => AppColors.muted,
    };

class EnquiryStatusPill extends StatelessWidget {
  final EnquiryStatus status;
  final bool partner;
  const EnquiryStatusPill(this.status, {super.key, this.partner = false});

  @override
  Widget build(BuildContext context) => Pill(partner ? status.partnerLabel : status.clientLabel, enquiryColor(status));
}

class QuoteStatusPill extends StatelessWidget {
  final QuotationStatus status;
  const QuoteStatusPill(this.status, {super.key});

  @override
  Widget build(BuildContext context) => Pill(
        status.label,
        switch (status) {
          QuotationStatus.sent => AppColors.info,
          QuotationStatus.accepted => AppColors.success,
          QuotationStatus.rejected => AppColors.danger,
          QuotationStatus.withdrawn || QuotationStatus.expired => AppColors.muted,
        },
      );
}

/// A quiet key/value list inside one card.
class KvSection extends StatelessWidget {
  final String? title;
  final List<(String, String)> rows;
  final Widget? trailing;
  const KvSection({super.key, this.title, required this.rows, this.trailing});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (title != null) ...[
        Row(children: [Expanded(child: Text(title!, style: Txt.h3)), ?trailing]),
        const SizedBox(height: 8),
      ],
      Card2(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 2, child: Text(rows[i].$1, style: Txt.small)),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(rows[i].$2, textAlign: TextAlign.right, style: Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w500)),
                ),
              ]),
            ),
          ],
        ]),
      ),
    ]);
  }
}

/// A tappable row with an icon, for secondary actions under a detail screen.
class ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  final bool busy;
  final VoidCallback? onTap;
  const ActionRow(this.icon, this.label, {super.key, this.color, this.busy = false, this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: busy ? null : onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Row(children: [
              Icon(icon, size: 19, color: color ?? AppColors.text),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: Txt.body.copyWith(color: color, fontWeight: FontWeight.w500))),
              if (busy)
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted))
              else
                Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
            ]),
          ),
        ),
      );
}

/// The bar pinned to the bottom of a detail screen.
class BottomBar extends StatelessWidget {
  final List<Widget> children;
  const BottomBar({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
        decoration: BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
        child: Row(children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: c)],
        ]),
      );
}

/// Header row of a pushed screen: back, title, optional trailing widget.
class ScreenHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const ScreenHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
        child: Row(children: [
          const BackBtn(),
          const SizedBox(width: 4),
          Expanded(child: Text(title, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ?trailing,
        ]),
      );
}

/// A full-screen spinner or error, while the first load runs.
class LoadingScaffold extends StatelessWidget {
  final String title;
  final String? error;
  final VoidCallback onRetry;
  const LoadingScaffold({super.key, required this.title, this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            ScreenHeader(title),
            Expanded(
              child: Center(
                child: error == null
                    ? CircularProgressIndicator(strokeWidth: 2, color: AppColors.text)
                    : ErrorRetry(message: error!, onRetry: onRetry),
              ),
            ),
          ]),
        ),
      );
}

/// Reference photos in a horizontal strip; tap to view large.
class PhotoStrip extends StatelessWidget {
  final List<String> urls;
  const PhotoStrip(this.urls, {super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 84,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: urls.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) => GestureDetector(
            onTap: () => showDialog<void>(
              context: context,
              builder: (ctx) => GestureDetector(
                onTap: () => Navigator.pop(ctx),
                child: InteractiveViewer(child: Center(child: NetImg(urls[i], fit: BoxFit.contain))),
              ),
            ),
            child: NetImg(urls[i], width: 84, height: 84, radius: BorderRadius.circular(12)),
          ),
        ),
      );
}

/// Downloads the quotation PDF and opens it in the phone's viewer.
Future<void> openQuotationPdf(BuildContext context, Quotation q) async {
  if (kIsWeb) return showToast(context, tr('Quotations open in the phone app.'), icon: Icons.info_outline_rounded);
  try {
    final bytes = await context.read<AppState>().quotationPdf(q.id);
    final dir = await getTemporaryDirectory();
    final name = (q.code.isEmpty ? q.id : q.code).replaceAll(RegExp(r'[^\w-]'), '');
    final file = File('${dir.path}/art-crew-quote-$name.pdf');
    await file.writeAsBytes(bytes, flush: true);
    final r = await OpenFilex.open(file.path, type: 'application/pdf');
    if (r.type != ResultType.done && context.mounted) {
      showToast(
        context,
        r.type == ResultType.noAppToOpen ? tr('Install a PDF viewer to open quotations.') : tr('Couldn\'t open the quotation.'),
        icon: Icons.error_outline_rounded,
      );
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
