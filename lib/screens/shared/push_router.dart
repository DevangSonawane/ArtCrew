import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../main.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../albums/album_screen.dart';
import '../customer/payments_screen.dart';
import '../customer/reviews_screen.dart';
import '../customer/shortlists_screen.dart';
import '../enquiries/client_enquiries_screens.dart';
import '../enquiries/partner_enquiries_screens.dart';
import '../enquiries/quotation_screen.dart';
import '../galleries/client_gallery_screen.dart';
import '../galleries/partner_gallery_screen.dart';
import '../vendor/kyc_screen.dart';
import '../vendor/partner_reviews_screen.dart';
import '../vendor/payout_detail_screen.dart';
import 'booking_detail_screen.dart';
import 'chat_screen.dart';
import 'deep_links.dart';
import 'dispute_screens.dart';
import 'notifications_screen.dart';
import 'ticket_detail_screen.dart';

/// Opens the screen a push, banner or bell item points to.
///
/// `data.screen`: `booking` (booking_id), `chat` (thread_id), `kyc`,
/// `enquiry` (enquiry_id), `quotation` (quotation_id),
/// `gallery` (gallery_id), `album` (album_id), `ticket` (ticket_id).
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

    // If the ticket or dispute screen is already open, refresh it in place instead of pushing a duplicate.
    final ticketId = data['ticket_id'];
    if ((data['screen'] == 'ticket' || (ticketId != null && ticketId.isNotEmpty)) &&
        ticketId != null &&
        ticketId.isNotEmpty &&
        state.openTicketId == ticketId) {
      unawaited(state.refreshTicket(ticketId).catchError((_) {}));
      return;
    }
    final disputeId = data['dispute_id'];
    if ((data['screen'] == 'dispute' || (disputeId != null && disputeId.isNotEmpty)) &&
        disputeId != null &&
        disputeId.isNotEmpty &&
        state.openDisputeId == disputeId) {
      unawaited(state.refreshDispute(disputeId).catchError((_) {}));
      return;
    }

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
    final ticket = data['ticket_id'];
    final dispute = data['dispute_id'];
    final payment = data['payment_id'];
    final payout = data['payout_id'];
    final partnerId = data['partner_id'];
    final reviewId = data['review_id'];
    final shortlistId = data['shortlist_id'];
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
      'ticket' when ticket != null && ticket.isNotEmpty => TicketDetailScreen(ticketId: ticket),
      'dispute' when dispute != null && dispute.isNotEmpty => DisputeDetailScreen(disputeId: dispute),
      'payout' when partner && payout != null && payout.isNotEmpty => PayoutDetailScreen(payoutId: payout),
      'payment' when !partner && payment != null && payment.isNotEmpty => PaymentDetailScreen(paymentId: payment),
      'payments' when !partner => const ClientPaymentsScreen(),
      'refunds' when !partner => const ClientPaymentsScreen(initialTab: 2),
      'partner_reviews' when partner => PartnerReviewsScreen(initialReviewId: reviewId, openReply: true),
      'partner_reviews' when partnerId != null && partnerId.isNotEmpty =>
        ReviewsScreen(partnerId: partnerId, highlightReviewId: reviewId),
      'reviews' || 'review_received' when partner => PartnerReviewsScreen(initialReviewId: reviewId, openReply: true),
      'shortlist' when !partner && shortlistId != null && shortlistId.isNotEmpty =>
        ShortlistDetailScreen(shortlistId: shortlistId, highlightPartnerId: partnerId),
      // A push that names only an id still opens the right screen.
      _ when ticket != null && ticket.isNotEmpty => TicketDetailScreen(ticketId: ticket),
      _ when dispute != null && dispute.isNotEmpty => DisputeDetailScreen(disputeId: dispute),
      _ when partner && payout != null && payout.isNotEmpty => PayoutDetailScreen(payoutId: payout),
      _ when !partner && payment != null && payment.isNotEmpty => PaymentDetailScreen(paymentId: payment),
      _ when !partner && shortlistId != null && shortlistId.isNotEmpty =>
        ShortlistDetailScreen(shortlistId: shortlistId, highlightPartnerId: partnerId),
      _ when !partner && partnerId != null && partnerId.isNotEmpty && reviewId != null =>
        ReviewsScreen(partnerId: partnerId, highlightReviewId: reviewId),
      _ when partner && reviewId != null && reviewId.isNotEmpty =>
        PartnerReviewsScreen(initialReviewId: reviewId, openReply: true),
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
