import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/models.dart';
import '../../data/payment_gateway.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';

sealed class PayResult {
  const PayResult();
}

/// The server has the payment: usually `pending`, or `cancelled` with a refund
/// when the time was lost meanwhile.
class PaySettled extends PayResult {
  final Booking booking;
  const PaySettled(this.booking);
}

/// Paid at Razorpay, but our server hasn't confirmed yet. Its webhook will.
class PayConfirming extends PayResult {
  const PayConfirming();
}

/// Closed or failed; nothing was paid. The client has been told why.
class PayNotDone extends PayResult {
  const PayNotDone();
}

/// Pays the advance of a held booking and waits for the server's answer.
Future<PayResult> payForBooking(BuildContext context, Booking b, {VoidCallback? onConfirming}) async {
  final state = context.read<AppState>();
  final order = state.orderFor(b);
  if (order == null) {
    showToast(context, tr('This payment can\'t be reopened. Release the time and book again.'), icon: Icons.info_outline_rounded);
    return const PayNotDone();
  }

  if (order.isMock) {
    final success = await _mockCheckout(context, order);
    if (success == null) return const PayNotDone();
    onConfirming?.call();
    try {
      return PaySettled(await state.mockPay(order, success: success));
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e);
      return const PayNotDone();
    }
  }

  final left = b.holdExpiresAt?.difference(DateTime.now());
  final result = await PaymentGateway.instance.open(order, timeout: left == null || left.inSeconds < 1 ? null : left);
  onConfirming?.call();

  if (result is CheckoutPaid) {
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        return PaySettled(await state.verifyPayment(result));
      } on ApiException catch (e) {
        if (!e.isNetwork && e.status < 500) break;
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }
    // Never ask them to pay again here: the money has left their account.
    final settled = await _settled(state, b);
    if (settled != null) return PaySettled(settled);
    if (context.mounted) {
      showToast(context, tr('Payment received. We\'re confirming it; check Bookings in a minute.'), icon: Icons.hourglass_top_rounded);
    }
    return const PayConfirming();
  }

  // A bank can take the money even when the checkout reports a failure.
  final settled = await _settled(state, b);
  if (settled != null) return PaySettled(settled);
  if (context.mounted) {
    final expired = state.bookingById(b.id)?.status == BookingStatus.expired;
    showToast(
      context,
      expired
          ? tr('The 10-minute hold ran out. Please book again.')
          : result is CheckoutFailed
              ? result.message
              : tr('Payment not completed. Your time is still held.'),
      icon: Icons.info_outline_rounded,
    );
  }
  return const PayNotDone();
}

/// The booking if the server already has its payment, otherwise null.
Future<Booking?> _settled(AppState state, Booking b) async {
  try {
    final now = await state.refreshBooking(b.id);
    return now.status == BookingStatus.held || now.status == BookingStatus.expired ? null : now;
  } on ApiException {
    return null;
  }
}

/// Stands in for Razorpay when the server runs in test mode. No money moves.
Future<bool?> _mockCheckout(BuildContext context, PaymentOrder o) => showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Test payment'), style: Txt.h1),
          const SizedBox(height: 4),
          Text(tr('The server is in test mode, so no money moves. {0}.', [o.description]), style: Txt.bodyMuted),
          const SizedBox(height: 18),
          GradientButton(label: tr('Pay {0}', [money(o.amount)]), onTap: () => Navigator.pop(ctx, true)),
          const SizedBox(height: 10),
          OutlineBtn(label: tr('Simulate a failure'), onTap: () => Navigator.pop(ctx, false)),
        ]),
      ),
    );
