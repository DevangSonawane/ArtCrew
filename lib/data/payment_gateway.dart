import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../core/l10n.dart';
import 'api/art_crew_api.dart';
import 'models.dart';

/// What came back from Razorpay Checkout.
sealed class CheckoutResult {
  const CheckoutResult();
}

class CheckoutPaid extends CheckoutResult {
  final String orderId, paymentId, signature;
  const CheckoutPaid(this.orderId, this.paymentId, this.signature);
}

/// The client closed the checkout without paying.
class CheckoutCancelled extends CheckoutResult {
  const CheckoutCancelled();
}

class CheckoutFailed extends CheckoutResult {
  final String message;
  const CheckoutFailed(this.message);
}

/// Razorpay Checkout as a single awaitable call.
class PaymentGateway {
  PaymentGateway._();
  static final instance = PaymentGateway._();

  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Razorpay? _razorpay;
  Completer<CheckoutResult>? _waiting;
  String? _orderId;

  /// Starts listening. Called at sign-in, so a payment that finished after
  /// Android killed the app is picked up and verified on the next start.
  void attach() {
    if (!supported || _razorpay != null) return;
    _razorpay = Razorpay()
      ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _onSuccess)
      ..on(Razorpay.EVENT_PAYMENT_ERROR, _onError);
  }

  /// Opens the checkout. [timeout] closes it when the hold runs out.
  Future<CheckoutResult> open(PaymentOrder o, {Duration? timeout}) {
    if (!supported) return Future.value(CheckoutFailed(tr('Payments work in the Art Crew phone app.')));
    attach();
    final waiting = _waiting = Completer<CheckoutResult>();
    _orderId = o.orderId;
    if (kDebugMode) debugPrint('[pay] checkout in ${o.keyId.startsWith('rzp_live_') ? 'LIVE' : o.keyId.startsWith('rzp_test_') ? 'test' : 'unknown'} mode');
    _razorpay!.open({
      'key': o.keyId,
      'order_id': o.orderId,
      'amount': o.amountPaise,
      'currency': o.currency,
      'name': o.name,
      'description': o.description,
      'prefill': o.prefill,
      'theme': {'color': '#000000'},
      if (timeout != null) 'timeout': timeout.inSeconds,
    });
    return waiting.future;
  }

  void _finish(CheckoutResult r) {
    final w = _waiting;
    _waiting = null;
    if (w != null && !w.isCompleted) w.complete(r);
  }

  void _onSuccess(PaymentSuccessResponse r) {
    final paid = CheckoutPaid(r.orderId ?? _orderId ?? '', r.paymentId ?? '', r.signature ?? '');
    if (_waiting != null && paid.orderId == _orderId) return _finish(paid);
    // A leftover success from before a restart: confirm it quietly. The
    // server's webhook covers it too if this fails.
    unawaited(ArtCrewApi.verifyPayment(orderId: paid.orderId, paymentId: paid.paymentId, signature: paid.signature)
        .then<void>((_) {}, onError: (_) {}));
  }

  void _onError(PaymentFailureResponse r) => _finish(
        r.code == Razorpay.PAYMENT_CANCELLED
            ? const CheckoutCancelled()
            : CheckoutFailed(
                r.code == Razorpay.NETWORK_ERROR
                    ? tr('No connection. Please check it and try again.')
                    : tr('The payment didn\'t go through. Please try again.'),
              ),
      );
}
