import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../main.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../albums/album_screen.dart';
import '../enquiries/client_enquiries_screens.dart';
import '../enquiries/partner_enquiries_screens.dart';
import '../enquiries/quotation_screen.dart';
import '../galleries/client_gallery_screen.dart';
import '../galleries/partner_gallery_screen.dart';
import '../vendor/kyc_screen.dart';
import 'booking_detail_screen.dart';
import 'chat_screen.dart';
import 'deep_links.dart';
import 'notifications_screen.dart';

/// Opens the screen a push, banner or bell item points to.
///
/// `data.screen`: `booking` (booking_id), `chat` (thread_id), `kyc`,
/// `enquiry` (enquiry_id), `quotation` (quotation_id),
/// `gallery` (gallery_id), `album` (album_id).
/// Non-chat pushes also carry `notification_id`, which is marked read.
///
/// A tap that arrives before the signed-in shell is on screen (the app was
/// started from the notification) waits in [_pending] until [shellReady].
class PushRouter {
  PushRouter._();

  static Map<String, String>? _pending;
  static bool _shellUp = false;

  /// Called by the customer and partner shells once they are shown.
  static void shellReady() {
    _shellUp = true;
    final p = _pending;
    _pending = null;
    if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) => open(p));
    DeepLinks.signedIn();
  }

  /// Called when a shell leaves (sign-out).
  static void shellGone() => _shellUp = false;

  static void open(Map<String, String> data) {
    final nav = navKey.currentState;
    final ctx = navKey.currentContext;
    if (!_shellUp || nav == null || ctx == null) {
      _pending = data;
      return;
    }
    final state = ctx.read<AppState>();
    if (state.role == null) return;
    final nid = data['notification_id'];
    if (nid != null && nid.isNotEmpty) state.markNotificationReadById(nid);

    final page = target(data, partner: state.role == Role.vendor);
    nav.push(fadeRoute(page));
  }

  /// The page for [data]; the bell list when it names nothing we know.
  static Widget target(Map<String, String> data, {required bool partner}) {
    final booking = data['booking_id'];
    final thread = data['thread_id'];
    final enquiry = data['enquiry_id'];
    final quotation = data['quotation_id'];
    final gallery = data['gallery_id'] ?? '';
    final album = data['album_id'] ?? '';
    Widget galleryPage() => partner ? PartnerGalleryScreen(galleryId: gallery) : ClientGalleryScreen(galleryId: gallery);
    return switch (data['screen']) {
      'chat' when thread != null && thread.isNotEmpty => ChatScreen(threadId: thread),
      'booking' when booking != null && booking.isNotEmpty => BookingDetailScreen(bookingId: booking),
      'gallery' when gallery.isNotEmpty => galleryPage(),
      'album' when album.isNotEmpty => AlbumScreen(albumId: album),
      'kyc' when partner => const KycScreen(),
      'enquiry' when enquiry != null && enquiry.isNotEmpty =>
        partner ? PartnerEnquiryScreen(enquiryId: enquiry) : EnquiryDetailScreen(enquiryId: enquiry),
      'quotation' when quotation != null && quotation.isNotEmpty => QuotationScreen(quotationId: quotation),
      // A push that names only an id still opens the right screen.
      _ when gallery.isNotEmpty => galleryPage(),
      _ when album.isNotEmpty => AlbumScreen(albumId: album),
      _ when quotation != null && quotation.isNotEmpty => QuotationScreen(quotationId: quotation),
      _ when enquiry != null && enquiry.isNotEmpty =>
        partner ? PartnerEnquiryScreen(enquiryId: enquiry) : EnquiryDetailScreen(enquiryId: enquiry),
      _ when booking != null && booking.isNotEmpty => BookingDetailScreen(bookingId: booking),
      _ => const NotificationsScreen(),
    };
  }
}
