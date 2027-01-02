import 'dart:io';
import 'dart:typed_data';

import '../comms.dart';
import '../discovery.dart';
import '../enquiries.dart';
import '../payouts.dart';
import '../payments.dart';
import '../push.dart';
import '../shortlists.dart';
import '../kyc.dart';
import '../models.dart';
import '../support.dart';
import 'api_client.dart';
import 'mappers.dart';

/// Result of register / login: the user, the partner summary and tokens (stored).
class AuthResult {
  final AppUser user;

  /// `{id, type, status}` for partner owners, otherwise null.
  final String? partnerId;
  final VendorType? partnerType;
  final PartnerStatus? partnerStatus;
  const AuthResult(this.user, this.partnerId, this.partnerType, this.partnerStatus);
}

/// A search hit for one package (or one event inside it, e.g. Haldi).
class ApiPackageHit {
  final Vendor vendor;
  final Package package;
  final SubPackage? part;
  final int? displayPrice;
  const ApiPackageHit(this.vendor, this.package, this.part, this.displayPrice);
}

class ApiSearchResult {
  final List<ApiPackageHit> packages;
  final Map<VendorType, List<Vendor>> byType;

  /// Where the packages group sits among the partner groups (0 = first).
  final int packagesIndex;
  const ApiSearchResult(this.packages, this.byType, this.packagesIndex);
}

/// Every Phase 1–5 endpoint the apps use, one method each.
/// Paths are relative to `/api/v1`.
class ArtCrewApi {
  static ApiClient get _c => ApiClient.instance;

  static String get _platform {
    try {
      return Platform.isIOS ? 'ios' : 'android';
    } catch (_) {
      return 'android';
    }
  }

  // ───────────────────────── Auth ─────────────────────────

  /// Which sign-up options are on. Falls back to "password only, no OTP" when
  /// the server doesn't have the endpoint yet.
  static Future<AuthConfig> authConfig() async {
    try {
      final r = await _c.get('/auth/config', auth: false);
      return authConfigFromJson(r.map);
    } on ApiException catch (e) {
      if (e.isNotFound) return const AuthConfig();
      rethrow;
    }
  }

  static Future<AuthResult> _auth(ApiResponse r) async {
    final data = r.map;
    final tokens = data['tokens'];
    if (tokens is Map<String, dynamic>) await _c.tokens.save(tokens);
    final partner = data['partner'];
    return AuthResult(
      userFromJson(data['user'] as Map<String, dynamic>? ?? const {}),
      partner is Map ? '${partner['id']}' : null,
      partner is Map ? partnerTypeFromApi(partner['type'] as String?) : null,
      partner is Map ? PartnerStatusX.parse(partner['status'] as String?) : null,
    );
  }

  static Future<AuthResult> login(String identifier, String password) async {
    final r = await _c.post('/auth/login', auth: false, body: {
      'identifier': identifier,
      'password': password,
      'platform': _platform,
      'device_name': _deviceName,
    });
    return _auth(r);
  }

  static Future<AuthResult> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    VendorType? partnerType,
    String? verificationToken,
  }) async {
    final r = await _c.post('/auth/register', auth: false, body: {
      'name': name,
      'email': email,
      'phone': phone,
      'password': password,
      'confirm_password': password,
      'role': partnerType == null ? 'customer' : 'partner',
      if (partnerType != null) 'partner_type': partnerTypeToApi(partnerType),
      'verification_token': ?verificationToken,
      'platform': _platform,
      'device_name': _deviceName,
    });
    return _auth(r);
  }

  /// Sends a 6-digit SMS code. 409 PHONE_TAKEN → send the user to login;
  /// 503 SMS_NOT_CONFIGURED → OTP isn't available yet.
  /// Returns seconds until resend, and the code itself on a dev server.
  static Future<({int resendAfter, String? devOtp})> sendOtp(String phone) async {
    // Signed-in callers send their token so re-verifying their own number is allowed.
    final r = await _c.post('/auth/otp/send', auth: _c.tokens.access != null, body: {'phone': phone});
    return (resendAfter: (r.map['resend_after'] as num?)?.toInt() ?? 30, devOtp: r.map['dev_otp'] as String?);
  }

  /// Checks the code → `verification_token` (15 min) for register or /me/phone.
  /// Errors: OTP_INVALID (attempts_left), OTP_EXPIRED, OTP_TOO_MANY_ATTEMPTS.
  static Future<String> verifyOtp(String phone, String code) async {
    final r = await _c.post('/auth/otp/verify', auth: false, body: {'phone': phone, 'code': code});
    return '${r.map['verification_token'] ?? ''}';
  }

  /// Continue with Google: [idToken] from the Google Sign-In SDK.
  /// New accounts are customers unless [partnerType] is given.
  /// 501 GOOGLE_NOT_CONFIGURED until the server has client IDs.
  static Future<(AuthResult, bool isNew)> google(String idToken, {VendorType? partnerType}) async {
    final r = await _c.post('/auth/google', auth: false, body: {
      'id_token': idToken,
      if (partnerType != null) 'role': 'partner',
      if (partnerType != null) 'partner_type': partnerTypeToApi(partnerType),
      'platform': _platform,
      'device_name': _deviceName,
    });
    return (await _auth(r), r.map['is_new_user'] == true);
  }

  /// Continue with Apple (SET5_APP_API.md Part 4).
  static Future<(AuthResult, bool isNew)> apple({
    required String identityToken,
    required String nonce,
    String? name,
    VendorType? partnerType,
  }) async {
    final fcm = Push.token;
    final r = await _c.post('/auth/apple', auth: false, body: {
      'identity_token': identityToken,
      'nonce': nonce,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (partnerType != null) 'role': 'partner',
      if (partnerType != null) 'partner_type': partnerTypeToApi(partnerType),
      'platform': _platform,
      'device_name': _deviceName,
      if (fcm != null && fcm.isNotEmpty) 'fcm_token': fcm,
    });
    return (await _auth(r), r.map['is_new_user'] == true);
  }

  static Future<void> logout({bool allDevices = false}) async {
    try {
      await _c.post('/auth/logout', body: {'all_devices': allDevices});
    } finally {
      await _c.tokens.clear();
    }
  }

  /// Returns the dev-mode code when the server is in development, otherwise null.
  static Future<String?> forgotPassword(String identifier) async {
    final r = await _c.post('/auth/password/forgot', auth: false, body: {'identifier': identifier});
    return r.map['dev_reset_code'] as String?;
  }

  static Future<void> resetPassword(String identifier, String code, String password) =>
      _c.post('/auth/password/reset', auth: false, body: {
        'identifier': identifier,
        'code': code,
        'new_password': password,
        'confirm_password': password,
      });

  // ───────────────────────── Me ─────────────────────────

  static Future<AuthResult> me() async {
    final r = await _c.get('/me');
    final partner = r.map['partner'];
    return AuthResult(
      userFromJson(r.map),
      partner is Map ? '${partner['id']}' : null,
      partner is Map ? partnerTypeFromApi(partner['type'] as String?) : null,
      partner is Map ? PartnerStatusX.parse(partner['status'] as String?) : null,
    );
  }

  static Future<AppUser> updateMe({String? name, String? email, String? area, String? profileImage, bool clearImage = false, String? language}) async {
    final r = await _c.patch('/me', body: {
      'name': ?name,
      'email': ?email,
      'area': ?area,
      if (profileImage != null || clearImage) 'profile_image': profileImage,
      'language': ?language,
    });
    return userFromJson(r.map);
  }

  static Future<void> deleteAccount({String? reason}) async {
    await _c.delete('/me', body: {'reason': ?reason});
    await _c.tokens.clear();
  }

  static Future<void> changePassword(String current, String next) => _c.post('/me/password', body: {
        'current_password': current,
        'new_password': next,
        'confirm_password': next,
      });

  /// Adds or changes the phone after an OTP check (needs SMS on the server).
  static Future<AppUser> setPhone(String phone, String verificationToken) async {
    final r = await _c.post('/me/phone', body: {'phone': phone, 'verification_token': verificationToken});
    return userFromJson(r.map);
  }

  static Future<List<DeviceSession>> sessions() async {
    final r = await _c.get('/me/sessions');
    return [for (final s in r.list) if (s is Map<String, dynamic>) sessionFromJson(s)];
  }

  static Future<List<Address>> addresses() async {
    final r = await _c.get('/me/addresses');
    return [for (final a in r.list) if (a is Map<String, dynamic>) addressFromJson(a)];
  }

  static Future<Address> addAddress(Address a) async =>
      addressFromJson((await _c.post('/me/addresses', body: addressToJson(a))).map);

  static Future<Address> updateAddress(Address a) async =>
      addressFromJson((await _c.patch('/me/addresses/${a.id}', body: addressToJson(a))).map);

  static Future<void> deleteAddress(String id) => _c.delete('/me/addresses/$id');

  static Future<Preferences> preferences() async => preferencesFromJson((await _c.get('/me/preferences')).map);

  static Future<Preferences> updatePreferences({
    List<String>? categories,
    List<String>? styles,
    int? budgetMin,
    int? budgetMax,
    Map<String, bool>? channels,
  }) async {
    final r = await _c.patch('/me/preferences', body: {
      'categories': ?categories,
      'styles': ?styles,
      'budget_min': ?budgetMin,
      'budget_max': ?budgetMax,
      'notification_settings': ?channels,
    });
    return preferencesFromJson(r.map);
  }

  static Future<void> registerDevice(String fcmToken) =>
      _c.post('/me/devices', body: {'fcm_token': fcmToken, 'platform': _platform, 'device_name': _deviceName});

  static Future<void> removeDevice(String fcmToken) => _c.delete('/me/devices', body: {'fcm_token': fcmToken});

  // ───────────────────────── Uploads ─────────────────────────

  /// Pre-signed upload → PUT the bytes → the public `file_url`.
  /// [kind] is `portfolio`, `cover`, `avatar` or `profile`.
  static Future<String> uploadImage(File file, {required String kind}) async {
    final bytes = await file.readAsBytes();
    final type = imageTypeOf(bytes);
    if (bytes.length > 10 * 1024 * 1024) {
      throw const ApiException(status: 413, code: 'FILE_TOO_LARGE', message: 'Pick a photo under 10 MB.');
    }
    final r = await _c.post('/uploads', body: {'kind': kind, 'content_type': type, 'size_bytes': bytes.length});
    final m = r.map;
    final headers = <String, String>{
      for (final e in (m['headers'] as Map? ?? const {}).entries) '${e.key}': '${e.value}',
    };
    await _c.putBytes('${m['upload_url']}', bytes, '${m['content_type'] ?? type}', headers: headers);
    return '${m['file_url']}';
  }

  // ───────────────────────── Partner (own profile) ─────────────────────────

  /// Throws ApiException 404 PARTNER_NOT_FOUND when there is no profile yet.
  static Future<(Vendor, Catalogue)> myPartner() async {
    final r = await _c.get('/partners/me');
    final m = _unwrapPartner(r.map);
    return (vendorFromJson(m), catalogueFromJson(m));
  }

  /// Creates a partner profile when none exists (e.g. after Google sign-up).
  static Future<Vendor> createPartner(VendorType type, Map<String, dynamic> fields) async {
    final r = await _c.post('/partners', body: {'type': partnerTypeToApi(type), ...fields});
    return vendorFromJson(_unwrapPartner(r.map));
  }

  /// Saves any subset of profile fields (each sign-up step calls this).
  static Future<Vendor> updatePartner(Map<String, dynamic> fields) async {
    final r = await _c.patch('/partners/me', body: fields);
    return vendorFromJson(_unwrapPartner(r.map));
  }

  /// Review → Submit. Creators go live; freelancers and studios wait for approval.
  static Future<PartnerStatus> submitPartner() async {
    final r = await _c.post('/partners/me/submit');
    final m = _unwrapPartner(r.map);
    return PartnerStatusX.parse(m['status'] as String?);
  }

  static Future<void> saveSchedule(Set<int> days, int open, int close) => _c.put('/partners/me/schedule', body: {
        'work_days': (days.toList()..sort()),
        'open_hour': open,
        'close_hour': close,
      });

  /// Days off from today to a year ahead: date → reason.
  static Future<Map<DateTime, String?>> blocks() async {
    final r = await _c.get('/partners/me/blocks');
    final out = <DateTime, String?>{};
    for (final b in r.list) {
      if (b is! Map) continue;
      final d = DateTime.tryParse('${b['date']}');
      if (d != null) out[DateTime(d.year, d.month, d.day)] = b['reason'] as String?;
    }
    return out;
  }

  /// Blocks up to 60 days per call. Past dates are rejected.
  static Future<void> addBlocks(List<DateTime> days, {String? reason}) =>
      _c.post('/partners/me/blocks', body: {'dates': [for (final d in days) apiDate(d)], 'reason': ?reason});

  static Future<void> removeBlock(DateTime day) => _c.delete('/partners/me/blocks/${apiDate(day)}');

  /// My main packages with what's in them, hidden ones too.
  static Future<Catalogue> myPackageGroups() async {
    final r = await _c.get('/partners/me/package-groups');
    return catalogueFrom([for (final g in r.list) if (g is Map<String, dynamic>) g]);
  }

  static Future<PackageGroup> createPackageGroup(PackageGroup g) async =>
      packageGroupFromJson((await _c.post('/partners/me/package-groups', body: packageGroupToJson(g))).map);

  /// Sends only what changed since [old].
  static Future<PackageGroup> updatePackageGroup(PackageGroup g, PackageGroup old) async {
    final body = packageGroupToJson(g, old: old);
    if (body.isEmpty) return old;
    return packageGroupFromJson((await _c.patch('/partners/me/package-groups/${g.id}', body: body)).map);
  }

  /// 409 GROUP_NOT_EMPTY while sub packages or add-ons are still in it.
  static Future<void> deletePackageGroup(String id) => _c.delete('/partners/me/package-groups/$id');

  static Future<List<Package>> myPackages() async {
    final r = await _c.get('/partners/me/packages');
    return [for (final p in r.list) if (p is Map<String, dynamic>) packageFromJson(p)];
  }

  static Future<Package> createPackage(Package p) async =>
      packageFromJson((await _c.post('/partners/me/packages', body: packageToJson(p))).map);

  static Future<Package> updatePackage(Package p, {Package? old}) async =>
      packageFromJson((await _c.patch('/partners/me/packages/${p.id}', body: packageToJson(p, old: old))).map);

  static Future<void> deletePackage(String id) => _c.delete('/partners/me/packages/$id');

  static Future<List<AddOn>> myAddOns() async {
    final r = await _c.get('/partners/me/addons');
    return [for (final a in r.list) if (a is Map<String, dynamic>) addOnFromJson(a)];
  }

  static Future<AddOn> createAddOn(AddOn a) async =>
      addOnFromJson((await _c.post('/partners/me/addons', body: addOnToJson(a))).map);

  static Future<AddOn> updateAddOn(AddOn a, {bool clearDescription = false, AddOn? old}) async => addOnFromJson(
      (await _c.patch('/partners/me/addons/${a.id}', body: addOnToJson(a, clearDescription: clearDescription, old: old))).map);

  static Future<void> deleteAddOn(String id) => _c.delete('/partners/me/addons/$id');

  // ───────────────────────── Discovery (public) ─────────────────────────

  /// The whole home screen in one call; also the raw JSON, for the cache.
  static Future<(HomeFeed, Map<String, dynamic>)> home({String? city, required String lang}) async {
    final r = await _c.get('/home', auth: false, query: {'city': city, 'lang': lang});
    return (HomeFeed.fromJson(r.map), r.map);
  }

  /// Active categories, in display order.
  static Future<List<ServiceCategory>> categories({String? city, required String lang, VendorType? type}) async {
    final r = await _c.get('/categories', auth: false, query: {
      'city': city,
      'lang': lang,
      'type': type == null ? null : partnerTypeToApi(type),
    });
    return ServiceCategory.listFrom(r.list);
  }

  static Future<List<AppCity>> cities() async => [for (final c in (await _c.get('/cities', auth: false)).list) ?AppCity.fromJson(c)];

  /// Autocomplete; [q] needs two characters or more.
  static Future<Suggestions> suggest(String q, {String? city, required String lang}) async =>
      Suggestions.fromJson((await _c.get('/search/suggest', auth: false, query: {'q': q, 'city': city, 'lang': lang})).map);

  /// One page of live partners.
  static Future<PartnersPage> partnersPage(PartnerQuery q, {String? city, int page = 1, int limit = 20}) async {
    final r = await _c.get('/partners', auth: false, query: {...q.toQuery(), 'city': city, 'page': page, 'limit': limit});
    return PartnersPage(
      [for (final v in r.list) if (v is Map<String, dynamic>) vendorFromJson(v)],
      r.totalPages,
      (r.meta?['total'] as num?)?.toInt(),
    );
  }

  /// Every live partner in the city, all pages.
  static Future<List<Vendor>> partners({String? city}) async {
    final out = <Vendor>[];
    var page = 1;
    var pages = 1;
    do {
      final r = await partnersPage(const PartnerQuery(sort: PartnerSort.rating), city: city, page: page, limit: 100);
      out.addAll(r.partners);
      pages = r.totalPages;
      page++;
    } while (page <= pages && page <= 20);
    return out;
  }

  static Future<(Vendor, Catalogue)> partner(String id) async {
    final r = await _c.get('/partners/$id', auth: false);
    final m = _unwrapPartner(r.map);
    return (vendorFromJson(m), catalogueFromJson(m));
  }

  /// Bookable days (and free hours for studios), up to 92 days.
  static Future<List<DayAvailability>> availability(String id, DateTime from, DateTime to) async {
    final r = await _c.get('/partners/$id/availability', auth: false, query: {'from': apiDate(from), 'to': apiDate(to)});
    final raw = r.map['days'] as List? ?? const [];
    return [for (final d in raw) ?dayAvailabilityFromJson(d)];
  }

  static Future<ApiSearchResult> search(String q, {String? city, String? lang}) async {
    final r = await _c.get('/search', auth: false, query: {'q': q, 'city': city, 'lang': lang});
    final m = r.map;

    List<Vendor> group(List<String> keys) {
      for (final k in keys) {
        final v = m[k];
        if (v is List) return [for (final e in v) if (e is Map<String, dynamic>) vendorFromJson(e)];
      }
      return const [];
    }

    final byKey = {
      'studios': (VendorType.studio, group(const ['studios'])),
      'freelancers': (VendorType.photographer, group(const ['freelancers', 'photographers'])),
      'creators': (VendorType.creator, group(const ['creators'])),
    };
    final groupOrder = [for (final g in (m['group_order'] as List? ?? const [])) '$g'];
    final order = <String>[for (final g in groupOrder) if (byKey.containsKey(g)) g];
    for (final k in byKey.keys) {
      if (!order.contains(k)) order.add(k);
    }
    final pIndex = groupOrder.where((g) => g == 'packages' || byKey.containsKey(g)).toList().indexOf('packages');

    final hits = <ApiPackageHit>[];
    for (final h in (m['packages'] as List? ?? const [])) {
      if (h is! Map<String, dynamic>) continue;
      final pkgJson = h;
      final partnerJson = h['partner'] as Map<String, dynamic>? ?? const {};
      final part = h['matched_part'];
      hits.add(ApiPackageHit(
        vendorFromJson(partnerJson),
        packageFromJson(pkgJson),
        part is Map<String, dynamic> ? subPackageFromJson(part) : null,
        (h['display_price'] as num?)?.toInt(),
      ));
    }
    return ApiSearchResult(hits, {for (final k in order) byKey[k]!.$1: byKey[k]!.$2}, pIndex < 0 ? 0 : pIndex);
  }

  /// Saved partner ids (customers).
  static Future<List<Vendor>> favourites() async {
    final r = await _c.get('/me/favourites');
    return [
      for (final f in r.list)
        if (f is Map<String, dynamic>) vendorFromJson(f['partner'] is Map<String, dynamic> ? f['partner'] as Map<String, dynamic> : f),
    ];
  }

  static Future<void> addFavourite(String partnerId) => _c.put('/me/favourites/$partnerId');
  static Future<void> removeFavourite(String partnerId) => _c.delete('/me/favourites/$partnerId');

  // ───────────────────────── Bookings & payments ─────────────────────────

  /// Price and availability check. Nothing is held.
  static Future<BookingQuote> quote(BookingRequest r) async =>
      quoteFromJson((await _c.post('/bookings/quote', auth: false, body: bookingRequestToJson(r))).map);

  /// Holds the time for 10 minutes and returns the order to pay.
  static Future<(Booking, PaymentOrder)> createBooking(BookingRequest r) async {
    final m = (await _c.post('/bookings', body: bookingRequestToJson(r, details: true))).map;
    return (
      bookingFromJson(m['booking'] as Map<String, dynamic>? ?? const {}),
      paymentOrderFromJson(m['payment'] as Map<String, dynamic>? ?? const {}),
    );
  }

  /// After Razorpay Checkout succeeds. Safe to call more than once.
  static Future<Booking> verifyPayment({required String orderId, required String paymentId, required String signature}) =>
      _booking(_c.post('/payments/verify', body: {
        'razorpay_order_id': orderId,
        'razorpay_payment_id': paymentId,
        'razorpay_signature': signature,
      }));

  /// Only when the server runs in mock payment mode.
  static Future<Booking> mockPay(String orderId, {required bool success}) =>
      _booking(_c.post('/payments/mock/pay', body: {'order_id': orderId, 'outcome': success ? 'success' : 'failure'}));

  /// Every booking of the signed-in client or partner, all pages.
  static Future<List<Booking>> bookings({String scope = 'all'}) async {
    final out = <String, Booking>{};
    var page = 1;
    var pages = 1;
    do {
      final r = await _c.get('/bookings', query: {'scope': scope, 'page': page, 'limit': 50});
      for (final b in r.list) {
        if (b is! Map<String, dynamic>) continue;
        final x = bookingFromJson(b);
        out[x.id] = x;
      }
      pages = r.totalPages;
      page++;
    } while (page <= pages && page <= 20);
    return out.values.toList();
  }

  static Future<Booking> booking(String id) => _booking(_c.get('/bookings/$id'));
  static Future<Booking> acceptBooking(String id) => _booking(_c.post('/bookings/$id/accept'));
  static Future<Booking> completeBooking(String id) => _booking(_c.post('/bookings/$id/complete'));
  static Future<Booking> declineBooking(String id, {String? reason}) =>
      _booking(_c.post('/bookings/$id/decline', body: {'reason': ?reason}));
  static Future<Booking> cancelBooking(String id, {String? reason}) =>
      _booking(_c.post('/bookings/$id/cancel', body: {'reason': ?reason}));
  static Future<Booking> rescheduleBooking(String id, List<DateTime> dates, {int? startHour}) =>
      _booking(_c.post('/bookings/$id/reschedule', body: {'dates': [for (final d in dates) apiDate(d)], 'start_hour': ?startHour}));
  static Future<Booking> reviewBooking(String id, {required int rating, required String text}) =>
      _booking(_c.post('/bookings/$id/review', body: {'rating': rating, if (text.isNotEmpty) 'text': text}));

  static Future<Uint8List> invoice(String id) => _c.getBytes('/bookings/$id/invoice');

  /// What Art Crew owes now, and the transfers already sent (paged).
  static Future<PartnerPayouts> payouts({int page = 1, int limit = 20}) async {
    final r = await _c.get('/partners/me/payouts', query: {'page': page, 'limit': limit});
    return partnerPayoutsFromJson(r.map, meta: r.meta, page: page);
  }

  static Future<PayoutDetail> payoutDetail(String id) async {
    final r = await _c.get('/partners/me/payouts/$id');
    return PayoutDetail.fromJson(_unwrap(r.map, 'payout'));
  }

  static Future<MonthEarnings> earnings(DateTime month) async {
    final r = await _c.get('/partners/me/earnings', query: {'month': apiDate(month).substring(0, 7)});
    return monthEarningsFromJson(r.map);
  }

  /// `GET /partners/me/earnings/summary` (PAYMENTS_APP_API.md B2).
  static Future<PartnerEarningsSummary> earningsSummary() async {
    final r = await _c.get('/partners/me/earnings/summary');
    return PartnerEarningsSummary.fromJson(r.map);
  }

  /// `GET /partners/me/transactions` (PAYMENTS_APP_API.md B3).
  static Future<PartnerTransactionPage> partnerTransactions({
    PartnerPayoutStatus? payoutStatus,
    DateTime? from,
    DateTime? to,
    int page = 1,
    int limit = 20,
  }) async {
    final r = await _c.get('/partners/me/transactions', query: {
      if (payoutStatus != null) 'payout_status': payoutStatus.api,
      if (from != null) 'from': apiDate(from),
      if (to != null) 'to': apiDate(to),
      'page': page,
      'limit': limit,
    });
    final raw = r.data is List ? r.list : (r.map['transactions'] as List? ?? r.list);
    return PartnerTransactionPage(
      [for (final x in raw) if (x is Map<String, dynamic>) PartnerTransaction.fromJson(x)],
      (r.meta?['page'] as num?)?.toInt() ?? page,
      r.totalPages,
      (r.meta?['total'] as num?)?.toInt() ?? raw.length,
    );
  }

  /// `GET /partners/me/statements?month=&format=json` (PAYMENTS_APP_API.md B6).
  static Future<MonthlyStatement> monthlyStatementJson(String month) async {
    final r = await _c.get('/partners/me/statements', query: {'month': month, 'format': 'json'});
    return MonthlyStatement.fromJson(r.map);
  }

  /// `GET /partners/me/statements?month=&format=pdf|xlsx` (with Bearer auth).
  static Future<({Uint8List bytes, String? filename})> monthlyStatementFile(String month, {required String format}) =>
      _c.getFile('/partners/me/statements', query: {'month': month, 'format': format});

  // ───────────────────────── Client Payments & Refunds ─────────────────────────

  /// `GET /me/payments/summary` (PAYMENTS_APP_API.md A2).
  static Future<ClientPaymentsSummary> clientPaymentsSummary() async {
    final r = await _c.get('/me/payments/summary');
    return ClientPaymentsSummary.fromJson(r.map);
  }

  /// `GET /me/payments` (PAYMENTS_APP_API.md A2).
  static Future<ClientPaymentsPage> clientPayments({
    PaymentKind? kind,
    String? status,
    DateTime? from,
    DateTime? to,
    int page = 1,
    int limit = 20,
  }) async {
    final r = await _c.get('/me/payments', query: {
      if (kind != null) 'kind': kind.api,
      if (status != null && status.isNotEmpty) 'status': status,
      if (from != null) 'from': apiDate(from),
      if (to != null) 'to': apiDate(to),
      'page': page,
      'limit': limit,
    });
    return _paymentsPage(r, page);
  }

  /// `GET /me/refunds` (PAYMENTS_APP_API.md A4).
  static Future<ClientPaymentsPage> clientRefunds({
    String? status,
    DateTime? from,
    DateTime? to,
    int page = 1,
    int limit = 20,
  }) async {
    final r = await _c.get('/me/refunds', query: {
      if (status != null && status.isNotEmpty) 'status': status,
      if (from != null) 'from': apiDate(from),
      if (to != null) 'to': apiDate(to),
      'page': page,
      'limit': limit,
    });
    return _paymentsPage(r, page);
  }

  static ClientPaymentsPage _paymentsPage(ApiResponse r, int page) {
    final raw = r.data is List ? r.list : (r.map['payments'] as List? ?? r.map['refunds'] as List? ?? r.list);
    return ClientPaymentsPage(
      [for (final x in raw) if (x is Map<String, dynamic>) ClientPaymentItem.fromJson(x)],
      (r.meta?['page'] as num?)?.toInt() ?? page,
      r.totalPages,
      (r.meta?['total'] as num?)?.toInt() ?? raw.length,
    );
  }

  /// `GET /me/payments/{id}` (PAYMENTS_APP_API.md A6).
  static Future<ClientPaymentItem> clientPayment(String id) async {
    final r = await _c.get('/me/payments/$id');
    return ClientPaymentItem.fromJson(_unwrap(r.map, 'payment'));
  }

  /// `GET /payments/{id}/receipt` (PAYMENTS_APP_API.md A5, sends Bearer auth).
  static Future<({Uint8List bytes, String? filename})> paymentReceipt(String id, {String? receiptUrl}) {
    var path = '/payments/$id/receipt';
    if (receiptUrl != null && receiptUrl.isNotEmpty) {
      final raw = receiptUrl.startsWith('http') ? Uri.parse(receiptUrl).path : receiptUrl;
      const prefix = '/api/v1';
      path = raw.startsWith(prefix) ? raw.substring(prefix.length) : raw;
      if (!path.startsWith('/')) path = '/$path';
    }
    return _c.getFile(path);
  }

  /// One page of a partner's reviews, newest first, and whether more follow.
  static Future<(List<Review>, bool more)> partnerReviews(String partnerId, {int page = 1}) async {
    final r = await _c.get('/partners/$partnerId/reviews', auth: false, query: {'page': page, 'limit': 20});
    return ([for (final x in r.list) if (x is Map<String, dynamic>) reviewFromJson(x)], page < r.totalPages);
  }

  // ───────────────────────── Reviews: replies & reports (Set 5) ─────────────────────────

  static Future<({List<Review> items, int page, int totalPages, int total})> myReviews({
    bool? replied,
    int page = 1,
    int limit = 20,
  }) async {
    final r = await _c.get('/partners/me/reviews', query: {
      if (replied != null) 'replied': replied ? 'true' : 'false',
      'page': page,
      'limit': limit,
    });
    final raw = r.data is List ? r.list : (r.map['reviews'] as List? ?? r.list);
    return (
      items: [for (final x in raw) if (x is Map<String, dynamic>) reviewFromJson(x)],
      page: (r.meta?['page'] as num?)?.toInt() ?? page,
      totalPages: r.totalPages,
      total: (r.meta?['total'] as num?)?.toInt() ?? raw.length,
    );
  }

  static Future<Review> replyReview(String reviewId, String text) async =>
      reviewFromJson((await _c.post('/reviews/$reviewId/reply', body: {'text': text.trim()})).map);

  static Future<Review> editReviewReply(String reviewId, String text) async =>
      reviewFromJson((await _c.patch('/reviews/$reviewId/reply', body: {'text': text.trim()})).map);

  static Future<Review> deleteReviewReply(String reviewId) async =>
      reviewFromJson((await _c.delete('/reviews/$reviewId/reply')).map);

  static Future<void> reportReview(String reviewId, {required String reason, String? note}) async {
    final n = note?.trim();
    await _c.post('/reviews/$reviewId/report', body: {
      'reason': reason,
      if (n != null && n.isNotEmpty) 'note': n,
    });
  }

  // ───────────────────────── Chat before booking & Shortlists (Set 5) ─────────────────────────

  /// `GET /enquiries/{id}/thread`: creates or returns the pre-booking enquiry chat.
  static Future<ChatThread> enquiryThread(String enquiryId) async =>
      chatThreadFromJson((await _c.get('/enquiries/$enquiryId/thread')).map);

  static Future<List<Shortlist>> myShortlists() async {
    final r = await _c.get('/me/shortlists');
    final raw = r.data is List ? r.list : (r.map['shortlists'] as List? ?? r.list);
    return [for (final x in raw) if (x is Map<String, dynamic>) Shortlist.fromJson(x)];
  }

  static Future<Shortlist> createShortlist({required String name, DateTime? eventDate, String? category}) async {
    final r = await _c.post('/me/shortlists', body: {
      'name': name.trim(),
      if (eventDate != null) 'event_date': apiDate(eventDate),
      if (category != null && category.trim().isNotEmpty) 'category': category.trim(),
    });
    return Shortlist.fromJson(_unwrap(r.map, 'shortlist'));
  }

  static Future<Shortlist> shortlist(String id) async =>
      Shortlist.fromJson(_unwrap((await _c.get('/me/shortlists/$id')).map, 'shortlist'));

  static Future<Shortlist> updateShortlist(
    String id, {
    String? name,
    DateTime? eventDate,
    bool clearDate = false,
    String? category,
    bool clearCategory = false,
  }) async {
    final r = await _c.patch('/me/shortlists/$id', body: {
      if (name != null) 'name': name.trim(),
      if (clearDate) 'event_date': null else if (eventDate != null) 'event_date': apiDate(eventDate),
      if (clearCategory) 'category': null else if (category != null) 'category': category.trim(),
    });
    return Shortlist.fromJson(_unwrap(r.map, 'shortlist'));
  }

  static Future<void> deleteShortlist(String id) => _c.delete('/me/shortlists/$id');

  static Future<Shortlist> addShortlistPartner(String shortlistId, String partnerId, {String? note}) async {
    final r = await _c.put('/me/shortlists/$shortlistId/partners/$partnerId', body: {
      if (note != null) 'note': note.trim(),
    });
    return Shortlist.fromJson(_unwrap(r.map, 'shortlist'));
  }

  static Future<Shortlist> removeShortlistPartner(String shortlistId, String partnerId) async {
    final r = await _c.delete('/me/shortlists/$shortlistId/partners/$partnerId');
    return Shortlist.fromJson(_unwrap(r.map, 'shortlist'));
  }

  static Future<ShortlistShare> shareShortlist(String shortlistId) async {
    final r = await _c.post('/me/shortlists/$shortlistId/share');
    return ShortlistShare.fromJson(_unwrap(r.map, 'share'));
  }

  static Future<void> unshareShortlist(String shortlistId) => _c.delete('/me/shortlists/$shortlistId/share');

  static Future<PublicShortlist> publicShortlist(String code, {String? voterKey}) async {
    final r = await _c.get('/public/shortlists/$code', auth: false, query: {
      if (voterKey != null && voterKey.isNotEmpty) 'voter_key': voterKey,
    });
    return PublicShortlist.fromJson(r.map);
  }

  static Future<PublicShortlist> votePublicShortlist(
    String code, {
    required String partnerId,
    required String voterKey,
    required String voterName,
    required String vote,
    String? comment,
  }) async {
    final c = comment?.trim();
    final r = await _c.post('/public/shortlists/$code/votes', auth: false, body: {
      'partner_id': partnerId,
      'voter_key': voterKey,
      'voter_name': voterName.trim(),
      'vote': vote,
      if (c != null && c.isNotEmpty) 'comment': c,
    });
    return PublicShortlist.fromJson(r.map);
  }

  static Future<Booking> _booking(Future<ApiResponse> call) async {
    final m = (await call).map;
    final b = m['booking'];
    return bookingFromJson(b is Map<String, dynamic> ? b : m);
  }

  // ───────────────────────── KYC (Phase 4) ─────────────────────────

  /// GET /partners/me/kyc. Numbers come back masked, documents without links.
  static Future<KycStatus> myKyc() async => kycStatusFromJson((await _c.get('/partners/me/kyc')).map);

  /// Uploads one document to private storage and returns its `key`.
  ///
  /// POST /partners/me/kyc/uploads → PUT the raw bytes to `upload_url` with
  /// exactly the returned headers and no Authorization header. There is no
  /// public URL: only the key is kept.
  static Future<String> uploadKycDocument(KycDocType type, List<int> bytes) async {
    if (bytes.length > kycMaxBytes) {
      throw const ApiException(status: 422, code: 'FILE_TOO_LARGE', message: 'Pick a file under 10 MB.');
    }
    final contentType = kycContentTypeOf(bytes);
    final r = await _c.post('/partners/me/kyc/uploads', body: {
      'doc_type': type.api,
      'content_type': contentType,
      'size_bytes': bytes.length,
    });
    final t = kycUploadTicketFromJson(r.map);
    await _c.putBytes(t.uploadUrl, bytes, t.headers['Content-Type'] ?? contentType, headers: t.headers);
    return t.key;
  }

  /// POST /partners/me/kyc. The status becomes `pending`.
  static Future<KycStatus> submitKyc(KycSubmission s) async =>
      kycStatusFromJson((await _c.post('/partners/me/kyc', body: s.toJson())).map);

  /// GET /admin/kyc (admin, support). Pending: oldest first; otherwise newest.
  static Future<KycQueuePage> adminKycQueue({KycState status = KycState.pending, String? q, int page = 1, int limit = 20}) async {
    final r = await _c.get('/admin/kyc', query: {'status': status.api, 'q': q, 'page': page, 'limit': limit});
    return KycQueuePage(
      [for (final x in r.list) if (x is Map<String, dynamic>) kycQueueItemFromJson(x)],
      (r.meta?['page'] as num?)?.toInt() ?? page,
      r.totalPages,
      (r.meta?['total'] as num?)?.toInt() ?? r.list.length,
    );
  }

  /// GET /admin/kyc/{id}: full PAN and account number, and `view_url`s that
  /// work for `view_expires_in` seconds. Every call is audit-logged.
  static Future<KycSubmissionDetail> adminKyc(String id) async =>
      kycSubmissionFromJson((await _c.get('/admin/kyc/$id')).map, fetchedAt: DateTime.now());

  /// Admin only. Partner becomes verified; `pending_kyc` partners go live.
  static Future<KycSubmissionDetail> approveKyc(String id) async =>
      kycSubmissionFromJson((await _c.post('/admin/kyc/$id/approve')).map, fetchedAt: DateTime.now());

  /// Admin only. [reason] (5–500 chars) is shown to the partner as written.
  static Future<KycSubmissionDetail> rejectKyc(String id, String reason) async =>
      kycSubmissionFromJson((await _c.post('/admin/kyc/$id/reject', body: {'reason': reason.trim()})).map, fetchedAt: DateTime.now());

  /// `kyc` from GET /admin/partners/{id}: status plus the submission to open.
  static Future<PartnerKycRef> adminPartnerKyc(String partnerId) async {
    final r = await _c.get('/admin/partners/$partnerId');
    final m = r.map;
    return partnerKycFromJson(m['kyc'] ?? _unwrapPartner(m)['kyc']) ?? const PartnerKycRef(KycState.notSubmitted, null);
  }

  // ───────────────────────── Notifications (Phase 5) ─────────────────────────

  /// GET /notifications, newest first. `meta.unread` is the bell badge.
  static Future<NotificationPage> notifications({bool unreadOnly = false, int page = 1, int limit = 20}) async {
    final r = await _c.get('/notifications', query: {'unread': unreadOnly ? 'true' : null, 'page': page, 'limit': limit});
    return NotificationPage(
      [for (final j in r.list) if (j is Map<String, dynamic>) notificationFromJson(j)],
      (r.meta?['page'] as num?)?.toInt() ?? page,
      r.totalPages,
      (r.meta?['unread'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<void> readNotification(String id) => _c.post('/notifications/$id/read');
  static Future<int> readAllNotifications() async => ((await _c.post('/notifications/read-all')).map['updated'] as num?)?.toInt() ?? 0;

  // ───────────────────────── Chat (Phase 5) ─────────────────────────

  /// The "Chat" button on a booking: returns the chat, creating it if needed.
  /// 409 CHAT_NOT_AVAILABLE before the advance is paid.
  static Future<ChatThread> bookingThread(String bookingId) async =>
      chatThreadFromJson((await _c.get('/bookings/$bookingId/thread')).map);

  static Future<ThreadPage> threads({int page = 1, int limit = 20}) async {
    final r = await _c.get('/threads', query: {'page': page, 'limit': limit});
    return ThreadPage(
      [for (final j in r.list) if (j is Map<String, dynamic>) chatThreadFromJson(j)],
      (r.meta?['page'] as num?)?.toInt() ?? page,
      r.totalPages,
      (r.meta?['unread_total'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<ChatThread> thread(String id) async => chatThreadFromJson((await _c.get('/threads/$id')).map);

  /// Newest first. Pass [before] = `created_at` of the oldest message you have.
  static Future<MessagePage> messages(String threadId, {DateTime? before, int limit = 30}) async {
    final r = await _c.get('/threads/$threadId/messages', query: {
      'before': before?.toUtc().toIso8601String(),
      'limit': limit,
    });
    return MessagePage(
      [for (final j in r.list) if (j is Map<String, dynamic>) chatMessageFromJson(j, threadId: threadId)],
      r.meta?['has_more'] == true,
    );
  }

  static Future<ChatMessage> sendText(String threadId, String text) async =>
      chatMessageFromJson((await _c.post('/threads/$threadId/messages', body: {'text': text})).map, threadId: threadId);

  static Future<ChatMessage> sendImage(String threadId, String key) async =>
      chatMessageFromJson((await _c.post('/threads/$threadId/messages', body: {'image_key': key})).map, threadId: threadId);

  /// Upload ticket → PUT the bytes (no auth header) → the `key` to send.
  /// The type is read from the bytes, never the file name.
  static Future<String> uploadChatPhoto(String threadId, List<int> bytes) async {
    if (bytes.length > 10 * 1024 * 1024) {
      throw const ApiException(status: 422, code: 'FILE_TOO_LARGE', message: 'Pick a photo under 10 MB.');
    }
    final type = imageTypeOf(bytes);
    final r = await _c.post('/threads/$threadId/uploads', body: {'content_type': type, 'size_bytes': bytes.length});
    final t = chatUploadFromJson(r.map);
    await _c.putBytes(t.uploadUrl, bytes, t.headers['Content-Type'] ?? type, headers: t.headers);
    return t.key;
  }

  static Future<DateTime?> markThreadRead(String threadId) async {
    final r = await _c.post('/threads/$threadId/read');
    return DateTime.tryParse('${r.map['read_at']}')?.toLocal();
  }

  // ───────────────────────── Masked calls (Phase 5) ─────────────────────────

  /// Rings the caller from Art Crew's number, then connects the other side.
  static Future<CallStart> callBooking(String bookingId) async =>
      callStartFromJson((await _c.post('/bookings/$bookingId/call')).map);

  // ───────────────────────── Enquiries & quotations ─────────────────────────

  /// POST /enquiries → one enquiry per partner, sharing a `group_id`.
  /// Errors: ENQUIRY_EXISTS / PARTNER_UNAVAILABLE (with `partner_ids`),
  /// FOREIGN_IMAGE, VALIDATION_ERROR, ENQUIRY_LIMIT.
  static Future<List<Enquiry>> sendEnquiry(EnquiryRequest req) async {
    final r = await _c.post('/enquiries', body: req.toJson());
    final raw = r.data is List ? r.list : (r.map['enquiries'] as List? ?? r.list);
    return [for (final e in raw) if (e is Map<String, dynamic>) enquiryFromJson(e)];
  }

  /// GET /me/enquiries, latest activity first.
  static Future<EnquiryPage<Enquiry>> myEnquiries({String? status, int page = 1, int limit = 50}) async {
    final r = await _c.get('/me/enquiries', query: {'status': status, 'page': page, 'limit': limit});
    return EnquiryPage([for (final e in r.list) if (e is Map<String, dynamic>) enquiryFromJson(e)], page, r.totalPages);
  }

  /// GET /enquiries/{id} (client): the enquiry plus every quotation.
  static Future<Enquiry> enquiry(String id) async => enquiryFromJson((await _c.get('/enquiries/$id')).map);

  /// Only while open or quoted; otherwise 409.
  static Future<Enquiry> cancelEnquiry(String id, {String? reason}) async =>
      enquiryFromJson(_unwrap((await _c.post('/enquiries/$id/cancel', body: {'reason': ?reason})).map, 'enquiry'));

  static Future<Quotation> quotation(String id) async => quotationFromJson((await _c.get('/quotations/$id')).map, fallbackId: id);

  static Future<Uint8List> quotationPdf(String id) => _c.getBytes('/quotations/$id/pdf');

  /// 2–4 of the client's quotations, in the given order.
  static Future<List<Quotation>> compareQuotations(List<String> ids) async {
    final r = await _c.get('/me/quotations/compare', query: {'ids': ids.join(',')});
    final raw = r.data is List ? r.list : (r.map['quotations'] as List? ?? r.list);
    return [
      for (final (i, q) in raw.indexed)
        if (q is Map<String, dynamic>) quotationFromJson(q, fallbackId: i < ids.length ? ids[i] : null),
    ];
  }

  /// Decline or negotiate: the partner sees [reason] and can revise.
  static Future<Quotation> rejectQuotation(String id, String reason) async =>
      quotationFromJson(_unwrap((await _c.post('/quotations/$id/reject', body: {'reason': reason})).map, 'quotation'), fallbackId: id);

  /// Holds the dates for 10 minutes and returns the order to pay.
  static Future<AcceptedQuote> acceptQuotation(String id) async {
    final m = (await _c.post('/quotations/$id/accept')).map;
    return AcceptedQuote(
      quotationFromJson(m['quotation'] as Map<String, dynamic>? ?? const {}, fallbackId: id),
      bookingFromJson(m['booking'] as Map<String, dynamic>? ?? const {}),
      paymentOrderFromJson(m['payment'] as Map<String, dynamic>? ?? const {}),
    );
  }

  // Partner side

  /// GET /partners/me/enquiries: the inbox, latest activity first.
  static Future<EnquiryPage<Enquiry>> partnerEnquiries({String? status, CrmStatus? crm, String? q, int page = 1, int limit = 50}) async {
    final r = await _c.get('/partners/me/enquiries', query: {
      'status': status,
      'crm_status': crm?.api,
      'q': q,
      'page': page,
      'limit': limit,
    });
    return EnquiryPage([for (final e in r.list) if (e is Map<String, dynamic>) enquiryFromJson(e)], page, r.totalPages);
  }

  /// The enquiry plus notes, follow-ups and quotation summaries.
  static Future<Enquiry> partnerEnquiry(String id) async => enquiryFromJson((await _c.get('/partners/me/enquiries/$id')).map);

  static Future<void> setCrmStatus(String id, CrmStatus s) => _c.patch('/partners/me/enquiries/$id', body: {'crm_status': s.api});

  static Future<void> addEnquiryNote(String id, String note) => _c.post('/partners/me/enquiries/$id/notes', body: {'note': note});

  /// [dueAt] must be in the future; a `followup_due` push arrives then, once.
  static Future<void> addFollowup(String id, DateTime dueAt, {String? note}) => _c.post(
        '/partners/me/enquiries/$id/followups',
        body: {'due_at': istIso(dueAt), if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
      );

  static Future<void> completeFollowup(String id, String followupId) =>
      _c.post('/partners/me/enquiries/$id/followups/$followupId/done');

  /// The client sees [reason]; any sent quotation is withdrawn.
  static Future<void> declineEnquiry(String id, String reason) =>
      _c.post('/partners/me/enquiries/$id/decline', body: {'reason': reason});

  static Future<Quotation> createQuotation(String enquiryId, QuotationDraft d) async =>
      quotationFromJson(_unwrap((await _c.post('/quotations', body: d.toCreateJson(enquiryId))).map, 'quotation'));

  /// Send only what changes. An expired quotation is renewed with a new `valid_until`.
  static Future<Quotation> reviseQuotation(String id, Map<String, dynamic> changes) async =>
      quotationFromJson(_unwrap((await _c.patch('/quotations/$id', body: changes)).map, 'quotation'), fallbackId: id);

  /// Only while sent. The enquiry goes back to open.
  static Future<Quotation> withdrawQuotation(String id) async =>
      quotationFromJson(_unwrap((await _c.post('/quotations/$id/withdraw')).map, 'quotation'), fallbackId: id);

  static Future<EnquiryPage<PartnerCustomer>> customers({String? q, int page = 1, int limit = 50}) async {
    final r = await _c.get('/partners/me/customers', query: {'q': q, 'page': page, 'limit': limit});
    return EnquiryPage([for (final c in r.list) if (c is Map<String, dynamic>) partnerCustomerFromJson(c)], page, r.totalPages);
  }

  // ───────────────────────── Help & Support ─────────────────────────

  /// `POST /tickets/uploads`: request pre-signed PUT links (up to 5 files, 10 MB each).
  static Future<List<TicketUploadSlot>> ticketUploadSlots(List<({String contentType, int sizeBytes})> files) async {
    final r = await _c.post('/tickets/uploads', body: {
      'files': [
        for (final f in files) {'content_type': f.contentType, 'size_bytes': f.sizeBytes},
      ],
    });
    return [for (final s in r.list) if (s is Map<String, dynamic>) ticketUploadSlotFromJson(s)];
  }

  /// Validates, requests upload slots, PUTs raw bytes (without auth header), and returns keys.
  static Future<List<String>> uploadTicketAttachments(List<({List<int> bytes, String contentType})> files) async {
    if (files.isEmpty) return const [];
    if (files.length > supportMaxAttachments) {
      throw const ApiException(status: 422, code: 'INVALID_ATTACHMENTS', message: 'You can attach up to 5 files per message.');
    }
    final specs = <({String contentType, int sizeBytes})>[];
    for (final f in files) {
      if (f.bytes.length > supportMaxFileBytes) {
        throw const ApiException(status: 422, code: 'FILE_TOO_LARGE', message: 'Each file must be under 10 MB.');
      }
      final ct = supportContentTypeOf(f.bytes);
      specs.add((contentType: ct, sizeBytes: f.bytes.length));
    }
    final slots = await ticketUploadSlots(specs);
    if (slots.length != files.length) {
      throw const ApiException(status: 500, code: 'SERVER_ERROR', message: 'Could not prepare attachment uploads.');
    }
    final keys = <String>[];
    for (var i = 0; i < files.length; i++) {
      final slot = slots[i];
      await _c.putBytes(
        slot.uploadUrl,
        files[i].bytes,
        slot.headers['Content-Type'] ?? specs[i].contentType,
        headers: slot.headers,
      );
      keys.add(slot.key);
    }
    return keys;
  }

  /// `POST /tickets`: raise a ticket (201 with full ticket).
  static Future<SupportTicket> createTicket({
    required TicketCategory category,
    required String subject,
    required String description,
    String? bookingId,
    List<String> attachments = const [],
  }) async {
    final r = await _c.post('/tickets', body: {
      'category': category.api,
      'subject': subject.trim(),
      'description': description.trim(),
      if (bookingId != null && bookingId.isNotEmpty) 'booking_id': bookingId,
      if (attachments.isNotEmpty) 'attachments': attachments,
    });
    return supportTicketFromJson(_unwrap(r.map, 'ticket'), fetchedAt: DateTime.now());
  }

  /// `GET /me/tickets`: list user's tickets, newest activity first.
  static Future<TicketPage> myTickets({TicketStatus? status, int page = 1, int limit = 20}) async {
    final r = await _c.get('/me/tickets', query: {
      if (status != null) 'status': status.api,
      'page': page,
      'limit': limit,
    });
    final raw = r.data is List ? r.list : (r.map['tickets'] as List? ?? r.list);
    return TicketPage(
      [for (final t in raw) if (t is Map<String, dynamic>) supportTicketFromJson(t)],
      (r.meta?['page'] as num?)?.toInt() ?? page,
      r.totalPages,
      (r.meta?['total'] as num?)?.toInt() ?? raw.length,
    );
  }

  /// `GET /tickets/{id}`: full conversation (oldest first). Marks support replies read.
  static Future<SupportTicket> ticket(String id) async {
    final r = await _c.get('/tickets/$id');
    return supportTicketFromJson(_unwrap(r.map, 'ticket'), fetchedAt: DateTime.now());
  }

  /// `POST /tickets/{id}/messages`: reply (reopens a solved ticket).
  static Future<SupportTicket> replyTicket(String id, {String? body, List<String> attachments = const []}) async {
    final trimmed = body?.trim();
    final r = await _c.post('/tickets/$id/messages', body: {
      if (trimmed != null && trimmed.isNotEmpty) 'body': trimmed,
      if (attachments.isNotEmpty) 'attachments': attachments,
    });
    return supportTicketFromJson(_unwrap(r.map, 'ticket'), fetchedAt: DateTime.now());
  }

  /// `POST /tickets/{id}/close`: close ticket ("My problem is fixed").
  static Future<SupportTicket> closeTicket(String id) async {
    final r = await _c.post('/tickets/$id/close');
    return supportTicketFromJson(_unwrap(r.map, 'ticket'), fetchedAt: DateTime.now());
  }

  /// `POST /tickets/{id}/reopen`: reopen within 7 days of being solved.
  static Future<SupportTicket> reopenTicket(String id, {String? reason}) async {
    final trimmed = reason?.trim();
    final r = await _c.post('/tickets/$id/reopen', body: {
      if (trimmed != null && trimmed.isNotEmpty) 'reason': trimmed,
    });
    return supportTicketFromJson(_unwrap(r.map, 'ticket'), fetchedAt: DateTime.now());
  }

  /// `POST /tickets/{id}/feedback`: rate support 1–5 with optional comment.
  static Future<SupportTicket> rateTicket(String id, {required int rating, String? comment}) async {
    final trimmed = comment?.trim();
    final r = await _c.post('/tickets/$id/feedback', body: {
      'rating': rating,
      if (trimmed != null && trimmed.isNotEmpty) 'comment': trimmed,
    });
    return supportTicketFromJson(_unwrap(r.map, 'ticket'), fetchedAt: DateTime.now());
  }

  // ───────────────────────── Disputes ─────────────────────────

  /// `POST /bookings/{id}/disputes`: report a problem with a paid booking (201).
  static Future<BookingDispute> createDispute(
    String bookingId, {
    required DisputeCategory category,
    required String description,
  }) async {
    final r = await _c.post('/bookings/$bookingId/disputes', body: {
      'category': category.api,
      'description': description.trim(),
    });
    return bookingDisputeFromJson(_unwrap(r.map, 'dispute'));
  }

  /// `GET /disputes`: disputes on user's bookings, newest first.
  static Future<DisputePage> myDisputes({int page = 1, int limit = 20}) async {
    final r = await _c.get('/disputes', query: {'page': page, 'limit': limit});
    final raw = r.data is List ? r.list : (r.map['disputes'] as List? ?? r.list);
    return DisputePage(
      [for (final d in raw) if (d is Map<String, dynamic>) bookingDisputeFromJson(d)],
      page,
      r.totalPages,
      (r.meta?['total'] as num?)?.toInt() ?? raw.length,
    );
  }

  /// `GET /disputes/{id}`: fetch one dispute.
  static Future<BookingDispute> dispute(String id) async {
    final r = await _c.get('/disputes/$id');
    return bookingDisputeFromJson(_unwrap(r.map, 'dispute'));
  }

  // ───────────────────────── helpers ─────────────────────────

  /// Some actions return the object itself, others `{key: {...}}`.
  static Map<String, dynamic> _unwrap(Map<String, dynamic> m, String key) {
    final inner = m[key];
    return inner is Map<String, dynamic> ? inner : m;
  }

  /// Some endpoints return `{partner: {...}, packages, addons}`; others the partner itself.
  static Map<String, dynamic> _unwrapPartner(Map<String, dynamic> m) {
    final p = m['partner'];
    if (p is Map<String, dynamic>) {
      return {...p, if (m['packages'] != null) 'packages': m['packages'], if (m['addons'] != null) 'addons': m['addons'], if (m['package_groups'] != null) 'package_groups': m['package_groups'], if (m['portfolio_albums'] != null) 'portfolio_albums': m['portfolio_albums'], if (m['checklist'] != null) 'checklist': m['checklist']};
    }
    return m;
  }

  static String get _deviceName {
    try {
      // localHostname is "localhost" on Android, so name the platform instead.
      return Platform.isIOS ? 'iPhone' : 'Android phone';
    } catch (_) {
      return 'Android phone';
    }
  }
}

/// The image type from the file's first bytes. The picker re-encodes resized
/// photos as JPEG but keeps the original name (e.g. "scaled_1.png"), so the
/// extension can't be trusted; the server checks the real bytes. The same type
/// goes to POST /uploads and to the PUT's Content-Type.
String imageTypeOf(List<int> b) {
  bool at(int i, List<int> sig) => b.length >= i + sig.length && [for (var k = 0; k < sig.length; k++) b[i + k] == sig[k]].every((x) => x);
  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  if (at(4, const [0x66, 0x74, 0x79, 0x70])) return 'image/heic';
  // Not one of the four types the server accepts (e.g. GIF, BMP): say so
  // here instead of sending a guess the server will reject.
  throw const ApiException(
    status: 422,
    code: 'INVALID_IMAGE',
    message: 'Please choose a JPEG, PNG, WebP or HEIC photo.',
  );
}
