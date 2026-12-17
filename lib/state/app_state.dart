import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/api/api_client.dart';
import '../data/api/art_crew_api.dart';
import '../data/api/google_auth.dart';
import '../data/kyc.dart';
import '../data/models.dart';
import '../data/payment_gateway.dart';

/// Where the app should open after start-up.
enum Landing { auth, customer, partner, admin }

/// App-wide state. Screens read and write through this class only; every
/// read and write goes to the Art Crew API (Phases 1–4).
///
/// Chat, calls and notifications are later phases on the server: their
/// getters stay empty and the screens show "coming soon".
class AppState extends ChangeNotifier {
  AppState() {
    AppColors.dark = SchedulerBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    ApiClient.instance.onSessionExpired = _sessionExpired;
  }

  // ───────────────────────── Theme ─────────────────────────
  bool get dark => AppColors.dark;
  void toggleTheme() {
    AppColors.dark = !AppColors.dark;
    applySystemBars();
    notifyListeners();
  }

  // ───────────────────────── Session ─────────────────────────
  AuthConfig authConfig = const AuthConfig();
  Role? role;
  AppUser? user;
  String? partnerId;
  VendorType? _partnerType;
  PartnerStatus partnerStatus = PartnerStatus.draft;

  /// Fired when the refresh token is rejected; the app returns to the welcome screen.
  final sessionExpired = ValueNotifier<int>(0);

  String? get userAvatar => user?.avatar;
  bool get googleEnabled => authConfig.google && GoogleAuth.configured;

  /// Reads the stored session and the server's sign-in options.
  Future<Landing> bootstrap() async {
    final api = ApiClient.instance;
    await api.tokens.load();
    // Config is best-effort: the defaults (password, no OTP) are safe.
    unawaited(ArtCrewApi.authConfig().then((c) {
      authConfig = c;
      notifyListeners();
    }).catchError((_) {}));
    if (!api.tokens.hasSession) return Landing.auth;
    try {
      final me = await ArtCrewApi.me();
      await _signedIn(me);
      return _landing;
    } on ApiException catch (e) {
      if (e.isNetwork && api.tokens.hasSession) {
        // Offline at start: keep the session and retry on the next action.
        rethrow;
      }
      await api.tokens.clear();
      return Landing.auth;
    }
  }

  Future<void> refreshAuthConfig() async {
    try {
      authConfig = await ArtCrewApi.authConfig();
      notifyListeners();
    } catch (_) {}
  }

  /// Art Crew staff (admin, support) open the KYC review queue.
  bool get isStaff => user?.isStaff ?? false;

  /// Only admins may approve or reject; support can look.
  bool get isAdmin => user?.role == 'admin';

  Landing get _landing => isStaff
      ? Landing.admin
      : role == Role.vendor
          ? Landing.partner
          : Landing.customer;

  Future<void> _signedIn(AuthResult r) async {
    user = r.user;
    if (r.user.isStaff) {
      // Staff accounts have no client or partner data to load.
      role = Role.customer;
      notifyListeners();
    } else if (r.user.isPartner) {
      role = Role.vendor;
      partnerId = r.partnerId;
      _partnerType = r.partnerType;
      partnerStatus = r.partnerStatus ?? PartnerStatus.draft;
      notifyListeners();
      unawaited(loadBookings());
      unawaited(loadKyc().catchError((_) {}));
      await loadMyPartner();
    } else {
      role = Role.customer;
      notifyListeners();
      unawaited(loadVendors());
      unawaited(loadFavourites());
      unawaited(loadBookings());
      PaymentGateway.instance.attach();
    }
  }

  /// Email or phone + password, for clients and partners alike.
  Future<Landing> login(String identifier, String password) async {
    await _signedIn(await ArtCrewApi.login(identifier, password));
    return _landing;
  }

  /// Client sign-up. [verificationToken] only when the server requires OTP.
  Future<void> registerCustomer({
    required String name,
    required String email,
    required String phone,
    required String password,
    String? verificationToken,
  }) async {
    final r = await ArtCrewApi.register(
      name: name,
      email: email,
      phone: phone,
      password: password,
      verificationToken: verificationToken,
    );
    await _signedIn(r);
  }

  /// Partner sign-up: creates the account and a draft profile.
  Future<void> registerPartner({
    required VendorType type,
    required String name,
    required String email,
    required String phone,
    required String password,
    String? verificationToken,
  }) async {
    final r = await ArtCrewApi.register(
      name: name,
      email: email,
      phone: phone,
      password: password,
      partnerType: type,
      verificationToken: verificationToken,
    );
    await _signedIn(r);
  }

  /// Continue with Google. Returns null when the user closed the picker.
  Future<Landing?> signInWithGoogle({VendorType? partnerType}) async {
    final token = await GoogleAuth.idToken();
    if (token == null) return null;
    final (r, _) = await ArtCrewApi.google(token, partnerType: partnerType);
    await _signedIn(r);
    return _landing;
  }

  Future<void> logout({bool allDevices = false}) async {
    try {
      await ArtCrewApi.logout(allDevices: allDevices);
    } catch (_) {
      // Signed out locally either way.
    }
    unawaited(GoogleAuth.signOut().catchError((_) {}));
    _clear();
  }

  Future<void> deleteAccount({String? reason}) async {
    await ArtCrewApi.deleteAccount(reason: reason);
    _clear();
  }

  void _sessionExpired() {
    if (role == null) return;
    _clear();
    sessionExpired.value++;
  }

  void _clear() {
    role = null;
    user = null;
    partnerId = null;
    _partnerType = null;
    partnerStatus = PartnerStatus.draft;
    myVendor = null;
    myPackages = const [];
    myAddOns = const [];
    blocks = {};
    kyc = KycStatus.none;
    kycLoaded = false;
    favourites.clear();
    favouriteVendors = const [];
    addresses = const [];
    preferences = null;
    searchResults = null;
    _bookings = const [];
    _orders.clear();
    _unsureHold = null;
    bookingsLoaded = false;
    loadingBookings = false;
    bookingsError = null;
    banner.value = null;
    notifyListeners();
  }

  /// Tests only: puts the app in a signed-in state without the network.
  @visibleForTesting
  void debugSeed({
    required AppUser user,
    required Role role,
    Vendor? myVendor,
    List<Package> myPackages = const [],
    List<AddOn> myAddOns = const [],
    List<Vendor> vendors = const [],
    Map<String, List<Package>> packages = const {},
    PartnerStatus status = PartnerStatus.draft,
    Map<DateTime, String?> blocks = const {},
    List<Booking> bookings = const [],
    KycStatus? kyc,
  }) {
    this.user = user;
    this.role = role;
    this.myVendor = myVendor;
    partnerId = myVendor?.id;
    _partnerType = myVendor?.type;
    partnerStatus = status;
    this.myPackages = myPackages;
    this.myAddOns = myAddOns;
    this.blocks = {...blocks};
    this.vendors = [...vendors];
    _packages.addAll(packages);
    loadingVendors = false;
    _bookings = [...bookings];
    bookingsLoaded = true;
    if (kyc != null) {
      this.kyc = kyc;
      kycLoaded = true;
    }
    notifyListeners();
  }

  // ───────────────────────── Me ─────────────────────────
  List<Address> addresses = const [];
  Preferences? preferences;

  Future<void> reloadMe() async {
    final me = await ArtCrewApi.me();
    user = me.user;
    if (me.partnerStatus != null) partnerStatus = me.partnerStatus!;
    notifyListeners();
  }

  Future<void> updateProfile({String? name, String? email, String? area}) async {
    user = await ArtCrewApi.updateMe(name: name, email: email, area: area);
    notifyListeners();
  }

  Future<void> uploadProfilePhoto(File file) async {
    final url = await ArtCrewApi.uploadImage(file, kind: 'profile');
    user = await ArtCrewApi.updateMe(profileImage: url);
    notifyListeners();
  }

  Future<void> removeProfilePhoto() async {
    user = await ArtCrewApi.updateMe(clearImage: true);
    notifyListeners();
  }

  Future<void> changePassword(String current, String next) => ArtCrewApi.changePassword(current, next);

  /// After `POST /auth/otp/verify`: saves and verifies the phone.
  Future<void> setPhone(String phone, String verificationToken) async {
    user = await ArtCrewApi.setPhone(phone, verificationToken);
    notifyListeners();
  }

  Future<List<DeviceSession>> sessions() => ArtCrewApi.sessions();

  Future<void> loadAddresses() async {
    addresses = await ArtCrewApi.addresses();
    notifyListeners();
  }

  Future<void> saveAddress(Address a) async {
    a.id.isEmpty ? await ArtCrewApi.addAddress(a) : await ArtCrewApi.updateAddress(a);
    await loadAddresses();
  }

  Future<void> deleteAddress(String id) async {
    await ArtCrewApi.deleteAddress(id);
    await loadAddresses();
  }

  Future<void> loadPreferences() async {
    preferences = await ArtCrewApi.preferences();
    notifyListeners();
  }

  Future<void> savePreferences({List<String>? categories, int? budgetMin, int? budgetMax, Map<String, bool>? channels}) async {
    preferences = await ArtCrewApi.updatePreferences(
      categories: categories,
      budgetMin: budgetMin,
      budgetMax: budgetMax,
      channels: channels,
    );
    notifyListeners();
  }

  // ───────────────────────── Partner: own profile ─────────────────────────
  Vendor? myVendor;
  List<Package> myPackages = const [];
  List<AddOn> myAddOns = const [];

  /// Days off: date → reason.
  Map<DateTime, String?> blocks = {};
  bool loadingMyPartner = false;

  VendorType get partnerType => myVendor?.type ?? _partnerType ?? VendorType.photographer;

  /// The signed-in partner's profile (a placeholder until it loads).
  Vendor get myVendorProfile =>
      myVendor ??
      Vendor(
        id: partnerId ?? '',
        name: user?.name ?? '',
        type: partnerType,
        tagline: '',
        area: user?.area ?? 'Ludhiana',
        rating: 0,
        reviewCount: 0,
        hourlyRate: 0,
        dayRate: 0,
        cover: '',
        avatar: '',
        portfolio: const [],
        specialties: const [],
        experienceYears: 0,
        shootsDone: 0,
        responseTime: '',
        bio: '',
        maskedNumber: '',
        reviews: const [],
        status: partnerStatus,
      );

  String get myVendorId => myVendor?.id ?? partnerId ?? '';

  Future<void> loadMyPartner() async {
    loadingMyPartner = true;
    notifyListeners();
    try {
      final (v, pkgs, addOns) = await ArtCrewApi.myPartner();
      _setMine(v);
      myPackages = pkgs;
      myAddOns = addOns;
      blocks = await ArtCrewApi.blocks().catchError((_) => blocks);
    } on ApiException catch (e) {
      // A Google partner sign-up may have no profile yet: create one.
      if (e.code == 'PARTNER_NOT_FOUND' && _partnerType != null) {
        _setMine(await ArtCrewApi.createPartner(_partnerType!, {'display_name': user?.name ?? 'New partner', 'area': 'Ludhiana'}));
      } else if (!e.isNotFound) {
        rethrow;
      }
    } finally {
      loadingMyPartner = false;
      notifyListeners();
    }
  }

  void _setMine(Vendor v) {
    myVendor = v;
    partnerId = v.id;
    _partnerType = v.type;
    partnerStatus = v.status;
  }

  /// PATCH /partners/me with the fields that changed.
  Future<Vendor> savePartner(Map<String, dynamic> fields) async {
    if (fields.isEmpty) return myVendorProfile;
    final v = await ArtCrewApi.updatePartner(fields);
    _setMine(v);
    notifyListeners();
    return v;
  }

  /// Review → Submit. Throws PROFILE_INCOMPLETE with the missing items.
  Future<PartnerStatus> submitPartner() async {
    partnerStatus = await ArtCrewApi.submitPartner();
    await loadMyPartner();
    return partnerStatus;
  }

  Future<void> saveSchedule(Set<int> days, int open, int close) async {
    await ArtCrewApi.saveSchedule(days, open, close);
    if (myVendor != null) {
      final (v, _, _) = await ArtCrewApi.myPartner();
      _setMine(v);
    }
    notifyListeners();
  }

  Future<void> blockDays(List<DateTime> days, {String? reason}) async {
    await ArtCrewApi.addBlocks(days, reason: reason);
    blocks = await ArtCrewApi.blocks();
    notifyListeners();
  }

  Future<void> unblockDay(DateTime day) async {
    await ArtCrewApi.removeBlock(day);
    blocks.remove(dayOnly(day));
    notifyListeners();
  }

  bool isBlocked(DateTime day) => blocks.containsKey(dayOnly(day));

  // ───────────────────────── Partner: KYC (Phase 4) ─────────────────────────
  KycStatus kyc = KycStatus.none;
  bool kycLoaded = false;

  /// Set when the server has no KYC yet (503 KYC_NOT_CONFIGURED or the route is missing).
  bool kycUnavailable = false;

  bool get isVerified => kyc.status == KycState.approved || (myVendor?.verified ?? false);

  /// GET /partners/me/kyc. There are no push notifications yet (Phase 5),
  /// so screens call this when they open. An approval also changes the
  /// partner (verified, and `pending_kyc` → `live`), so that is reloaded too.
  Future<void> loadKyc() async {
    if (role != Role.vendor) return;
    final before = kyc.status;
    try {
      kyc = await ArtCrewApi.myKyc();
      kycUnavailable = false;
    } on ApiException catch (e) {
      if (e.code == 'PARTNER_NOT_FOUND') {
        kyc = KycStatus.none;
      } else if (e.code == 'KYC_NOT_CONFIGURED' || e.isNotFound) {
        kycUnavailable = true;
      } else {
        rethrow;
      }
    } finally {
      kycLoaded = true;
      notifyListeners();
    }
    final changed = before != kyc.status;
    final stale = kyc.status == KycState.approved && (partnerStatus == PartnerStatus.pendingKyc || !(myVendor?.verified ?? true));
    if (changed && before != KycState.notSubmitted || stale) {
      await loadMyPartner().catchError((_) {});
    }
  }

  /// Private upload of one document; returns its storage key.
  Future<String> uploadKycDocument(KycDocType type, List<int> bytes) => ArtCrewApi.uploadKycDocument(type, bytes);

  Future<KycStatus> submitKyc(KycSubmission s) async {
    kyc = await ArtCrewApi.submitKyc(s);
    kycLoaded = true;
    kycUnavailable = false;
    notifyListeners();
    return kyc;
  }

  Future<String> uploadPartnerImage(File file, {String kind = 'portfolio'}) => ArtCrewApi.uploadImage(file, kind: kind);

  bool _isMine(String id, Iterable<dynamic> list) => list.any((x) => x.id == id);

  /// Creates the package, or updates it when it already exists on the server.
  Future<Package> savePackage(Package p) async {
    final saved = _isMine(p.id, myPackages) ? await ArtCrewApi.updatePackage(p) : await ArtCrewApi.createPackage(p);
    final list = [...myPackages];
    final i = list.indexWhere((x) => x.id == p.id);
    i >= 0 ? list[i] = saved : list.add(saved);
    myPackages = list;
    notifyListeners();
    return saved;
  }

  Future<void> removePackage(String id) async {
    await ArtCrewApi.deletePackage(id);
    myPackages = myPackages.where((p) => p.id != id).toList();
    notifyListeners();
  }

  Future<AddOn> saveAddOn(AddOn a) async {
    final saved = _isMine(a.id, myAddOns) ? await ArtCrewApi.updateAddOn(a) : await ArtCrewApi.createAddOn(a);
    final list = [...myAddOns];
    final i = list.indexWhere((x) => x.id == a.id);
    i >= 0 ? list[i] = saved : list.add(saved);
    myAddOns = list;
    notifyListeners();
    return saved;
  }

  Future<void> removeAddOn(String id) async {
    await ArtCrewApi.deleteAddOn(id);
    myAddOns = myAddOns.where((a) => a.id != id).toList();
    notifyListeners();
  }

  // ───────────────────────── Discovery ─────────────────────────
  bool loadingVendors = false;
  String? vendorsError;
  List<Vendor> vendors = [];

  /// Full profiles fetched with GET /partners/{id}, by id.
  final Map<String, Vendor> _details = {};
  final Map<String, List<Package>> _packages = {};
  final Map<String, List<AddOn>> _addOns = {};

  Future<void> loadVendors({bool force = false}) async {
    if (loadingVendors || (vendors.isNotEmpty && !force)) return;
    loadingVendors = true;
    vendorsError = null;
    notifyListeners();
    try {
      vendors = await ArtCrewApi.partners();
    } on ApiException catch (e) {
      vendorsError = e.userMessage;
    } finally {
      loadingVendors = false;
      notifyListeners();
    }
  }

  /// Fetches the full profile (gallery, packages, add-ons, schedule).
  Future<Vendor> loadPartner(String id) async {
    final (v, pkgs, addOns) = await ArtCrewApi.partner(id);
    _details[id] = v;
    _packages[id] = pkgs;
    _addOns[id] = addOns;
    notifyListeners();
    return v;
  }

  Future<List<DayAvailability>> availability(String id, {int days = 30}) {
    final from = dayOnly(DateTime.now());
    return ArtCrewApi.availability(id, from, from.add(Duration(days: days.clamp(1, 91))));
  }

  /// Availability for any window (up to 92 days), e.g. one calendar month.
  Future<List<DayAvailability>> availabilityBetween(String id, DateTime from, DateTime to) => ArtCrewApi.availability(id, from, to);

  Vendor? detailFor(String id) => _details[id];

  Vendor vendorById(String id) {
    if (myVendor?.id == id) return myVendor!;
    return _details[id] ??
        vendors.firstWhere(
          (v) => v.id == id,
          orElse: () => favouriteVendors.firstWhere((v) => v.id == id, orElse: () => myVendorProfile),
        );
  }

  List<Package> packagesFor(String vendorId) =>
      vendorId == myVendorId && myVendor != null ? myPackages : List.unmodifiable(_packages[vendorId] ?? const []);
  List<AddOn> addOnsFor(String vendorId) =>
      vendorId == myVendorId && myVendor != null ? myAddOns : List.unmodifiable(_addOns[vendorId] ?? const []);

  /// Lowest price a client can book this partner for.
  int startingPrice(Vendor v) {
    if (v.fromPrice != null && v.fromPrice! > 0) return v.fromPrice!;
    if (v.isStudio) return v.hourlyRate;
    final pkgs = packagesFor(v.id);
    if (pkgs.isNotEmpty) return pkgs.map((p) => p.price).reduce(min);
    return v.dayRate;
  }

  // ───────────────────────── Search ─────────────────────────
  SearchResults? searchResults;
  String searchQuery = '';
  bool searching = false;
  String? searchError;
  int _searchSeq = 0;

  /// Server-side search ("kids photographer", "haldi"…). Older answers are dropped.
  Future<void> search(String raw, {String? area}) async {
    final q = raw.trim();
    final seq = ++_searchSeq;
    searchQuery = q;
    if (q.isEmpty) {
      searchResults = null;
      searching = false;
      notifyListeners();
      return;
    }
    searching = true;
    searchError = null;
    notifyListeners();
    try {
      final r = await ArtCrewApi.search(q, area: area);
      if (seq != _searchSeq) return;
      searchResults = SearchResults(
        packages: [for (final h in r.packages) PackageHit(h.vendor, h.package, h.part, h.displayPrice)],
        byType: r.byType,
        packagesIndex: r.packagesIndex,
      );
    } on ApiException catch (e) {
      if (seq != _searchSeq) return;
      searchError = e.userMessage;
      searchResults = const SearchResults(packages: [], byType: {});
    } finally {
      if (seq == _searchSeq) {
        searching = false;
        notifyListeners();
      }
    }
  }

  // ───────────────────────── Favourites ─────────────────────────
  final Set<String> favourites = {};
  List<Vendor> favouriteVendors = const [];

  Future<void> loadFavourites() async {
    if (role != Role.customer) return;
    try {
      favouriteVendors = await ArtCrewApi.favourites();
      favourites
        ..clear()
        ..addAll(favouriteVendors.map((v) => v.id));
      notifyListeners();
    } catch (_) {}
  }

  /// Optimistic; reverts if the server says no.
  Future<void> toggleFavourite(String id) async {
    if (role != Role.customer) return;
    final adding = !favourites.contains(id);
    adding ? favourites.add(id) : favourites.remove(id);
    notifyListeners();
    try {
      adding ? await ArtCrewApi.addFavourite(id) : await ArtCrewApi.removeFavourite(id);
      unawaited(loadFavourites());
    } on ApiException {
      adding ? favourites.remove(id) : favourites.add(id);
      notifyListeners();
      rethrow;
    }
  }

  // ───────────────────────── Bookings ─────────────────────────
  List<Booking> _bookings = const [];
  bool loadingBookings = false;
  bool bookingsLoaded = false;
  String? bookingsError;

  /// Bumped on every single-booking change, so a slower list load that started
  /// before it can't put the old status back.
  int _bookingRev = 0;

  /// Orders for holds made in this session (the server only sends them once).
  final Map<String, PaymentOrder> _orders = {};

  List<Booking> get myBookings => List.unmodifiable(_bookings.where((b) => b.status != BookingStatus.expired));

  /// Unpaid, waiting or confirmed; next shoot first.
  List<Booking> get upcoming => myBookings.where((b) => b.isActive).toList()..sort((a, b) => a.start.compareTo(b.start));

  /// Completed or cancelled; latest shoot first.
  List<Booking> get past => myBookings.where((b) => !b.isActive).toList()..sort((a, b) => b.start.compareTo(a.start));

  /// Paid requests waiting for this partner; the one that runs out first on top.
  List<Booking> get requests => myBookings.where((b) => b.status == BookingStatus.pending).toList()
    ..sort((a, b) => (a.respondBy ?? a.createdAt).compareTo(b.respondBy ?? b.createdAt));
  List<Booking> get confirmed => upcoming.where((b) => b.status == BookingStatus.confirmed).toList();

  /// The next paid shoot from today on.
  Booking? get nextBooking => upcoming.where((b) => b.isAhead).firstOrNull;

  /// Shoots on [day], for the partner calendar.
  List<Booking> bookingsOn(DateTime day) => myBookings
      .where((b) => b.status != BookingStatus.cancelled && b.status != BookingStatus.held && b.dates.any((d) => sameDay(d, day)))
      .toList();
  Booking? bookingById(String id) => _bookings.where((b) => b.id == id).firstOrNull;

  /// The open payment order for a held booking, if this session made it.
  PaymentOrder? orderFor(Booking b) => _orders[b.id];

  Future<void> loadBookings() async {
    if (loadingBookings || user == null) return;
    final owner = user!.id;
    loadingBookings = true;
    bookingsError = null;
    notifyListeners();
    try {
      List<Booking> fresh;
      int rev;
      var tries = 0;
      do {
        rev = _bookingRev;
        fresh = await ArtCrewApi.bookings();
      } while (rev != _bookingRev && ++tries < 3);
      if (user?.id != owner) return;
      _bookings = fresh;
      bookingsLoaded = true;
    } on ApiException catch (e) {
      if (user?.id == owner) bookingsError = e.userMessage;
    } finally {
      loadingBookings = false;
      notifyListeners();
    }
  }

  Booking _put(Booking b) {
    _bookingRev++;
    final i = _bookings.indexWhere((x) => x.id == b.id);
    _bookings = i < 0 ? [b, ..._bookings] : ([..._bookings]..[i] = b);
    if (b.status != BookingStatus.held) _orders.remove(b.id);
    notifyListeners();
    return b;
  }

  /// The booking with its payments (GET /bookings/{id}).
  Future<Booking> refreshBooking(String id) async => _put(await ArtCrewApi.booking(id));

  Future<BookingQuote> quote(BookingRequest r) => ArtCrewApi.quote(r);

  /// Set when a hold request got no answer: the server may have made it anyway.
  BookingRequest? _unsureHold;

  /// Locks the time for 10 minutes. Pay with [orderFor].
  Future<Booking> holdBooking(BookingRequest r) async {
    if (_unsureHold != null) await _releaseUnsureHold();
    try {
      final (b, order) = await ArtCrewApi.createBooking(r);
      _orders[b.id] = order;
      return _put(b);
    } on ApiException catch (e) {
      if (e.isNetwork) _unsureHold = r;
      rethrow;
    }
  }

  /// Frees a hold we never got the payment order for; otherwise the client's
  /// own retry would fail with "someone else took this time" for 10 minutes.
  Future<void> _releaseUnsureHold() async {
    final r = _unsureHold!;
    for (final b in await ArtCrewApi.bookings()) {
      final same = b.partnerId == r.partnerId && b.dates.any((d) => r.dates.any((x) => sameDay(d, x)));
      if (b.status == BookingStatus.held && same && !_orders.containsKey(b.id)) await ArtCrewApi.cancelBooking(b.id);
    }
    _unsureHold = null;
  }

  Future<Booking> verifyPayment(CheckoutPaid p) async =>
      _put(await ArtCrewApi.verifyPayment(orderId: p.orderId, paymentId: p.paymentId, signature: p.signature));
  Future<Booking> mockPay(PaymentOrder o, {required bool success}) async => _put(await ArtCrewApi.mockPay(o.orderId, success: success));

  Future<Booking> cancelBooking(Booking b, {String? reason}) async => _put(await ArtCrewApi.cancelBooking(b.id, reason: reason));
  Future<Booking> acceptBooking(Booking b) async => _put(await ArtCrewApi.acceptBooking(b.id));
  Future<Booking> declineBooking(Booking b, {String? reason}) async => _put(await ArtCrewApi.declineBooking(b.id, reason: reason));
  Future<Booking> completeBooking(Booking b) async => _put(await ArtCrewApi.completeBooking(b.id));
  Future<Booking> rescheduleBooking(Booking b, List<DateTime> dates, {int? startHour}) async =>
      _put(await ArtCrewApi.rescheduleBooking(b.id, dates, startHour: startHour));

  Future<Booking> reviewBooking(Booking b, {required int rating, required String text}) async {
    final saved = _put(await ArtCrewApi.reviewBooking(b.id, rating: rating, text: text));
    // The partner's rating changed.
    unawaited(loadPartner(b.partnerId).then<void>((_) {}, onError: (_) {}));
    return saved;
  }

  Future<Uint8List> invoice(Booking b) => ArtCrewApi.invoice(b.id);
  Future<MonthEarnings> earnings(DateTime month) => ArtCrewApi.earnings(month);

  // ───────────────────────── Later phases (not on the server yet) ─────────────────────────
  // Chat and notifications stay empty; the UI shows "coming soon".

  final List<ChatThread> _threads = [];
  final List<AppNotification> _notifications = [];

  List<ChatThread> get myThreads => List.unmodifiable(_threads);
  int get unreadChats => 0;
  ChatThread threadFor(String vendorId, String customerName, {String? avatar}) =>
      ChatThread(id: 'local', vendorId: vendorId, customerName: customerName, customerAvatar: avatar);
  void markThreadRead(ChatThread t) {}
  void sendMessage(ChatThread t, String text) {}

  List<AppNotification> get notifications => List.unmodifiable(_notifications);
  int get unreadNotifications => 0;
  void markAllRead() {}

  /// In-app push banner (used again once notifications ship).
  final banner = ValueNotifier<AppNotification?>(null);
  Timer? _bannerTimer;
  void showBanner(AppNotification n) {
    _bannerTimer?.cancel();
    banner.value = n;
    _bannerTimer = Timer(const Duration(seconds: 4), () => banner.value = null);
  }

  void hideBanner() {
    _bannerTimer?.cancel();
    banner.value = null;
  }
}

class PackageHit {
  final Vendor vendor;
  final Package package;

  /// The matching event inside a multi-event package (e.g. Haldi), if any.
  final SubPackage? part;
  final int? displayPrice;
  const PackageHit(this.vendor, this.package, this.part, [this.displayPrice]);
  int get price => displayPrice ?? part?.price ?? package.price;
  String get title => part == null ? package.name : '${part!.name} · ${package.name}';
}

class SearchResults {
  final List<PackageHit> packages;

  /// Ordered as the server's `group_order` says.
  final Map<VendorType, List<Vendor>> byType;

  /// Position of the packages group among the groups.
  final int packagesIndex;
  const SearchResults({required this.packages, required this.byType, this.packagesIndex = 0});
  int get vendorCount => byType.values.fold(0, (s, l) => s + l.length);
  bool get isEmpty => packages.isEmpty && vendorCount == 0;
}
