import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// Payment orders of open holds, kept on the phone so a held booking (from
/// "Book now" or an accepted quotation) can still be paid after the app is
/// closed. The server sends each order only once. Entries are dropped when
/// their hold runs out.
class OrderStore {
  OrderStore._();

  static const _storage = FlutterSecureStorage();

  /// Tests only: an in-memory stand-in for the phone's storage.
  @visibleForTesting
  static Map<String, String>? debugMemory;

  static String _key(String userId) => 'ac_orders_$userId';

  static Future<String?> _read(String k) async =>
      debugMemory != null ? debugMemory![k] : await _storage.read(key: k);

  static Future<void> _write(String k, String? v) async {
    if (debugMemory != null) {
      v == null ? debugMemory!.remove(k) : debugMemory![k] = v;
      return;
    }
    v == null ? await _storage.delete(key: k) : await _storage.write(key: k, value: v);
  }

  /// Booking id → order, for holds that haven't run out.
  static Future<Map<String, PaymentOrder>> load(String userId) async {
    try {
      final raw = await _read(_key(userId));
      if (raw == null) return {};
      final now = DateTime.now();
      final out = <String, PaymentOrder>{};
      (jsonDecode(raw) as Map).forEach((id, v) {
        if (v is! Map) return;
        final until = DateTime.tryParse('${v['until']}');
        if (until == null || until.isBefore(now)) return;
        out['$id'] = _fromJson(v);
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  /// Saves [orders]; [holds] gives each booking's hold expiry.
  static Future<void> save(String userId, Map<String, PaymentOrder> orders, DateTime? Function(String bookingId) holds) async {
    try {
      final now = DateTime.now();
      final keep = <String, dynamic>{};
      orders.forEach((id, o) {
        final until = holds(id) ?? now.add(const Duration(minutes: 10));
        if (until.isAfter(now)) keep[id] = {..._toJson(o), 'until': until.toUtc().toIso8601String()};
      });
      await _write(_key(userId), keep.isEmpty ? null : jsonEncode(keep));
    } catch (_) {
      // Best effort: the order still works for this session.
    }
  }

  static Future<void> clear(String userId) async {
    try {
      await _write(_key(userId), null);
    } catch (_) {}
  }

  static Map<String, dynamic> _toJson(PaymentOrder o) => {
        'gateway': o.gateway,
        'key_id': o.keyId,
        'order_id': o.orderId,
        'amount': o.amount,
        'amount_paise': o.amountPaise,
        'currency': o.currency,
        'name': o.name,
        'description': o.description,
        'prefill': o.prefill,
      };

  static PaymentOrder _fromJson(Map v) => PaymentOrder(
        gateway: '${v['gateway'] ?? 'razorpay'}',
        keyId: '${v['key_id'] ?? ''}',
        orderId: '${v['order_id'] ?? ''}',
        amount: (v['amount'] as num?)?.toInt() ?? 0,
        amountPaise: (v['amount_paise'] as num?)?.toInt() ?? 0,
        currency: '${v['currency'] ?? 'INR'}',
        name: '${v['name'] ?? 'Art Crew'}',
        description: '${v['description'] ?? ''}',
        prefill: {for (final e in ((v['prefill'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
      );
}
