import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';

/// Downloads the invoice to the app's cache and opens it in the phone's PDF viewer.
Future<void> openInvoice(BuildContext context, Booking b) async {
  if (kIsWeb) return showToast(context, tr('Invoices open in the phone app.'), icon: Icons.info_outline_rounded);
  try {
    final bytes = await context.read<AppState>().invoice(b);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/art-crew-${b.code.replaceAll(RegExp(r'[^\w-]'), '')}.pdf');
    await file.writeAsBytes(bytes, flush: true);
    final r = await OpenFilex.open(file.path, type: 'application/pdf');
    if (r.type != ResultType.done && context.mounted) {
      showToast(
        context,
        r.type == ResultType.noAppToOpen ? tr('Install a PDF viewer to open invoices.') : tr('Couldn\'t open the invoice.'),
        icon: Icons.error_outline_rounded,
      );
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
