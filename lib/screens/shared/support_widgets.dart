import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/support.dart';
import '../../widgets/common.dart';

/// A file picked locally for a support ticket or reply, ready to upload.
class PickedSupportFile {
  final String name;
  final List<int> bytes;
  final String contentType;
  const PickedSupportFile({required this.name, required this.bytes, required this.contentType});

  bool get isPdf => contentType == 'application/pdf';

  String get sizeLabel {
    if (bytes.length < 1024) return '${bytes.length} B';
    if (bytes.length < 1024 * 1024) return tr('{0} KB', [(bytes.length / 1024).round()]);
    return tr('{0} MB', [(bytes.length / (1024 * 1024)).toStringAsFixed(1)]);
  }
}

Color ticketStatusColor(TicketStatus s) => switch (s) {
      TicketStatus.open => AppColors.secondary,
      TicketStatus.inProgress => AppColors.info,
      TicketStatus.waitingOnUser => AppColors.accent,
      TicketStatus.resolved => AppColors.success,
      TicketStatus.closed => AppColors.muted,
    };

Color disputeStatusColor(DisputeStatus s) => switch (s) {
      DisputeStatus.open => AppColors.secondary,
      DisputeStatus.inReview => AppColors.info,
      DisputeStatus.resolved => AppColors.success,
      DisputeStatus.rejected => AppColors.muted,
    };

class TicketStatusPill extends StatelessWidget {
  final TicketStatus status;
  const TicketStatusPill(this.status, {super.key});

  @override
  Widget build(BuildContext context) => _SupportStatusPill(label: status.label, color: ticketStatusColor(status));
}

class DisputeStatusPill extends StatelessWidget {
  final DisputeStatus status;
  const DisputeStatusPill(this.status, {super.key});

  @override
  Widget build(BuildContext context) => _SupportStatusPill(label: status.shortLabel, color: disputeStatusColor(status));
}

class _SupportStatusPill extends StatelessWidget {
  final String label;
  final Color color;
  const _SupportStatusPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: Txt.tiny.copyWith(color: color, letterSpacing: Txt.sp(0.2)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lets the user pick a screenshot (camera/gallery) or PDF (up to 10 MB).
Future<PickedSupportFile?> pickSupportAttachment(BuildContext context) async {
  FocusScope.of(context).unfocus();
  final source = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SheetContainer(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Attach screenshot or PDF'), style: Txt.h2),
            const SizedBox(height: 4),
            Text(tr('JPG, PNG, WebP, HEIC or PDF, up to 10 MB.'), style: Txt.small),
            const SizedBox(height: 10),
            for (final (key, icon, label) in [
              ('camera', Icons.photo_camera_outlined, tr('Take a photo')),
              ('gallery', Icons.photo_library_outlined, tr('Choose a photo')),
              ('file', Icons.picture_as_pdf_outlined, tr('Choose a PDF or file')),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon, color: AppColors.text),
                title: Text(label, style: Txt.body),
                onTap: () => Navigator.pop(ctx, key),
              ),
          ],
        ),
      ),
    ),
  );
  if (source == null || !context.mounted) return null;

  try {
    List<int> bytes;
    String name;
    if (source == 'file') {
      final f = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'],
      );
      if (f == null) return null;
      final len = f.lengthSync() ?? await f.length();
      if (len != null && len > supportMaxFileBytes) {
        if (context.mounted) {
          showToast(context, tr('File is over 10 MB. Pick a smaller file.'), icon: Icons.error_outline_rounded);
        }
        return null;
      }
      bytes = await f.readAsBytes();
      name = f.name;
    } else {
      final x = await ImagePicker().pickImage(
        source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 2400,
      );
      if (x == null) return null;
      bytes = await File(x.path).readAsBytes();
      name = x.name;
    }

    if (bytes.length > supportMaxFileBytes) {
      if (context.mounted) {
        showToast(context, tr('File is over 10 MB. Pick a smaller file.'), icon: Icons.error_outline_rounded);
      }
      return null;
    }
    final ct = supportContentTypeOf(bytes);
    return PickedSupportFile(name: name, bytes: bytes, contentType: ct);
  } on ApiException catch (e) {
    if (context.mounted) showToast(context, e.userMessage, icon: Icons.error_outline_rounded);
    return null;
  } catch (_) {
    if (context.mounted) showToast(context, tr('Couldn\'t open that file.'), icon: Icons.error_outline_rounded);
    return null;
  }
}

/// Downloads a signed PDF attachment (no auth header) and opens it in a PDF viewer.
Future<void> openSupportPdf(
  BuildContext context,
  String url, {
  String? fileName,
  Future<void> Function()? onExpired,
}) async {
  try {
    final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
    if (res.statusCode == 403 || res.statusCode == 401) {
      if (context.mounted) showToast(context, tr('Link expired. Refreshing…'), icon: Icons.refresh_rounded);
      if (onExpired != null) await onExpired();
      return;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }
    final dir = await getTemporaryDirectory();
    final safeName = (fileName ?? 'support-attachment').replaceAll(RegExp(r'[^\w-]'), '');
    final file = File('${dir.path}/$safeName-${DateTime.now().millisecondsSinceEpoch}.pdf');
    await file.writeAsBytes(res.bodyBytes, flush: true);
    final r = await OpenFilex.open(file.path, type: 'application/pdf');
    if (r.type != ResultType.done && context.mounted) {
      showToast(
        context,
        r.type == ResultType.noAppToOpen ? tr('Install a PDF viewer to open this file.') : tr('Couldn\'t open the PDF.'),
        icon: Icons.error_outline_rounded,
      );
    }
  } catch (_) {
    if (context.mounted) {
      showToast(context, tr('Couldn\'t download the PDF. Try refreshing the ticket.'), icon: Icons.error_outline_rounded);
    }
  }
}

class SupportPhotoViewer extends StatelessWidget {
  final String url;
  final String? heroTag;
  const SupportPhotoViewer({super.key, required this.url, this.heroTag});

  @override
  Widget build(BuildContext context) {
    final img = Image.network(
      url,
      errorBuilder: (_, _, _) => const Icon(Icons.image_not_supported_outlined, color: Colors.white54, size: 40),
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 4,
              child: Center(
                child: heroTag == null ? img : Hero(tag: heroTag!, child: img),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 8,
            child: IconButton(
              tooltip: tr('Close'),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// Preview strip of locally picked files before sending.
class PickedAttachmentsStrip extends StatelessWidget {
  final List<PickedSupportFile> files;
  final ValueChanged<int> onRemove;
  const PickedAttachmentsStrip({super.key, required this.files, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 78,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: files.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final f = files[i];
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  color: AppColors.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: f.isPdf
                    ? Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.picture_as_pdf_outlined, size: 22, color: AppColors.text),
                            const SizedBox(height: 4),
                            Text(
                              f.name,
                              style: Txt.tiny.copyWith(fontSize: 9.5),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    : Image.memory(Uint8List.fromList(f.bytes), fit: BoxFit.cover),
              ),
              Positioned(
                top: -4,
                right: -4,
                child: GestureDetector(
                  onTap: () => onRemove(i),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: AppColors.text,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.bg, width: 1.5),
                    ),
                    child: Icon(Icons.close_rounded, size: 13, color: AppColors.bg),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
