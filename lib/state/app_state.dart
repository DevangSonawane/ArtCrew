import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../core/l10n.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/api/api_client.dart';
import '../data/api/apple_auth.dart';
import '../data/api/art_crew_api.dart';
import '../data/api/live_socket.dart';
import '../data/api/google_auth.dart';
import '../data/comms.dart';
import '../data/discovery.dart';
import '../data/enquiries.dart';
import '../data/payouts.dart';
import '../data/payments.dart';
import '../data/kyc.dart';
import '../data/media_cache.dart';
import '../data/models.dart';
import '../data/order_store.dart';
import '../data/payment_gateway.dart';
import '../data/push.dart';
import '../data/shortlists.dart';
import '../data/support.dart';
import '../data/transfers.dart';
import '../data/uploads.dart';
import 'gallery_state.dart';

/// Where the app should open after start-up.
enum Landing { auth, customer, partner, admin }

/// App-wide state. Screens read and write through this class only; every
/// read and write goes to the Art Crew API (Phases 1–5).
class AppState extends ChangeNotifier {
  AppState() {
    L10n.code = _lang.code;
    AppColors.dark = SchedulerBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    ApiClient.instance.onSessionExpired = _sessionExpired;
    Push.onForeground = _onPushForeground;
    Push.onToken = _registerPushToken;
  }

  // ───────────────────────── Push notifications ─────────────────────────

  /// A push or live event usually means a booking, payment, KYC or support ticket changed.
  void _refreshFor(String type, {Map<String, String> data = const {}}) {
    if (role == null) return;
    if (type.startsWith('booking_') ||
        type == 'shoot_reminder' ||
        type.startsWith('review_') ||
        type == 'refund_initiated' ||
        type == 'refund_processed' ||
        type.isEmpty) {
      unawaited(loadBookings().catchError((_) {}));
    }
    if (type == 'refund_initiated' || type == 'refund_processed' || type == 'booking_paid' || type.isEmpty) {
      paymentsRev.value++;
    }
    if (type == 'payout_sent' || type == 'booking_completed' || type == 'booking_paid' || type.isEmpty) {
      payoutsRev.value++;
    }
    if (type == 'review_reply' || type == 'review_received' || type.isEmpty) {
      reviewsRev.value++;
    }
    if (type == 'shortlist_vote' || type.isEmpty) {
      shortlistsRev.value++;
      if (role == Role.customer) unawaited(loadShortlists().catchError((_) {}));
    }
    if (type.startsWith('gallery_') || type.startsWith('selection_') || type.startsWith('album_')) galleryRev.value++;
    if (role == Role.vendor && (type.startsWith('kyc_') || type.isEmpty)) unawaited(loadKyc().catchError((_) {}));
    if (type.startsWith('enquiry_') || type.startsWith('quotation_') || type == 'followup_due' || type == 'booking_confirmed' || type.isEmpty) {
      unawaited(loadEnquiries().catchError((_) {}));
    }
    if (type.startsWith('ticket_') || data['screen'] == 'ticket' || type.isEmpty) {
      final tid = data['ticket_id'];
      if (openTicketId != null && (tid == null || tid.isEmpty || tid == openTicketId)) {
        unawaited(refreshTicket(openTicketId!).catchError((_) {}));
      }
      unawaited(loadTickets().catchError((_) {}));
    }
    if (type.startsWith('dispute_') || data['screen'] == 'dispute' || type.isEmpty) {
      final did = data['dispute_id'];
      if (openDisputeId != null && (did == null || did.isEmpty || did == openDisputeId)) {
        unawaited(refreshDispute(openDisputeId!).catchError((_) {}));
      }
      unawaited(loadDisputes().catchError((_) {}));
      if (type == 'dispute_closed') {
        paymentsRev.value++;
        final bid = data['booking_id'];
        if (bid != null && bid.isNotEmpty) unawaited(refreshBooking(bid).then<void>((_) {}, onError: (_) {}));
      }
    }
  }

  /// FCM message while the app is open. Bell items also arrive on the live
  /// socket, so the banner is shown once (deduplicated by notification id).
  void _onPushForeground(AppNotification n) {
    _refreshFor(n.type, data: n.data);
    final chat = n.data['screen'] == 'chat';
    if (chat) {
      final tid = n.data['thread_id'];
      if (tid != null && tid == openThreadId) return; // already on screen
      unawaited(loadThreads().catchError((_) {}));
    } else if (!(_live?.connected ?? false)) {
      // No socket: the push is our only signal, so refresh the bell.
      unawaited(loadNotifications().catchError((_) {}));
    }
    _banner(n);
  }

  /// POST /me/devices, after login and whenever the token refreshes.
  void _registerPushToken(String token) {
    if (user == null) return;
    unawaited(ArtCrewApi.registerDevice(token).catchError((Object e) => debugPrint('[push] register failed: $e')));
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
  bool get appleEnabled => authConfig.apple && AppleAuth.isSupported;

  /// Reads the stored session and the server's sign-in options.
  Future<Landing> bootstrap() async {
    final api = ApiClient.instance;
    await loadPlace();
    unawaited(loadCities());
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

  /// Only vendor owners (not team members) see partner money/earnings/payouts.
  bool get isVendorOwner => role == Role.vendor && (user?.isVendorOwner ?? false);

  /// Only admins may approve or reject; support can look.
  bool get isAdmin => user?.role == 'admin';

  Landing get _landing => isStaff
      ? Landing.admin
      : role == Role.vendor
          ? Landing.partner
          : Landing.customer;

  Future<void> _signedIn(AuthResult r) async {
    user = r.user;
    unawaited(Push.enable());
    if (!r.user.isStaff) {
      startLive();
      unawaited(loadNotifications().catchError((_) {}));
      unawaited(loadThreads().catchError((_) {}));
      unawaited(loadTickets().catchError((_) {}));
      unawaited(loadDisputes().catchError((_) {}));
    }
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
      unawaited(loadEnquiries());
      unawaited(loadKyc().catchError((_) {}));
      unawaited(UploadQueue.instance.restore(r.user.id));
      await loadMyPartner();
    } else {
      role = Role.customer;
      notifyListeners();
      unawaited(loadHome());
      unawaited(loadFavourites());
      unawaited(loadBookings());
      unawaited(loadEnquiries());
      unawaited(restoreOrders());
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

  /// Continue with Apple. Returns null when the user canceled.
  Future<Landing?> signInWithApple({VendorType? partnerType}) async {
    final cred = await AppleAuth.signIn();
    if (cred == null) return null;
    final (r, _) = await ArtCrewApi.apple(
      identityToken: cred.identityToken,
      nonce: cred.rawNonce,
      name: cred.name,
      partnerType: partnerType,
    );
    await _signedIn(r);
    return _landing;
  }

  Future<void> logout({bool allDevices = false}) async {
    // This phone stops getting the account's pushes. The server also drops
    // the session's token on logout; this covers a token it doesn't know.
    final token = Push.token;
    if (token != null) {
      try {
        await ArtCrewApi.removeDevice(token);
      } catch (_) {}
    }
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
    unawaited(Push.disable());
    _clearComms();
    unawaited(UploadQueue.instance.signOut());
    unawaited(MediaCache.clear());
    PickController.forgetAll();
    faceSearchOff.value = false;
    role = null;
    user = null;
    partnerId = null;
    _partnerType = null;
    partnerStatus = PartnerStatus.draft;
    myVendor = null;
    myGroups = const [];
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
    _enquiries = const [];
    enquiriesLoaded = false;
    loadingEnquiries = false;
    enquiriesError = null;
    _clearTickets();
    _clearDisputes();
    _clearShortlists();
    banner.value = null;
    notifyListeners();
  }

  /// Tests only: puts the app in a signed-in state without the network.
  @visibleForTesting
  void debugSeed({
    required AppUser user,
    required Role role,
    Vendor? myVendor,
    List<PackageGroup> myGroups = const [],
    List<Package> myPackages = const [],
    List<AddOn> myAddOns = const [],
    List<Vendor> vendors = const [],
    Map<String, List<Package>> packages = const {},
    Map<String, Catalogue> catalogues = const {},
    PartnerStatus status = PartnerStatus.draft,
    Map<DateTime, String?> blocks = const {},
    List<Booking> bookings = const [],
    List<Enquiry> enquiries = const [],
    List<SupportTicket> tickets = const [],
    KycStatus? kyc,
    HomeFeed? home,
  }) {
    this.user = user;
    this.role = role;
    this.myVendor = myVendor;
    partnerId = myVendor?.id;
    _partnerType = myVendor?.type;
    partnerStatus = status;
    this.myGroups = myGroups;
    this.myPackages = myPackages;
    this.myAddOns = myAddOns;
    this.blocks = {...blocks};
    this.vendors = [...vendors];
    _catalogues
      ..addAll({for (final e in packages.entries) e.key: Catalogue(packages: e.value)})
      ..addAll(catalogues);
    loadingVendors = false;
    this.home = home;
    _bookings = [...bookings];
    bookingsLoaded = true;
    _enquiries = [...enquiries];
    enquiriesLoaded = true;
    _tickets
      ..clear()
      ..addAll(tickets);
    for (final t in tickets) {
      if (t.messages.isNotEmpty) _ticketDetails[t.id] = t;
    }
    ticketsLoaded = true;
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
  /// Main packages, hidden ones too. [myPackages] and [myAddOns] hold everything in them.
  List<PackageGroup> myGroups = const [];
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
      final (v, all) = await ArtCrewApi.myPartner();
      _setMine(v);
      _setCatalogue(all);
      if (!v.isStudio) await _loadMyGroups();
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

  Catalogue get myCatalogue => Catalogue(groups: myGroups, packages: myPackages, addOns: myAddOns);

  void _setCatalogue(Catalogue c) {
    myGroups = c.groups;
    myPackages = c.packages;
    myAddOns = c.addOns;
  }

  /// The profile leaves hidden main packages out; this adds them and their contents.
  Future<void> _loadMyGroups() async {
    try {
      final g = await ArtCrewApi.myPackageGroups();
      final pkgs = {for (final p in g.packages) p.id}, extras = {for (final a in g.addOns) a.id};
      _setCatalogue(Catalogue(
        groups: g.groups,
        packages: [...myPackages.where((p) => !pkgs.contains(p.id)), ...g.packages],
        addOns: [...myAddOns.where((a) => !extras.contains(a.id)), ...g.addOns],
      ));
    } on ApiException catch (_) {
      // What came with the profile is enough to go on.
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
      final (v, _) = await ArtCrewApi.myPartner();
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

  /// GET /partners/me/kyc. Screens call this when they open, and a
  /// `kyc_approved` / `kyc_rejected` push reloads it. An approval also changes the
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

  /// Creates the main package, or sends what changed.
  Future<PackageGroup> saveGroup(PackageGroup g) async {
    final i = myGroups.indexWhere((x) => x.id == g.id);
    final last = myGroups.fold(-1, (m, x) => max(m, x.sortOrder));
    final saved = i >= 0
        ? await ArtCrewApi.updatePackageGroup(g, myGroups[i])
        : await ArtCrewApi.createPackageGroup(g.copyWith(sortOrder: min(last + 1, 1000)));
    myGroups = i >= 0 ? [for (final x in myGroups) x.id == g.id ? saved : x] : [...myGroups, saved];
    notifyListeners();
    return saved;
  }

  Future<void> removeGroup(String id) async {
    await ArtCrewApi.deletePackageGroup(id);
    myGroups = myGroups.where((g) => g.id != id).toList();
    notifyListeners();
  }

  /// Moves a main package one place up (-1) or down (1) for clients.
  Future<void> moveGroup(String id, int by) async {
    final from = myGroups.indexWhere((g) => g.id == id), to = from + by;
    if (from < 0 || to < 0 || to >= myGroups.length) return;
    final order = [...myGroups];
    order.insert(to, order.removeAt(from));
    for (final (i, g) in order.indexed) {
      if (g.sortOrder == i) continue;
      final saved = order[i] = await ArtCrewApi.updatePackageGroup(g.copyWith(sortOrder: i), g);
      // Kept even if a later one fails, so the next try starts from the truth.
      myGroups = [for (final x in myGroups) x.id == g.id ? saved : x];
    }
    myGroups = order;
    notifyListeners();
  }

  /// Creates the package, or updates it when it already exists on the server.
  Future<Package> savePackage(Package p) async {
    final old = myPackages.where((x) => x.id == p.id).firstOrNull;
    final saved = old != null ? await ArtCrewApi.updatePackage(p, old: old) : await ArtCrewApi.createPackage(p);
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
    // Its own add-ons may have gone with it, or now be for every package.
    if (myAddOns.any((a) => a.packageId == id)) {
      myAddOns = await ArtCrewApi.myAddOns().catchError((_) => myAddOns.where((a) => a.packageId != id).toList());
    }
    notifyListeners();
  }

  Future<AddOn> saveAddOn(AddOn a) async {
    final old = myAddOns.where((x) => x.id == a.id).firstOrNull;
    final saved = _isMine(a.id, myAddOns)
        ? await ArtCrewApi.updateAddOn(a, clearDescription: a.description.isEmpty && (old?.description.isNotEmpty ?? false), old: old)
        : await ArtCrewApi.createAddOn(a);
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

  // ───────────────────────── Language & city ─────────────────────────
  AppLang _lang = AppLang.en;
  AppLang get lang => _lang;
  set lang(AppLang l) {
    _lang = l;
    L10n.code = l.code;
    Transfers.instance.retitle();
  }

  /// Null until chosen or until the server names its default city.
  AppCity? city;

  /// False on a first launch: the app then asks for language and city.
  bool placeChosen = false;
  List<AppCity> cities = const [];

  /// With a single city there is nothing to pick.
  bool get canPickCity => cities.length > 1;

  Future<void> loadPlace() async {
    final saved = await DiscoveryStore.loadPlace();
    if (saved == null) return;
    lang = saved.$1;
    city = saved.$2;
    placeChosen = true;
    notifyListeners();
  }

  Future<void> loadCities() async {
    try {
      cities = await ArtCrewApi.cities();
      notifyListeners();
    } catch (_) {
      // The picker stays hidden; the server's default city is used.
    }
  }

  /// Saves the choice and reloads what depends on it.
  void setPlace({AppLang? lang, AppCity? city}) {
    final moved = city != null && city.slug != this.city?.slug;
    final changed = moved || (lang != null && lang != this.lang);
    if (lang != null) this.lang = lang;
    this.city = city ?? this.city;
    placeChosen = true;
    unawaited(DiscoveryStore.savePlace(this.lang, this.city));
    if (moved) {
      _forgetCity();
      _vendorsSeq++; // drop a list still loading for the old city
      loadingVendors = false;
    }
    if (changed) _categories = const [];
    notifyListeners();
    // Before sign-in this warms the home screen up.
    if (role != Role.vendor && (changed || home == null)) unawaited(loadHome());
  }

  void _forgetCity() {
    home = null;
    vendors = [];
  }

  /// Runs a call for the chosen city. If the server no longer has that city,
  /// goes back to the default one and tries again.
  Future<T> _inCity<T>(Future<T> Function(String? slug) call, {bool reloadHome = true}) async {
    final slug = city?.slug;
    try {
      return await call(slug);
    } on ApiException catch (e) {
      if (e.code != 'CITY_NOT_FOUND' || slug == null) rethrow;
      if (city?.slug == slug) {
        city = null;
        _forgetCity();
        _categories = const [];
        if (placeChosen) unawaited(DiscoveryStore.savePlace(lang, null));
        unawaited(loadCities());
        if (reloadHome) unawaited(loadHome());
      }
      return call(city?.slug);
    }
  }

  // ───────────────────────── Home ─────────────────────────
  HomeFeed? home;
  bool loadingHome = false;
  String? homeError;
  int _homeSeq = 0;

  /// Shows the saved home screen at once, then refreshes it. Throws nothing:
  /// [homeError] is set, and an older feed stays on screen.
  Future<void> loadHome() async {
    final seq = ++_homeSeq;
    loadingHome = true;
    homeError = null;
    notifyListeners();
    final forLang = lang;
    if (home == null) {
      final saved = await DiscoveryStore.loadHome(forLang, city?.slug);
      if (seq != _homeSeq) return;
      if (saved != null) {
        home = saved;
        notifyListeners();
      }
    }
    try {
      final (feed, raw) = await _inCity((c) => ArtCrewApi.home(city: c, lang: forLang.code), reloadHome: false);
      if (seq != _homeSeq) return;
      home = feed;
      if (city == null && feed.city != null) {
        city = feed.city;
        if (placeChosen) unawaited(DiscoveryStore.savePlace(lang, city));
      }
      unawaited(DiscoveryStore.saveHome(forLang, raw));
    } on ApiException catch (e) {
      if (seq == _homeSeq) homeError = e.userMessage;
    } finally {
      if (seq == _homeSeq) {
        loadingHome = false;
        notifyListeners();
      }
    }
  }

  List<ServiceCategory> _categories = const [];

  /// Every active category, from the home screen or `GET /categories`.
  List<ServiceCategory> get categories => home?.categories.isNotEmpty ?? false ? home!.categories : _categories;

  ServiceCategory? categoryBySlug(String slug) => categories.where((c) => c.slug == slug).firstOrNull;

  /// For screens that show categories without the home feed (partner sign-up, preferences).
  Future<void> loadCategories() async {
    if (categories.isNotEmpty) return;
    try {
      _categories = await fetchCategories();
      notifyListeners();
    } catch (_) {
      // Callers have a fallback list.
    }
  }

  /// Choices for "what do you shoot?": (value to save, label to show). The
  /// value is the English category name, which is what the server matches on.
  /// [fallback] is used until categories load; [keep] is always offered too.
  List<(String, String)> categoryTags({VendorType? type, required List<String> fallback, Iterable<String> keep = const []}) {
    final own = [for (final c in categories) if (type == null || c.partnerTypes.contains(type)) (c.tag, c.nameIn(lang))];
    final out = own.isEmpty ? [for (final t in fallback) (t, t)] : own;
    final seen = {for (final (t, _) in out) t};
    return [...out, for (final t in keep) if (seen.add(t)) (t, t)];
  }

  Future<List<ServiceCategory>> fetchCategories({VendorType? type}) =>
      _inCity((c) => ArtCrewApi.categories(city: c, lang: lang.code, type: type));

  Future<PartnersPage> fetchPartners(PartnerQuery q, {int page = 1}) =>
      _inCity((c) => ArtCrewApi.partnersPage(q, city: c, page: page));

  Future<Suggestions> suggest(String q) => _inCity((c) => ArtCrewApi.suggest(q, city: c, lang: lang.code));

  // ───────────────────────── Discovery ─────────────────────────
  bool loadingVendors = false;
  String? vendorsError;
  List<Vendor> vendors = [];

  /// Full profiles fetched with GET /partners/{id}, by id.
  final Map<String, Vendor> _details = {};
  final Map<String, Catalogue> _catalogues = {};

  int _vendorsSeq = 0;

  /// Every partner in the city, for the "ask more partners" picker.
  Future<void> loadVendors({bool force = false}) async {
    if (loadingVendors || (vendors.isNotEmpty && !force)) return;
    final seq = ++_vendorsSeq;
    loadingVendors = true;
    vendorsError = null;
    notifyListeners();
    try {
      final list = await _inCity((c) => ArtCrewApi.partners(city: c));
      if (seq == _vendorsSeq) vendors = list;
    } on ApiException catch (e) {
      if (seq == _vendorsSeq) vendorsError = e.userMessage;
    } finally {
      if (seq == _vendorsSeq) {
        loadingVendors = false;
        notifyListeners();
      }
    }
  }

  /// Fetches the full profile (gallery, packages, add-ons, schedule).
  Future<Vendor> loadPartner(String id) async {
    final (v, catalogue) = await ArtCrewApi.partner(id);
    _details[id] = v;
    _catalogues[id] = catalogue;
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

  /// What clients can book from this partner.
  Catalogue catalogueFor(String vendorId) =>
      (vendorId == myVendorId && myVendor != null ? myCatalogue : _catalogues[vendorId] ?? const Catalogue()).visible;
  List<Package> packagesFor(String vendorId) => catalogueFor(vendorId).packages;
  List<AddOn> addOnsFor(String vendorId) => catalogueFor(vendorId).addOns;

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
  Future<void> search(String raw) async {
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
      final r = await ArtCrewApi.search(q, city: city?.slug, lang: lang.code);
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

  /// Orders for open holds (the server only sends them once). Kept on the
  /// phone by [OrderStore], so a hold can still be paid after a restart.
  final Map<String, PaymentOrder> _orders = {};

  void _persistOrders() {
    final uid = user?.id;
    if (uid == null) return;
    unawaited(OrderStore.save(uid, Map.of(_orders), (id) => bookingById(id)?.holdExpiresAt));
  }

  /// Brings back the orders of holds made before the app was closed.
  Future<void> restoreOrders() async {
    final uid = user?.id;
    if (uid == null) return;
    final saved = await OrderStore.load(uid);
    if (user?.id != uid) return;
    saved.forEach((id, o) => _orders.putIfAbsent(id, () => o));
    notifyListeners();
  }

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
    if (b.status != BookingStatus.held && _orders.remove(b.id) != null) _persistOrders();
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
      final saved = _put(b);
      _persistOrders();
      return saved;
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
  final paymentsRev = ValueNotifier<int>(0);
  final payoutsRev = ValueNotifier<int>(0);

  Future<MonthEarnings> earnings(DateTime month) => ArtCrewApi.earnings(month);
  Future<PartnerEarningsSummary> earningsSummary() => ArtCrewApi.earningsSummary();
  Future<PartnerTransactionPage> partnerTransactions({
    PartnerPayoutStatus? payoutStatus,
    DateTime? from,
    DateTime? to,
    int page = 1,
  }) =>
      ArtCrewApi.partnerTransactions(payoutStatus: payoutStatus, from: from, to: to, page: page);
  Future<PartnerPayouts> payouts({int page = 1}) => ArtCrewApi.payouts(page: page);
  Future<PayoutDetail> payoutDetail(String id) => ArtCrewApi.payoutDetail(id);
  Future<MonthlyStatement> monthlyStatementJson(String month) => ArtCrewApi.monthlyStatementJson(month);
  Future<({Uint8List bytes, String? filename})> monthlyStatementFile(String month, {required String format}) =>
      ArtCrewApi.monthlyStatementFile(month, format: format);

  Future<ClientPaymentsSummary> clientPaymentsSummary() => ArtCrewApi.clientPaymentsSummary();
  Future<ClientPaymentsPage> clientPayments({
    PaymentKind? kind,
    String? status,
    DateTime? from,
    DateTime? to,
    int page = 1,
  }) =>
      ArtCrewApi.clientPayments(kind: kind, status: status, from: from, to: to, page: page);
  Future<ClientPaymentsPage> clientRefunds({
    String? status,
    DateTime? from,
    DateTime? to,
    int page = 1,
  }) =>
      ArtCrewApi.clientRefunds(status: status, from: from, to: to, page: page);
  Future<ClientPaymentItem> clientPayment(String id) => ArtCrewApi.clientPayment(id);
  Future<({Uint8List bytes, String? filename})> paymentReceipt(String id, {String? receiptUrl}) =>
      ArtCrewApi.paymentReceipt(id, receiptUrl: receiptUrl);

  // ───────────────────────── Enquiries & quotations ─────────────────────────
  // Clients: their requests (GET /me/enquiries). Partners: the inbox
  // (GET /partners/me/enquiries). One list, since a session has one role.

  List<Enquiry> _enquiries = const [];
  bool loadingEnquiries = false;
  bool enquiriesLoaded = false;
  String? enquiriesError;

  /// Latest activity first.
  List<Enquiry> get enquiries => List.unmodifiable(_enquiries);

  /// Client: one entry per request, each with its partners (same `group_id`).
  List<List<Enquiry>> get enquiryGroups {
    final groups = <String, List<Enquiry>>{};
    for (final e in _enquiries) {
      groups.putIfAbsent(e.groupId, () => []).add(e);
    }
    return groups.values.toList();
  }

  /// Partner: enquiries still marked New (the badge).
  int get newEnquiries => _enquiries.where((e) => e.crmStatus == CrmStatus.fresh && e.status.isActive).length;

  /// Client: quotations waiting for an answer.
  int get quotesToReview => _enquiries.where((e) => e.hasLiveQuote).length;

  Enquiry? enquiryById(String id) => _enquiries.where((e) => e.id == id).firstOrNull;

  Future<void> loadEnquiries() async {
    if (loadingEnquiries || user == null || role == null) return;
    final owner = user!.id;
    final partner = role == Role.vendor;
    loadingEnquiries = true;
    enquiriesError = null;
    notifyListeners();
    try {
      final out = <Enquiry>[];
      var page = 1;
      EnquiryPage<Enquiry> p;
      do {
        p = partner ? await ArtCrewApi.partnerEnquiries(page: page) : await ArtCrewApi.myEnquiries(page: page);
        out.addAll(p.items);
        page++;
      } while (p.hasMore && page <= 10);
      if (user?.id != owner) return;
      // Keep the detail (notes, quotations) of anything already opened.
      final known = {for (final e in _enquiries) e.id: e};
      _enquiries = [
        for (final e in out)
          if (known[e.id] case final k? when k.notes.isNotEmpty || k.quotations.isNotEmpty || k.followups.isNotEmpty)
            _mergeDetail(e, k)
          else
            e,
      ]..sort((a, b) => b.activity.compareTo(a.activity));
      enquiriesLoaded = true;
    } on ApiException catch (e) {
      if (user?.id == owner) enquiriesError = e.userMessage;
    } finally {
      loadingEnquiries = false;
      notifyListeners();
    }
  }

  /// A fresh list row, keeping the detail-only lists of the older copy.
  Enquiry _mergeDetail(Enquiry row, Enquiry detail) => Enquiry(
        id: row.id,
        code: row.code,
        groupId: row.groupId,
        status: row.status,
        shootType: row.shootType,
        dates: row.dates,
        startHour: row.startHour,
        hours: row.hours,
        location: row.location,
        area: row.area,
        guests: row.guests,
        budgetMin: row.budgetMin,
        budgetMax: row.budgetMax,
        details: row.details,
        referenceImages: row.referenceImages,
        declineReason: row.declineReason,
        closedReason: row.closedReason,
        bookingId: row.bookingId,
        quotation: row.quotation,
        quotations: detail.quotations,
        partner: row.partner ?? detail.partner,
        client: row.client ?? detail.client,
        crmStatus: row.crmStatus,
        notes: detail.notes,
        followups: detail.followups,
        lastActivityAt: row.lastActivityAt,
        createdAt: row.createdAt,
      );

  Enquiry _putEnquiry(Enquiry e) {
    final i = _enquiries.indexWhere((x) => x.id == e.id);
    _enquiries = (i < 0 ? [e, ..._enquiries] : ([..._enquiries]..[i] = e))..sort((a, b) => b.activity.compareTo(a.activity));
    notifyListeners();
    return e;
  }

  /// The full enquiry: client → with quotations; partner → with notes and follow-ups.
  Future<Enquiry> refreshEnquiry(String id) async =>
      _putEnquiry(role == Role.vendor ? await ArtCrewApi.partnerEnquiry(id) : await ArtCrewApi.enquiry(id));

  /// Refreshes [id] when known, ignoring failures (the screen shows its own).
  Future<void> _touchEnquiry(String id) async {
    if (id.isEmpty) return;
    try {
      await refreshEnquiry(id);
    } on ApiException {
      // The next list load catches up.
    }
  }

  // Client

  /// Reference photo for an enquiry → its public `file_url`.
  Future<String> uploadReferencePhoto(File file) => ArtCrewApi.uploadImage(file, kind: 'reference');

  Future<List<Enquiry>> sendEnquiry(EnquiryRequest r) async {
    final sent = await ArtCrewApi.sendEnquiry(r);
    for (final e in sent) {
      _putEnquiry(e);
    }
    if (sent.isEmpty) unawaited(loadEnquiries());
    return sent;
  }

  Future<void> cancelEnquiry(Enquiry e, {String? reason}) async {
    await ArtCrewApi.cancelEnquiry(e.id, reason: reason);
    await _touchEnquiry(e.id);
  }

  Future<Quotation> quotation(String id) => ArtCrewApi.quotation(id);
  Future<Uint8List> quotationPdf(String id) => ArtCrewApi.quotationPdf(id);
  Future<List<Quotation>> compareQuotations(List<String> ids) => ArtCrewApi.compareQuotations(ids);

  Future<void> rejectQuotation(Quotation q, String reason) async {
    await ArtCrewApi.rejectQuotation(q.id, reason);
    await _touchEnquiry(q.enquiryId);
  }

  /// Holds the quoted dates for 10 minutes. Pay the booking with [orderFor].
  Future<AcceptedQuote> acceptQuotation(Quotation q) async {
    final a = await ArtCrewApi.acceptQuotation(q.id);
    _orders[a.booking.id] = a.order;
    _put(a.booking);
    _persistOrders();
    return a;
  }

  // Partner

  Future<void> setCrmStatus(Enquiry e, CrmStatus s) async {
    await ArtCrewApi.setCrmStatus(e.id, s);
    await _touchEnquiry(e.id);
  }

  Future<void> addEnquiryNote(Enquiry e, String note) async {
    await ArtCrewApi.addEnquiryNote(e.id, note);
    await _touchEnquiry(e.id);
  }

  Future<void> addFollowup(Enquiry e, DateTime dueAt, {String? note}) async {
    await ArtCrewApi.addFollowup(e.id, dueAt, note: note);
    await _touchEnquiry(e.id);
  }

  Future<void> completeFollowup(Enquiry e, FollowUp f) async {
    await ArtCrewApi.completeFollowup(e.id, f.id);
    await _touchEnquiry(e.id);
  }

  Future<void> declineEnquiry(Enquiry e, String reason) async {
    await ArtCrewApi.declineEnquiry(e.id, reason);
    await _touchEnquiry(e.id);
  }

  Future<Quotation> createQuotation(Enquiry e, QuotationDraft d) async {
    final q = await ArtCrewApi.createQuotation(e.id, d);
    await _touchEnquiry(e.id);
    return q;
  }

  Future<Quotation> reviseQuotation(Quotation q, Map<String, dynamic> changes) async {
    final saved = await ArtCrewApi.reviseQuotation(q.id, changes);
    await _touchEnquiry(q.enquiryId.isNotEmpty ? q.enquiryId : saved.enquiryId);
    return saved;
  }

  Future<Quotation> withdrawQuotation(Quotation q) async {
    final saved = await ArtCrewApi.withdrawQuotation(q.id);
    await _touchEnquiry(q.enquiryId.isNotEmpty ? q.enquiryId : saved.enquiryId);
    return saved;
  }

  Future<EnquiryPage<PartnerCustomer>> customers({String? q, int page = 1}) => ArtCrewApi.customers(q: q, page: page);

  // ───────────────────────── Notifications (Phase 5) ─────────────────────────

  final List<AppNotification> _notifications = [];
  List<AppNotification> get notifications => List.unmodifiable(_notifications);

  /// Bell badge (`meta.unread`).
  int unreadNotifications = 0;
  bool notificationsLoaded = false;
  bool notificationsLoading = false;
  String? notificationsError;
  int _notifPage = 0;
  int _notifPages = 1;
  bool get notificationsHasMore => _notifPage < _notifPages;

  /// The bell's Unread tab: the list holds only unread items (`?unread=true`).
  bool notificationsUnreadOnly = false;

  /// First page, or the next one with [more]. [unreadOnly] switches the
  /// list between all and unread (kept for later pages and reloads).
  Future<void> loadNotifications({bool more = false, bool? unreadOnly}) async {
    if (role == null || isStaff) return;
    if (unreadOnly != null && unreadOnly != notificationsUnreadOnly) {
      notificationsUnreadOnly = unreadOnly;
      more = false;
      _notifications.clear();
      notificationsLoaded = false;
    }
    if (more && (notificationsLoading || !notificationsHasMore)) return;
    notificationsLoading = true;
    notifyListeners();
    try {
      final r = await ArtCrewApi.notifications(unreadOnly: notificationsUnreadOnly, page: more ? _notifPage + 1 : 1);
      if (!more) _notifications.clear();
      for (final n in r.items) {
        if (!_notifications.any((x) => x.id == n.id)) _notifications.add(n);
      }
      _notifPage = r.page;
      _notifPages = r.totalPages;
      unreadNotifications = r.unread;
      notificationsLoaded = true;
      notificationsError = null;
    } on ApiException catch (e) {
      notificationsError = e.userMessage;
      rethrow;
    } finally {
      notificationsLoading = false;
      notifyListeners();
    }
  }

  Future<void> markNotificationRead(AppNotification n) => markNotificationReadById(n.id);

  /// After a tap on a bell item or a push (`data.notification_id`).
  Future<void> markNotificationReadById(String id) async {
    if (id.isEmpty) return;
    final n = _notifications.where((x) => x.id == id).firstOrNull;
    if (n != null && !n.read) {
      n.read = true;
      if (unreadNotifications > 0) unreadNotifications--;
      notifyListeners();
    }
    try {
      await ArtCrewApi.readNotification(id);
    } on ApiException catch (e) {
      if (e.status == 404) return; // not ours, or gone
      if (n != null) {
        n.read = false;
        unreadNotifications++;
        notifyListeners();
      }
    }
  }

  Future<void> markAllRead() async {
    final before = [for (final n in _notifications) if (!n.read) n];
    final count = unreadNotifications;
    for (final n in before) {
      n.read = true;
    }
    unreadNotifications = 0;
    notifyListeners();
    try {
      await ArtCrewApi.readAllNotifications();
    } catch (_) {
      for (final n in before) {
        n.read = false;
      }
      unreadNotifications = count;
      notifyListeners();
      rethrow;
    }
  }

  // ───────────────────────── Chat (Phase 5) ─────────────────────────

  final List<ChatThread> _threads = [];

  /// Latest activity first.
  List<ChatThread> get myThreads => List.unmodifiable(_threads);

  /// Chat tab badge (`meta.unread_total`).
  int unreadChats = 0;
  bool threadsLoaded = false;
  bool threadsLoading = false;
  String? threadsError;
  int _threadPage = 0;
  int _threadPages = 1;
  bool get threadsHasMore => _threadPage < _threadPages;

  /// The chat on screen right now: its messages are marked read as they
  /// arrive, and it gets no banner.
  String? openThreadId;

  final Map<String, ChatLog> _logs = {};
  ChatLog logFor(String threadId) => _logs.putIfAbsent(threadId, ChatLog.new);

  ChatThread? threadById(String id) => _threads.where((t) => t.id == id).firstOrNull;
  ChatThread? threadForBooking(String bookingId) => _threads.where((t) => !t.isEnquiry && t.bookingId == bookingId).firstOrNull;
  ChatThread? threadForEnquiry(String enquiryId) => _threads.where((t) => t.isEnquiry && t.enquiryId == enquiryId).firstOrNull;

  Future<void> loadThreads({bool more = false}) async {
    if (role == null || isStaff) return;
    if (more && (threadsLoading || !threadsHasMore)) return;
    threadsLoading = true;
    notifyListeners();
    try {
      final r = await ArtCrewApi.threads(page: more ? _threadPage + 1 : 1);
      if (!more) {
        // Keep a thread that's open (or was just opened from a booking)
        // even if it isn't on the first page.
        _threads.removeWhere((t) => t.id != openThreadId);
      }
      for (final t in r.items) {
        _upsertThread(t, notify: false);
      }
      _sortThreads();
      _threadPage = r.page;
      _threadPages = r.totalPages;
      unreadChats = r.unreadTotal;
      threadsLoaded = true;
      threadsError = null;
    } on ApiException catch (e) {
      threadsError = e.userMessage;
      rethrow;
    } finally {
      threadsLoading = false;
      notifyListeners();
    }
  }

  /// The "Chat" button on a booking. 409 CHAT_NOT_AVAILABLE before payment.
  Future<ChatThread> openBookingChat(String bookingId) async => _upsertThread(await ArtCrewApi.bookingThread(bookingId));

  /// The "Chat" button on an enquiry (before booking).
  Future<ChatThread> openEnquiryChat(String enquiryId) async => _upsertThread(await ArtCrewApi.enquiryThread(enquiryId));

  /// One chat header, e.g. when a push opens a chat that isn't loaded.
  Future<ChatThread> loadThread(String id) async => _upsertThread(await ArtCrewApi.thread(id));

  ChatThread _upsertThread(ChatThread t, {bool notify = true}) {
    final i = _threads.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      // Keep a read time learned from a live event.
      t.otherReadAt ??= _threads[i].otherReadAt;
      _threads[i] = t;
    } else {
      _threads.add(t);
    }
    if (notify) {
      _sortThreads();
      notifyListeners();
    }
    return t;
  }

  void _sortThreads() => _threads.sort((a, b) => (b.lastAt ?? DateTime(2000)).compareTo(a.lastAt ?? DateTime(2000)));

  /// First page of messages, or older ones with [older].
  Future<void> loadMessages(String threadId, {bool older = false}) async {
    final log = logFor(threadId);
    if (log.loading || (older && !log.hasMore)) return;
    log.loading = true;
    notifyListeners();
    try {
      final sent = log.messages.where((m) => m.state == MsgState.sent);
      final r = await ArtCrewApi.messages(threadId, before: older && sent.isNotEmpty ? sent.last.createdAt : null);
      if (older) {
        log.messages.addAll(r.items.where((m) => !log.messages.any((x) => x.id == m.id)));
      } else {
        // Fresh page (also renews 1-hour photo links). Keep unsent ones on top.
        final local = log.messages.where((m) => m.state != MsgState.sent).toList();
        log.messages
          ..clear()
          ..addAll(local)
          ..addAll(r.items);
        log.hasMore = r.hasMore;
      }
      if (older) log.hasMore = r.hasMore;
      log.loaded = true;
      log.error = null;
      log.fetchedAt = DateTime.now();
    } on ApiException catch (e) {
      log.error = e.userMessage;
      rethrow;
    } finally {
      log.loading = false;
      notifyListeners();
    }
  }

  /// The chat screen calls this on open, and [chatClosed] on leave.
  void chatOpened(String threadId) {
    openThreadId = threadId;
    final t = threadById(threadId);
    if (t != null) unawaited(markChatRead(t));
  }

  void chatClosed(String threadId) {
    if (openThreadId == threadId) openThreadId = null;
  }

  /// POST /threads/{id}/read: the other side sees "seen" ticks.
  Future<void> markChatRead(ChatThread t) async {
    final had = t.unread;
    if (had > 0) {
      t.unread = 0;
      unreadChats = (unreadChats - had).clamp(0, 1 << 30);
      notifyListeners();
    }
    try {
      await ArtCrewApi.markThreadRead(t.id);
    } catch (_) {
      // Not worth a toast: the next open marks it again.
    }
  }

  int _localId = 0;

  Future<void> sendText(ChatThread t, String text) async {
    final msg = text.trim();
    if (msg.isEmpty) return;
    final local = ChatMessage(
      id: 'local-${++_localId}',
      threadId: t.id,
      senderId: user?.id ?? '',
      isMine: true,
      text: msg,
      createdAt: DateTime.now(),
      state: MsgState.sending,
    );
    await _deliver(t, local, () => ArtCrewApi.sendText(t.id, msg));
  }

  /// Upload ticket → PUT → send the key. The picked photo shows at once.
  Future<void> sendPhoto(ChatThread t, List<int> bytes) async {
    // Fail fast (wrong type, too big) before showing a bubble.
    imageTypeOf(bytes);
    if (bytes.length > 10 * 1024 * 1024) {
      throw const ApiException(status: 422, code: 'FILE_TOO_LARGE', message: 'Pick a photo under 10 MB.');
    }
    final local = ChatMessage(
      id: 'local-${++_localId}',
      threadId: t.id,
      senderId: user?.id ?? '',
      isMine: true,
      kind: 'image',
      createdAt: DateTime.now(),
      state: MsgState.sending,
      localBytes: bytes,
    );
    await _deliver(t, local, () async => ArtCrewApi.sendImage(t.id, await ArtCrewApi.uploadChatPhoto(t.id, bytes)));
  }

  /// Sends a failed message again.
  Future<void> retryMessage(ChatThread t, ChatMessage m) async {
    final log = logFor(t.id);
    log.messages.removeWhere((x) => x.id == m.id);
    final again = m.copyWith(state: MsgState.sending);
    if (m.isImage && m.localBytes != null) {
      final bytes = m.localBytes!;
      await _deliver(t, again, () async => ArtCrewApi.sendImage(t.id, await ArtCrewApi.uploadChatPhoto(t.id, bytes)));
    } else if (m.text != null) {
      await _deliver(t, again, () => ArtCrewApi.sendText(t.id, m.text!));
    }
  }

  void discardMessage(ChatThread t, ChatMessage m) {
    logFor(t.id).messages.removeWhere((x) => x.id == m.id);
    notifyListeners();
  }

  Future<void> _deliver(ChatThread t, ChatMessage local, Future<ChatMessage> Function() send) async {
    final log = logFor(t.id);
    log.messages.insert(0, local);
    notifyListeners();
    try {
      final saved = await send();
      log.messages.removeWhere((x) => x.id == local.id);
      // The live socket may have delivered it already.
      if (!log.messages.any((x) => x.id == saved.id)) log.messages.insert(0, saved);
      t
        ..lastPreview = saved.preview
        ..lastAt = saved.createdAt;
      _sortThreads();
    } on ApiException catch (e) {
      final i = log.messages.indexWhere((x) => x.id == local.id);
      if (e.code == 'CHAT_CLOSED') {
        t.canSend = false;
        if (i >= 0) log.messages.removeAt(i);
      } else if (e.code == 'ALREADY_SENT') {
        if (i >= 0) log.messages.removeAt(i);
      } else if (i >= 0) {
        log.messages[i] = local.copyWith(state: MsgState.failed);
      }
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  // ───────────────────────── Masked calls (Phase 5) ─────────────────────────

  /// False once the server says calling isn't switched on (503
  /// CALLS_NOT_CONFIGURED): the call buttons hide until the next sign-in.
  bool callsAvailable = true;

  Future<CallStart> callBooking(String bookingId) async {
    try {
      return await ArtCrewApi.callBooking(bookingId);
    } on ApiException catch (e) {
      if (e.code == 'CALLS_NOT_CONFIGURED') {
        callsAvailable = false;
        notifyListeners();
      }
      rethrow;
    }
  }

  // ───────────────────────── Live connection (Phase 5) ─────────────────────────

  LiveSocket? _live;
  bool get liveConnected => _live?.connected ?? false;

  /// Tests: replaces the socket's connector (no network).
  @visibleForTesting
  static Future<WebSocket> Function(Uri uri)? debugConnect;

  /// While the app is open and signed in (not staff).
  void startLive() {
    if (role == null && user == null) return;
    if (isStaff) return;
    _live ??= LiveSocket(onEvent: handleLiveEvent, onConnected: _onLiveConnected, connect: debugConnect);
    _live!.start();
  }

  void stopLive() => _live?.stop();

  /// App back in front: reconnect and catch up (events aren't replayed).
  void appResumed() {
    if (role == null || isStaff) return;
    startLive();
    UploadQueue.instance.resume();
    unawaited(loadNotifications().catchError((_) {}));
    unawaited(loadThreads().catchError((_) {}));
    unawaited(loadTickets().catchError((_) {}));
    if (openTicketId != null) unawaited(refreshTicket(openTicketId!).catchError((_) {}));
    unawaited(loadDisputes().catchError((_) {}));
    if (openDisputeId != null) unawaited(refreshDispute(openDisputeId!).catchError((_) {}));
    paymentsRev.value++;
    payoutsRev.value++;
  }

  /// App in the background: pushes take over.
  void appPaused() => stopLive();

  void _onLiveConnected() {
    // Anything sent while we were away isn't replayed: reload what's shown.
    if (_reconnects++ == 0) return; // the first connect follows a fresh load
    unawaited(loadNotifications().catchError((_) {}));
    unawaited(loadThreads().catchError((_) {}));
    unawaited(loadTickets().catchError((_) {}));
    final open = openThreadId;
    if (open != null) unawaited(loadMessages(open).catchError((_) {}));
    final openT = openTicketId;
    if (openT != null) unawaited(refreshTicket(openT).catchError((_) {}));
    unawaited(loadDisputes().catchError((_) {}));
    final openD = openDisputeId;
    if (openD != null) unawaited(refreshDispute(openD).catchError((_) {}));
    paymentsRev.value++;
    payoutsRev.value++;
  }

  int _reconnects = 0;

  /// One event from the socket (public for tests).
  void handleLiveEvent(String type, Map<String, dynamic> p) {
    switch (type) {
      case 'message':
        final raw = p['message'];
        if (raw is! Map) return;
        final tid = '${p['thread_id'] ?? raw['thread_id']}';
        _onLiveMessage(tid, chatMessageFromJson(Map<String, dynamic>.from(raw), myUserId: user?.id, threadId: tid));
      case 'read':
        final t = threadById('${p['thread_id']}');
        final at = DateTime.tryParse('${p['read_at']}')?.toLocal();
        if (t == null || at == null || '${p['user_id']}' == user?.id) return;
        if (t.otherReadAt == null || at.isAfter(t.otherReadAt!)) t.otherReadAt = at;
        notifyListeners();
      case 'notification':
        final raw = p['notification'];
        if (raw is! Map) return;
        final n = notificationFromJson(Map<String, dynamic>.from(raw));
        if (!_notifications.any((x) => x.id == n.id)) {
          _notifications.insert(0, n);
          if (!n.read) unreadNotifications++;
        }
        _refreshFor(n.type, data: n.data);
        _banner(n);
        notifyListeners();
    }
  }

  void _onLiveMessage(String tid, ChatMessage m) {
    final log = _logs[tid];
    // Already shown (a repeat, or our own send's REST answer came first).
    if (log != null && log.messages.any((x) => x.id == m.id)) return;
    if (log != null && log.loaded) {
      // Mine from this phone: the REST answer swaps the local copy itself.
      final i = log.messages.indexWhere((x) => x.state == MsgState.sending && x.isMine && m.isMine && x.text == m.text && x.kind == m.kind);
      if (i >= 0) {
        log.messages[i] = m;
      } else {
        log.messages.insert(0, m);
      }
    }
    final t = threadById(tid);
    if (t == null) {
      // A chat we haven't seen (first message of a new booking).
      unawaited(loadThreads().catchError((_) {}));
    } else {
      t
        ..lastPreview = m.preview
        ..lastAt = m.createdAt;
      _sortThreads();
    }
    if (!m.isMine) {
      if (openThreadId == tid) {
        if (t != null) unawaited(markChatRead(t));
      } else {
        if (t != null) t.unread++;
        unreadChats++;
        _banner(AppNotification(
          id: 'msg-${m.id}',
          type: 'message',
          kind: NotifKind.message,
          title: t?.other.name ?? tr('New message'),
          body: m.preview,
          data: {'screen': 'chat', 'thread_id': tid},
        ));
      }
    }
    notifyListeners();
  }

  void _clearComms() {
    stopLive();
    _live = null;
    _reconnects = 0;
    _notifications.clear();
    unreadNotifications = 0;
    notificationsLoaded = false;
    notificationsError = null;
    _notifPage = 0;
    _notifPages = 1;
    notificationsUnreadOnly = false;
    _threads.clear();
    _logs.clear();
    unreadChats = 0;
    threadsLoaded = false;
    threadsError = null;
    _threadPage = 0;
    _threadPages = 1;
    openThreadId = null;
    callsAvailable = true;
    _bannered.clear();
    hideBanner();
  }

  /// Ids already shown as a banner (push and socket both carry bell items).
  final Set<String> _bannered = {};

  void _banner(AppNotification n) {
    final key = n.data['notification_id'] ?? n.id;
    if (!_bannered.add(key)) return;
    showBanner(n);
  }

  /// In-app banner for a push or live event while the app is open.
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

  // ───────────────────────── Help & Support ─────────────────────────

  final List<SupportTicket> _tickets = [];
  List<SupportTicket> get tickets => List.unmodifiable(_tickets);

  final Map<String, SupportTicket> _ticketDetails = {};

  bool ticketsLoaded = false;
  bool ticketsLoading = false;
  String? ticketsError;
  int _ticketPage = 0;
  int _ticketPages = 1;
  bool get ticketsHasMore => _ticketPage < _ticketPages;
  TicketStatus? ticketsStatusFilter;

  /// Ticket detail currently on screen; live/push updates refresh it in place.
  String? openTicketId;

  int get unreadTickets => _tickets.where((t) => t.unread).length;

  SupportTicket? ticketById(String id) => _ticketDetails[id] ?? _tickets.where((t) => t.id == id).firstOrNull;

  void ticketOpened(String id) {
    openTicketId = id;
  }

  void ticketClosed(String id) {
    if (openTicketId == id) openTicketId = null;
  }

  Future<void> loadTickets({bool more = false, TicketStatus? status, bool clearFilter = false}) async {
    if (role == null || isStaff) return;
    if (clearFilter) {
      if (ticketsStatusFilter != null) {
        ticketsStatusFilter = null;
        more = false;
        _tickets.clear();
        ticketsLoaded = false;
      }
    } else if (status != null && status != ticketsStatusFilter) {
      ticketsStatusFilter = status;
      more = false;
      _tickets.clear();
      ticketsLoaded = false;
    }
    if (more && (ticketsLoading || !ticketsHasMore)) return;
    ticketsLoading = true;
    notifyListeners();
    try {
      final r = await ArtCrewApi.myTickets(status: ticketsStatusFilter, page: more ? _ticketPage + 1 : 1);
      if (!more) _tickets.clear();
      for (final t in r.items) {
        _upsertTicket(t, notify: false);
      }
      _sortTickets();
      _ticketPage = r.page;
      _ticketPages = r.totalPages;
      ticketsLoaded = true;
      ticketsError = null;
    } on ApiException catch (e) {
      ticketsError = e.userMessage;
      rethrow;
    } finally {
      ticketsLoading = false;
      notifyListeners();
    }
  }

  /// `GET /tickets/{id}` (also marks support replies as read).
  Future<SupportTicket> loadTicket(String id) async {
    final t = await ArtCrewApi.ticket(id);
    _upsertTicket(t, detail: true);
    return t;
  }

  Future<void> refreshTicket(String id) async {
    await loadTicket(id);
  }

  Future<SupportTicket> createTicket({
    required TicketCategory category,
    required String subject,
    required String description,
    String? bookingId,
    List<({List<int> bytes, String contentType})> attachments = const [],
  }) async {
    final keys = attachments.isEmpty ? const <String>[] : await ArtCrewApi.uploadTicketAttachments(attachments);
    final t = await ArtCrewApi.createTicket(
      category: category,
      subject: subject,
      description: description,
      bookingId: bookingId,
      attachments: keys,
    );
    _upsertTicket(t, detail: true);
    return t;
  }

  Future<SupportTicket> replyTicket(
    String id, {
    String? body,
    List<({List<int> bytes, String contentType})> attachments = const [],
  }) async {
    final keys = attachments.isEmpty ? const <String>[] : await ArtCrewApi.uploadTicketAttachments(attachments);
    final t = await ArtCrewApi.replyTicket(id, body: body, attachments: keys);
    _upsertTicket(t, detail: true);
    return t;
  }

  Future<SupportTicket> closeTicket(String id) async {
    final t = await ArtCrewApi.closeTicket(id);
    _upsertTicket(t, detail: true);
    return t;
  }

  Future<SupportTicket> reopenTicket(String id, {String? reason}) async {
    final t = await ArtCrewApi.reopenTicket(id, reason: reason);
    _upsertTicket(t, detail: true);
    return t;
  }

  Future<SupportTicket> rateTicket(String id, {required int rating, String? comment}) async {
    final t = await ArtCrewApi.rateTicket(id, rating: rating, comment: comment);
    _upsertTicket(t, detail: true);
    return t;
  }

  void _upsertTicket(SupportTicket t, {bool detail = false, bool notify = true}) {
    if (detail) {
      _ticketDetails[t.id] = t;
    }
    final summary = t.copyWith(unread: detail ? false : t.unread);
    final i = _tickets.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      _tickets[i] = summary;
    } else if (ticketsStatusFilter == null || ticketsStatusFilter == summary.status) {
      _tickets.add(summary);
    }
    if (notify) {
      _sortTickets();
      notifyListeners();
    }
  }

  void _sortTickets() => _tickets.sort((a, b) => b.activityAt.compareTo(a.activityAt));

  void _clearTickets() {
    _tickets.clear();
    _ticketDetails.clear();
    ticketsLoaded = false;
    ticketsLoading = false;
    ticketsError = null;
    _ticketPage = 0;
    _ticketPages = 1;
    ticketsStatusFilter = null;
    openTicketId = null;
  }

  // ───────────────────────── Disputes (SUPPORT_APP_API.md §8) ─────────────────────────

  final List<BookingDispute> _disputes = [];
  List<BookingDispute> get disputes => List.unmodifiable(_disputes);
  bool disputesLoaded = false;
  bool disputesLoading = false;
  String? disputesError;
  int _disputePage = 0;
  int _disputePages = 1;
  bool get disputesHasMore => _disputePage < _disputePages;

  /// Dispute detail currently on screen; live/push updates refresh it in place.
  String? openDisputeId;

  BookingDispute? disputeById(String id) => _disputes.where((d) => d.id == id).firstOrNull;

  BookingDispute? openDisputeForBooking(String bookingId) =>
      _disputes.where((d) => d.booking?.id == bookingId && d.raisedByMe && d.isOpen).firstOrNull;

  void disputeOpened(String id) {
    openDisputeId = id;
  }

  void disputeClosed(String id) {
    if (openDisputeId == id) openDisputeId = null;
  }

  Future<void> loadDisputes({bool more = false}) async {
    if (role == null || isStaff) return;
    if (more && (disputesLoading || !disputesHasMore)) return;
    disputesLoading = true;
    notifyListeners();
    try {
      final r = await ArtCrewApi.myDisputes(page: more ? _disputePage + 1 : 1);
      if (!more) _disputes.clear();
      for (final d in r.items) {
        _upsertDispute(d, notify: false);
      }
      _sortDisputes();
      _disputePage = r.page;
      _disputePages = r.totalPages;
      disputesLoaded = true;
      disputesError = null;
    } on ApiException catch (e) {
      disputesError = e.userMessage;
      rethrow;
    } finally {
      disputesLoading = false;
      notifyListeners();
    }
  }

  Future<BookingDispute> loadDispute(String id) async {
    final d = await ArtCrewApi.dispute(id);
    _upsertDispute(d);
    return d;
  }

  Future<void> refreshDispute(String id) async {
    await loadDispute(id);
  }

  Future<BookingDispute> createDispute(
    String bookingId, {
    required DisputeCategory category,
    required String description,
  }) async {
    final d = await ArtCrewApi.createDispute(bookingId, category: category, description: description);
    _upsertDispute(d);
    return d;
  }

  void _upsertDispute(BookingDispute d, {bool notify = true}) {
    final i = _disputes.indexWhere((x) => x.id == d.id);
    if (i >= 0) {
      _disputes[i] = d;
    } else {
      _disputes.add(d);
    }
    if (notify) {
      _sortDisputes();
      notifyListeners();
    }
  }

  void _sortDisputes() => _disputes.sort((a, b) => b.activityAt.compareTo(a.activityAt));

  void _clearDisputes() {
    _disputes.clear();
    disputesLoaded = false;
    disputesLoading = false;
    disputesError = null;
    _disputePage = 0;
    _disputePages = 1;
    openDisputeId = null;
  }

  // ───────────────────────── Reviews & Shortlists (Set 5) ─────────────────────────

  final reviewsRev = ValueNotifier<int>(0);
  final shortlistsRev = ValueNotifier<int>(0);

  final List<Shortlist> _shortlists = [];
  List<Shortlist> get shortlists => List.unmodifiable(_shortlists);
  final Map<String, Shortlist> _shortlistDetails = {};
  bool shortlistsLoaded = false;
  bool shortlistsLoading = false;
  String? shortlistsError;

  Shortlist? shortlistById(String id) => _shortlistDetails[id] ?? _shortlists.where((s) => s.id == id).firstOrNull;

  Future<void> loadShortlists() async {
    if (role != Role.customer) return;
    shortlistsLoading = true;
    notifyListeners();
    try {
      final list = await ArtCrewApi.myShortlists();
      _shortlists
        ..clear()
        ..addAll(list);
      shortlistsLoaded = true;
      shortlistsError = null;
    } on ApiException catch (e) {
      shortlistsError = e.userMessage;
      rethrow;
    } finally {
      shortlistsLoading = false;
      notifyListeners();
    }
  }

  Future<Shortlist> loadShortlist(String id) async {
    final s = await ArtCrewApi.shortlist(id);
    _upsertShortlist(s, detail: true);
    return s;
  }

  Future<Shortlist> createShortlist({required String name, DateTime? eventDate, String? category}) async {
    final s = await ArtCrewApi.createShortlist(name: name, eventDate: eventDate, category: category);
    _upsertShortlist(s, detail: true);
    return s;
  }

  Future<Shortlist> updateShortlist(
    String id, {
    String? name,
    DateTime? eventDate,
    bool clearDate = false,
    String? category,
    bool clearCategory = false,
  }) async {
    final s = await ArtCrewApi.updateShortlist(
      id,
      name: name,
      eventDate: eventDate,
      clearDate: clearDate,
      category: category,
      clearCategory: clearCategory,
    );
    _upsertShortlist(s, detail: true);
    return s;
  }

  Future<void> deleteShortlist(String id) async {
    await ArtCrewApi.deleteShortlist(id);
    _shortlists.removeWhere((s) => s.id == id);
    _shortlistDetails.remove(id);
    notifyListeners();
  }

  Future<Shortlist> addPartnerToShortlist(String shortlistId, String partnerId, {String? note}) async {
    final s = await ArtCrewApi.addShortlistPartner(shortlistId, partnerId, note: note);
    _upsertShortlist(s, detail: true);
    return s;
  }

  Future<Shortlist> removePartnerFromShortlist(String shortlistId, String partnerId) async {
    final s = await ArtCrewApi.removeShortlistPartner(shortlistId, partnerId);
    _upsertShortlist(s, detail: true);
    return s;
  }

  Future<ShortlistShare> shareShortlist(String shortlistId) async {
    final share = await ArtCrewApi.shareShortlist(shortlistId);
    final cur = shortlistById(shortlistId);
    if (cur != null) {
      _upsertShortlist(
        Shortlist(
          id: cur.id,
          name: cur.name,
          eventDate: cur.eventDate,
          category: cur.category,
          share: share,
          partnerCount: cur.partnerCount,
          previewAvatars: cur.previewAvatars,
          partners: cur.partners,
        ),
        detail: _shortlistDetails.containsKey(shortlistId),
      );
    }
    return share;
  }

  Future<void> unshareShortlist(String shortlistId) async {
    await ArtCrewApi.unshareShortlist(shortlistId);
    final cur = shortlistById(shortlistId);
    if (cur != null) {
      _upsertShortlist(
        Shortlist(
          id: cur.id,
          name: cur.name,
          eventDate: cur.eventDate,
          category: cur.category,
          share: null,
          partnerCount: cur.partnerCount,
          previewAvatars: cur.previewAvatars,
          partners: cur.partners,
        ),
        detail: _shortlistDetails.containsKey(shortlistId),
      );
    }
  }

  void _upsertShortlist(Shortlist s, {bool detail = false}) {
    if (detail) _shortlistDetails[s.id] = s;
    final i = _shortlists.indexWhere((x) => x.id == s.id);
    if (i >= 0) {
      _shortlists[i] = s;
    } else {
      _shortlists.insert(0, s);
    }
    notifyListeners();
  }

  void _clearShortlists() {
    _shortlists.clear();
    _shortlistDetails.clear();
    shortlistsLoaded = false;
    shortlistsLoading = false;
    shortlistsError = null;
  }
}

class PackageHit {
  final Vendor vendor;
  final Package package;

  /// The matching event inside a multi-event package (e.g. Haldi), if any.
  final SubPackage? part;
  final int? displayPrice;
  const PackageHit(this.vendor, this.package, this.part, [this.displayPrice]);
  int get price => displayPrice ?? part?.ownPrice ?? package.price;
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

/// Loaded messages of one chat, newest first.
class ChatLog {
  final List<ChatMessage> messages = [];
  bool loaded = false;
  bool loading = false;
  bool hasMore = false;
  String? error;

  /// Photo links expire after an hour; reload the page before then.
  DateTime? fetchedAt;
}
