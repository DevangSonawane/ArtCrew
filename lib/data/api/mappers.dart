// JSON ⇄ app models.
//
// Phase 1 (auth, /me) follows the deployed OpenAPI spec exactly.
// Phase 2 (partners, catalogue, discovery) follows the "Art Crew API — Phase 1 & 2"
// handover: snake_case names from the shared data model. Readers accept a few
// alternative keys so small naming differences on the server don't break the app;
// if a field still comes back empty, fix the key here, in one place.

import 'dart:convert';

import '../../core/l10n.dart';
import '../models.dart';

// ───────────────────────── tolerant readers ─────────────────────────

dynamic _pick(Map m, List<String> keys) {
  for (final k in keys) {
    final v = m[k];
    if (v != null) return v;
  }
  return null;
}

String _str(Map m, List<String> keys, [String fallback = '']) {
  final v = _pick(m, keys);
  return v == null ? fallback : '$v';
}

String? _strOrNull(Map m, List<String> keys) {
  final v = _pick(m, keys);
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

int _int(Map m, List<String> keys, [int fallback = 0]) {
  final v = _pick(m, keys);
  if (v is num) return v.round();
  if (v is String) return num.tryParse(v)?.round() ?? fallback;
  return fallback;
}

int? _intOrNull(Map m, List<String> keys) {
  final v = _pick(m, keys);
  if (v is num) return v.round();
  if (v is String) return num.tryParse(v)?.round();
  return null;
}

double _double(Map m, List<String> keys) {
  final v = _pick(m, keys);
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0;
  return 0;
}

bool _bool(Map m, List<String> keys, [bool fallback = false]) {
  final v = _pick(m, keys);
  if (v is bool) return v;
  if (v is String) return v == 'true';
  if (v is num) return v != 0;
  return fallback;
}

/// Strings from `["a","b"]`, `[{name:"a"}]` or `[{value:"a"}]`.
List<String> _strings(Map m, List<String> keys) {
  final v = _pick(m, keys);
  if (v is! List) return const [];
  return [
    for (final e in v)
      if (e is String && e.isNotEmpty)
        e
      else if (e is Map)
        _str(e, const ['name', 'value', 'label', 'title', 'url', 'file_url'])
  ].where((e) => e.isNotEmpty).toList();
}

Map<String, dynamic> _map(dynamic v) => v is Map<String, dynamic> ? v : const {};

DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// `YYYY-MM-DD` for the API (IST calendar date).
String apiDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// ───────────────────────── Phase 1: users ─────────────────────────

AppUser userFromJson(Map<String, dynamic> j) => AppUser(
      id: _str(j, const ['id']),
      name: _str(j, const ['name'], tr('Art Crew member')),
      email: _str(j, const ['email']),
      phone: _strOrNull(j, const ['phone']),
      role: _str(j, const ['role'], 'customer'),
      avatar: _strOrNull(j, const ['profile_image', 'avatar_url']),
      area: _strOrNull(j, const ['area', 'city_name']) ?? 'Ludhiana',
      language: _str(j, const ['language'], 'en'),
      emailVerified: _bool(j, const ['is_email_verified']),
      phoneVerified: _bool(j, const ['is_phone_verified']),
      createdAt: _date(j['created_at']),
    );

AuthConfig authConfigFromJson(Map<String, dynamic> j) => AuthConfig(
      passwordLogin: _bool(j, const ['password_login', 'password_login_enabled'], true),
      otpRequired: _bool(j, const ['signup_phone_otp_required', 'otp_required']),
      otpAvailable: _bool(j, const ['phone_otp_available', 'otp_available']),
      google: _bool(j, const ['google_sign_in', 'google']),
      apple: _bool(j, const ['apple_sign_in', 'apple']),
    );

Address addressFromJson(Map<String, dynamic> j) => Address(
      id: _str(j, const ['id']),
      label: _str(j, const ['label'], 'Home'),
      line1: _str(j, const ['line1']),
      line2: _strOrNull(j, const ['line2']),
      landmark: _strOrNull(j, const ['landmark']),
      area: _strOrNull(j, const ['area']),
      city: _strOrNull(j, const ['city_name']),
      state: _strOrNull(j, const ['state']),
      pincode: _strOrNull(j, const ['pincode']),
      isDefault: _bool(j, const ['is_default']),
    );

Map<String, dynamic> addressToJson(Address a) => {
      'label': a.label,
      'line1': a.line1,
      'line2': a.line2,
      'landmark': a.landmark,
      'area': a.area,
      'city_name': a.city ?? 'Ludhiana',
      'state': a.state ?? 'Punjab',
      'pincode': a.pincode,
      'is_default': a.isDefault,
    };

DeviceSession sessionFromJson(Map<String, dynamic> j) => DeviceSession(
      id: _str(j, const ['id']),
      app: _str(j, const ['app'], 'customer'),
      platform: _strOrNull(j, const ['platform']),
      deviceName: _strOrNull(j, const ['device_name']),
      ip: _strOrNull(j, const ['ip_address']),
      lastUsed: _date(j['last_used_at']),
      isCurrent: _bool(j, const ['is_current']),
    );

Preferences preferencesFromJson(Map<String, dynamic> j) {
  final ch = _map(j['notification_settings']);
  return Preferences(
    categories: _strings(j, const ['categories']),
    styles: _strings(j, const ['styles']),
    budgetMin: _intOrNull(j, const ['budget_min']),
    budgetMax: _intOrNull(j, const ['budget_max']),
    channels: {
      'push': true,
      'sms': true,
      'email': true,
      'whatsapp': false,
      for (final e in ch.entries)
        if (e.value is bool) e.key: e.value as bool,
    },
  );
}

// ───────────────────────── Phase 2: partners ─────────────────────────

/// Server `type` → app [VendorType]. The app's "photographer" is the server's `freelancer`.
VendorType partnerTypeFromApi(String? t) => switch (t) {
      'studio' => VendorType.studio,
      'creator' => VendorType.creator,
      _ => VendorType.photographer,
    };

String partnerTypeToApi(VendorType t) => switch (t) {
      VendorType.studio => 'studio',
      VendorType.creator => 'creator',
      VendorType.photographer => 'freelancer',
    };

String? _imageUrl(dynamic v) {
  if (v is String && v.isNotEmpty) return v;
  if (v is Map) return _strOrNull(v, const ['url', 'file_url', 'src']);
  return null;
}

List<String> _gallery(Map j) {
  final v = _pick(j, const ['portfolio', 'gallery', 'photos', 'media']);
  if (v is! List) return const [];
  final items = [...v];
  // Media rows may carry a kind and sort order; keep portfolio shots in order.
  if (items.isNotEmpty && items.first is Map && (items.first as Map).containsKey('sort_order')) {
    items.sort((a, b) => _int(a as Map, const ['sort_order']).compareTo(_int(b as Map, const ['sort_order'])));
  }
  return [
    for (final e in items)
      if (!(e is Map && (e['kind'] == 'cover' || e['kind'] == 'avatar')))
        ?_imageUrl(e),
  ];
}

Deliverable _deliverableFromJson(dynamic d) {
  if (d is Map) return Deliverable(_intOrNull(d, const ['count', 'qty', 'quantity']), _str(d, const ['label', 'name']));
  return Deliverable(null, '$d');
}

List<Deliverable> _deliverables(Map j) {
  final v = j['deliverables'];
  return v is List ? [for (final d in v) _deliverableFromJson(d)] : const [];
}

SubPackage subPackageFromJson(Map<String, dynamic> j) => SubPackage(
      id: _str(j, const ['id']),
      name: _str(j, const ['name']),
      price: _intOrNull(j, const ['price', 'display_price']),
      duration: _str(j, const ['duration']),
      deliverables: _deliverables(j),
      inclusions: _strings(j, const ['inclusions']),
    );

/// Packages made elsewhere may have only a category.
String _occasionOf(String? category) =>
    Package.occasions.where((o) => o.toLowerCase().replaceAll(' ', '-') == category).firstOrNull ?? (category == 'baby-kids' ? 'Newborn' : 'Other');

Package packageFromJson(Map<String, dynamic> j) {
  final category = _strOrNull(j, const ['category']);
  final parts = [
    for (final p in (_pick(j, const ['parts', 'events']) as List? ?? const []))
      if (p is Map<String, dynamic>) j['combo'] == true ? subPackageFromJson(p).withoutPrice : subPackageFromJson(p),
  ];
  return Package(
    id: _str(j, const ['id']),
    name: _str(j, const ['name']),
    occasion: _strOrNull(j, const ['occasion']) ?? _occasionOf(category),
    groupId: _strOrNull(j, const ['group_id']),
    category: category,
    badge: _strOrNull(j, const ['badge']),
    description: _str(j, const ['description']),
    price: _int(j, const ['price', 'fixed_price']),
    duration: _str(j, const ['duration']),
    deliverables: _deliverables(j),
    inclusions: _strings(j, const ['inclusions']),
    bonuses: _strings(j, const ['bonuses']),
    parts: parts,
  );
}

Map<String, dynamic> _deliverablesJson(List<Deliverable> ds) => {
      'deliverables': [for (final d in ds) {'count': ?d.count, 'label': d.label}],
    };

/// A cleared optional field is sent as null only when [old] had one.
Map<String, dynamic> _cleared(Map<String, (Object?, Object?)> fields) => {
      for (final MapEntry(:key, value: (now, before)) in fields.entries)
        if (now != null) key: now else if (before != null) key: null,
    };

String? _orNull(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

Map<String, dynamic> packageToJson(Package p, {Package? old}) => {
      'name': p.name,
      'occasion': p.occasion,
      ..._cleared({
        'group_id': (p.groupId, old?.groupId),
        'category': (p.category, old?.category),
        'badge': (_orNull(p.badge), _orNull(old?.badge)),
        'description': (_orNull(p.description), _orNull(old?.description)),
      }),
      // Own price for plain packages and combos; priced events are summed by the server.
      if (!p.hasParts) 'price': p.fixedPrice,
      if (p.duration.isNotEmpty) 'duration': p.duration,
      ..._deliverablesJson(p.deliverables),
      'inclusions': p.inclusions,
      'bonuses': p.bonuses,
      'parts': [
        for (final x in p.parts)
          {
            'name': x.name,
            'price': ?x.ownPrice,
            if (x.duration.isNotEmpty) 'duration': x.duration,
            ..._deliverablesJson(x.deliverables),
            'inclusions': x.inclusions,
          },
      ],
    };

AddOnKind _addOnKind(String? k) => AddOnKind.values.where((x) => x.name == k).firstOrNull ?? AddOnKind.other;

AddOn addOnFromJson(Map<String, dynamic> j) => AddOn(
      id: _str(j, const ['id']),
      name: _str(j, const ['name']),
      description: _str(j, const ['description']),
      price: _int(j, const ['price']),
      kind: _addOnKind(_strOrNull(j, const ['kind'])),
      groupId: _strOrNull(j, const ['group_id']),
      packageId: _strOrNull(j, const ['package_id']),
    );

/// The description is optional: a blank one is left out rather than
/// sent as an empty string. [clearDescription] sends null to remove a saved one.
/// `group_id` and `package_id` never go together: setting one clears the other
/// on the server, and back to "every package" sends null for the one [old] had.
Map<String, dynamic> addOnToJson(AddOn a, {bool clearDescription = false, AddOn? old}) => {
      'name': a.name,
      if (a.description.trim().isNotEmpty) 'description': a.description.trim() else if (clearDescription) 'description': null,
      'price': a.price,
      'kind': a.kind.name,
      if (a.packageId != null)
        'package_id': a.packageId
      else if (a.groupId != null)
        'group_id': a.groupId
      else if (old?.packageId != null)
        'package_id': null
      else if (old?.groupId != null)
        'group_id': null,
    };

PackageGroup packageGroupFromJson(Map<String, dynamic> j) => PackageGroup(
      id: _str(j, const ['id']),
      name: _str(j, const ['name']),
      category: _strOrNull(j, const ['category']),
      description: _str(j, const ['description']),
      coverUrl: _strOrNull(j, const ['cover_url']),
      facilities: [
        for (final f in (j['facilities'] as List? ?? const []))
          if (f is Map) Facility(_str(f, const ['name']), description: _str(f, const ['description']), optional: _bool(f, const ['optional'])),
      ],
      terms: [
        for (final t in (j['terms'] as List? ?? const []))
          if (t is Map) TermsSection(_str(t, const ['title']), _strings(t, const ['points'])),
      ],
      bookingAmount: _intOrNull(j, const ['booking_amount']),
      active: _bool(j, const ['active'], true),
      sortOrder: _int(j, const ['sort_order']),
    );

Map<String, dynamic> _groupFields(PackageGroup g) => {
      'name': g.name,
      'category': g.category,
      'description': _orNull(g.description),
      'cover_url': g.coverUrl,
      'booking_amount': g.bookingAmount,
      'facilities': [
        for (final f in g.facilities) {'name': f.name, 'description': ?_orNull(f.description), if (f.optional) 'optional': true},
      ],
      'terms': [for (final t in g.terms) {'title': t.title, 'points': t.points}],
      'active': g.active,
      'sort_order': g.sortOrder,
    };

/// To create: everything set. To edit ([old] given): only what changed.
Map<String, dynamic> packageGroupToJson(PackageGroup g, {PackageGroup? old}) {
  final before = old == null ? null : _groupFields(old);
  return {
    for (final e in _groupFields(g).entries)
      if (before == null ? e.value != null : jsonEncode(e.value) != jsonEncode(before[e.key])) e.key: e.value,
  };
}

ReviewReply? reviewReplyFromJson(dynamic v) {
  if (v is! Map) return null;
  final text = _str(v, const ['text']);
  if (text.isEmpty) return null;
  return ReviewReply(
    text: text,
    at: _date(v['at']),
    editedAt: _date(v['edited_at']),
  );
}

Review reviewFromJson(Map<String, dynamic> j) {
  final author = _map(j['user'] ?? j['client'] ?? j['customer'] ?? j['author']);
  return Review(
    _str(author.isEmpty ? j : author, const ['name', 'client_name', 'customer_name'], 'Client'),
    _imageUrl(_pick(author.isEmpty ? j : author, const ['profile_image', 'avatar', 'avatar_url'])),
    _double(j, const ['rating', 'stars']),
    _str(j, const ['text', 'comment', 'body']),
    _str(j, const ['when', 'created_at']).split('T').first,
    id: _str(j, const ['id', 'review_id']),
    reply: reviewReplyFromJson(j['reply']),
    canEditReply: _bool(j, const ['can_edit_reply']),
  );
}

/// A partner listing or full profile. Works for list rows (fewer fields),
/// `GET /partners/{id}` and `GET /partners/me`.
Vendor vendorFromJson(Map<String, dynamic> j) {
  final type = partnerTypeFromApi(_strOrNull(j, const ['type', 'partner_type']));
  final schedule = _map(j['schedule']);
  final albums = [
    for (final a in (j['portfolio_albums'] as List? ?? const []))
      if (a is Map) PortfolioAlbum(_str(a, const ['name']), _gallery(a)),
  ].where((a) => a.photos.isNotEmpty).toList();
  final flat = _gallery(j);
  final portfolio = flat.isEmpty ? [for (final a in albums) ...a.photos] : flat;
  final cover = _imageUrl(_pick(j, const ['cover_url', 'cover', 'cover_image'])) ?? (portfolio.isNotEmpty ? portfolio.first : '');
  final avatar = _imageUrl(_pick(j, const ['avatar_url', 'avatar', 'logo_url'])) ?? cover;
  final workDays = _pick(schedule.isEmpty ? j : schedule, const ['work_days', 'workDays']);
  final missing = j['checklist'];
  final niches = _strings(j, const ['niches']);
  final phone = _strOrNull(j, const ['masked_number', 'masked_phone']);
  return Vendor(
    id: _str(j, const ['id']),
    name: _str(j, const ['display_name', 'name', 'business_name'], tr('Untitled partner')),
    type: type,
    tagline: _str(j, const ['tagline']),
    area: _str(j, const ['area', 'locality', 'city_name'], 'Ludhiana'),
    rating: _double(j, const ['rating', 'rating_avg', 'avg_rating']),
    reviewCount: _int(j, const ['review_count', 'reviews_count']),
    hourlyRate: _int(j, const ['hourly_rate']),
    dayRate: _int(j, const ['day_rate']),
    cover: cover,
    avatar: avatar,
    portfolio: portfolio.isEmpty && cover.isNotEmpty ? [cover] : portfolio,
    albums: albums,
    specialties: type == VendorType.creator && niches.isNotEmpty ? niches : _strings(j, const ['specialties', 'niches']),
    amenities: _strings(j, const ['amenities']),
    experienceYears: _int(j, const ['experience_years']),
    shootsDone: _int(j, const ['shoots_done', 'bookings_count', 'completed_bookings']),
    responseTime: _str(j, const ['response_time']),
    bio: _str(j, const ['bio', 'about', 'description']),
    maskedNumber: phone ?? '',
    reviews: [
      for (final r in (j['reviews'] as List? ?? const []))
        if (r is Map<String, dynamic>) reviewFromJson(r),
    ],
    workDays: workDays is List ? {for (final d in workDays) if (d is num) d.toInt()} : const {1, 2, 3, 4, 5, 6, 7},
    openHour: _int(schedule.isEmpty ? j : schedule, const ['open_hour', 'openHour'], 9),
    closeHour: _int(schedule.isEmpty ? j : schedule, const ['close_hour', 'closeHour'], 21),
    ownerName: _strOrNull(j, const ['owner_name']),
    handle: _handle(_strOrNull(j, const ['handle', 'instagram_handle'])),
    followers: followersLabel(_pick(j, const ['followers'])),
    verified: _bool(j, const ['verified', 'is_verified']),
    address: _strOrNull(j, const ['address']),
    sizeSqft: _intOrNull(j, const ['size_sqft']),
    sets: _intOrNull(j, const ['sets']),
    capacity: _intOrNull(j, const ['capacity']),
    minHours: _int(j, const ['min_hours'], 1),
    status: PartnerStatusX.parse(_strOrNull(j, const ['status'])),
    missing: _checklist(missing),
    fromPrice: _intOrNull(j, const ['starting_price', 'price_from', 'min_price', 'from_price']),
    studioTypes: _strings(j, const ['studio_types', 'studio_type']),
    equipment: _strings(j, const ['equipment']),
    gstin: _strOrNull(j, const ['gstin']),
  );
}

List<Map<String, dynamic>> _rows(dynamic l) => [if (l is List) for (final e in l) if (e is Map<String, dynamic>) e];

/// Main packages with their nested sub packages and add-ons, folded together
/// with the flat `packages` and `addons` of everything.
Catalogue catalogueFromJson(Map<String, dynamic> j) => catalogueFrom(
      _rows(j['package_groups']),
      packages: _rows(j['packages']),
      addOns: _rows(_pick(j, const ['addons', 'add_ons'])),
    );

Catalogue catalogueFrom(List<Map<String, dynamic>> groups, {List<Map<String, dynamic>> packages = const [], List<Map<String, dynamic>> addOns = const []}) {
  final pkgs = {for (final p in packages) _str(p, const ['id']): p};
  final extras = {for (final a in addOns) _str(a, const ['id']): a};
  for (final g in groups) {
    final gid = g['id'];
    for (final p in _rows(g['packages'])) {
      pkgs[_str(p, const ['id'])] = {...p, 'group_id': gid};
      for (final a in _rows(p['addons'])) {
        extras[_str(a, const ['id'])] = {...a, 'package_id': p['id']};
      }
    }
    for (final a in _rows(g['addons'])) {
      // Tolerates a server that also lists the sub packages' own add-ons here.
      extras[_str(a, const ['id'])] = {...a, if (a['package_id'] == null) 'group_id': gid};
    }
  }
  return Catalogue(
    groups: [for (final g in groups) packageGroupFromJson(g)],
    packages: [for (final p in pkgs.values) packageFromJson(p)],
    addOns: [for (final a in extras.values) addOnFromJson(a)],
  );
}

String? _handle(String? h) => h == null ? null : (h.startsWith('@') ? h : '@$h');

/// 48000 → "48K", 1200000 → "1.2M".
String? followersLabel(dynamic v) {
  final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
  if (n == null) return v is String && v.isNotEmpty ? v : null;
  String short(double x) => x == x.roundToDouble() ? x.toInt().toString() : x.toStringAsFixed(1);
  if (n >= 1000000) return '${short(n / 1000000)}M';
  if (n >= 1000) return '${short(n / 1000)}K';
  return '$n';
}

/// Parses "48K", "1.2M", "48,000" back to an integer for PATCH /partners/me.
int? followersValue(String s) {
  final t = s.trim().toUpperCase().replaceAll(',', '');
  if (t.isEmpty) return null;
  final mult = t.endsWith('M') ? 1000000 : t.endsWith('K') ? 1000 : 1;
  final n = double.tryParse(mult == 1 ? t : t.substring(0, t.length - 1));
  return n == null ? null : (n * mult).round();
}

/// `checklist: {ready, missing: [{field, message}]}` → the messages.
List<String> _checklist(dynamic c) {
  final list = c is Map ? c['missing'] : c;
  if (list is! List) return const [];
  return [
    for (final m in list)
      if (m is String) m else if (m is Map) _str(m, const ['message', 'field', 'label']),
  ].where((e) => e.isNotEmpty).toList();
}

DayAvailability? dayAvailabilityFromJson(dynamic d) {
  if (d is! Map) return null;
  final date = DateTime.tryParse(_str(d, const ['date']));
  if (date == null) return null;
  final busy = d['busy_hours'];
  return DayAvailability(
    date,
    _bool(d, const ['available'], true),
    busyHours: busy is List ? {for (final h in busy) if (h is num) h.toInt()} : const {},
    reason: _strOrNull(d, const ['reason']),
  );
}

// ───────────────────────── Phase 3: bookings & payments ─────────────────────────

List<DateTime> _days(dynamic v) {
  if (v is! List) return const [];
  final out = <DateTime>[];
  for (final d in v) {
    // Keep the calendar date as sent (IST); never shift it by the phone's timezone.
    final s = '$d';
    final p = DateTime.tryParse(s.length >= 10 ? s.substring(0, 10) : s);
    if (p != null) out.add(p);
  }
  return out..sort();
}

List<BookingItem> _items(Map j) => [
      for (final i in (j['items'] as List? ?? const []))
        if (i is Map)
          BookingItem(
            kind: _str(i, const ['kind']),
            name: _str(i, const ['name']),
            unitPrice: _int(i, const ['unit_price']),
            quantity: _int(i, const ['quantity'], 1),
            amount: _int(i, const ['amount']),
          ),
    ];

/// Body of `POST /bookings/quote`; [details] adds what only `POST /bookings` takes.
Map<String, dynamic> bookingRequestToJson(BookingRequest r, {bool details = false}) => {
      'partner_id': r.partnerId,
      'dates': [for (final d in r.dates) apiDate(d)],
      if (r.fullDay) 'full_day': true,
      if (!r.fullDay && r.startHour != null) 'start_hour': r.startHour,
      if (!r.fullDay && r.startHour != null) 'hours': r.hours,
      'package_id': ?r.packageId,
      if (r.partIds.isNotEmpty) 'part_ids': r.partIds,
      if (r.addOnIds.isNotEmpty) 'addon_ids': r.addOnIds,
      if (details && r.shootType.isNotEmpty) 'shoot_type': r.shootType,
      if (details && r.location.isNotEmpty) 'location': r.location,
      if (details && r.notes.isNotEmpty) 'notes': r.notes,
    };

BookingQuote quoteFromJson(Map<String, dynamic> j) => BookingQuote(
      items: _items(j),
      total: _int(j, const ['total']),
      advance: _int(j, const ['advance']),
      balance: _int(j, const ['balance']),
      advancePercent: _int(j, const ['advance_percent'], 30),
    );

PaymentOrder paymentOrderFromJson(Map<String, dynamic> j) => PaymentOrder(
      gateway: _str(j, const ['gateway', 'mode'], 'razorpay'),
      keyId: _str(j, const ['key_id']),
      orderId: _str(j, const ['order_id']),
      amount: _int(j, const ['amount']),
      amountPaise: _int(j, const ['amount_paise']),
      currency: _str(j, const ['currency'], 'INR'),
      name: _str(j, const ['name'], 'Art Crew'),
      description: _str(j, const ['description']),
      prefill: {
        for (final e in _map(j['prefill']).entries)
          if (e.value != null && '${e.value}'.isNotEmpty) e.key: '${e.value}',
      },
    );

BookingStatus bookingStatusFromApi(String? s) => switch (s) {
      'held' => BookingStatus.held,
      'pending' => BookingStatus.pending,
      'confirmed' => BookingStatus.confirmed,
      'completed' => BookingStatus.completed,
      'cancelled' => BookingStatus.cancelled,
      _ => BookingStatus.expired,
    };

Booking bookingFromJson(Map<String, dynamic> j) {
  final partner = _map(j['partner']);
  final client = _map(j['client']);
  final package = _map(j['package']);
  final actions = _map(j['actions']);
  final preview = _map(j['cancel_preview']);
  final earnings = _map(j['earnings']);
  final dates = _days(j['dates']);
  // A full-day studio booking may carry its opening hours; only show a clock
  // time when the client picked one.
  final fullDay = package.isNotEmpty || _str(j, const ['kind']).contains('day') || _bool(j, const ['full_day']);
  bool can(String k) => _bool(actions, [k]);
  return Booking(
    id: _str(j, const ['id']),
    code: _str(j, const ['code']),
    status: bookingStatusFromApi(_strOrNull(j, const ['status'])),
    shootType: _str(j, const ['shoot_type']),
    partnerId: _str(partner, const ['id']),
    partnerType: partnerTypeFromApi(_strOrNull(partner, const ['type'])),
    partnerName: _str(partner, const ['name', 'display_name'], 'Partner'),
    partnerArea: _str(partner, const ['area']),
    partnerAvatar: _imageUrl(_pick(partner, const ['avatar', 'cover'])),
    clientName: _str(client, const ['name'], 'Client'),
    clientAvatar: _imageUrl(client['avatar']),
    packageId: _strOrNull(package, const ['id']),
    packageName: _strOrNull(package, const ['name']),
    dates: dates.isEmpty ? [_date(j['created_at']) ?? DateTime.now()] : dates,
    startHour: fullDay ? null : _intOrNull(j, const ['start_hour']),
    hours: fullDay ? null : _intOrNull(j, const ['hours']),
    location: _str(j, const ['location']),
    notes: _str(j, const ['notes']),
    items: _items(j),
    total: _int(j, const ['total']),
    advance: _int(j, const ['advance']),
    balance: _int(j, const ['balance']),
    refundAmount: _int(j, const ['refund_amount']),
    holdExpiresAt: _date(j['hold_expires_at']),
    paidAt: _date(j['paid_at']),
    respondBy: _date(j['respond_by']),
    cancelledBy: _strOrNull(j, const ['cancelled_by']),
    cancelReason: _strOrNull(j, const ['cancel_reason']),
    reviewed: _bool(j, const ['reviewed']),
    createdAt: _date(j['created_at']),
    actions: BookingActions(
      pay: can('pay'),
      cancel: can('cancel'),
      reschedule: can('reschedule'),
      review: can('review'),
      accept: can('accept'),
      decline: can('decline'),
      complete: can('complete'),
      invoice: can('invoice'),
    ),
    cancelPreview: preview.isEmpty
        ? null
        : (percent: _int(preview, const ['refund_percent']), amount: _int(preview, const ['refund_amount'])),
    payments: [
      for (final p in (j['payments'] as List? ?? const []))
        if (p is Map)
          BookingPayment(
            kind: _str(p, const ['kind']),
            amount: _int(p, const ['amount']),
            status: _str(p, const ['status']),
            method: _strOrNull(p, const ['method']),
            createdAt: _date(p['created_at']),
          ),
    ],
    earnings: earnings.isEmpty
        ? null
        : BookingEarnings(
            commissionPercent: _int(earnings, const ['commission_percent']),
            commission: _int(earnings, const ['commission']),
            payoutFromPlatform: _int(earnings, const ['payout_from_platform']),
            balanceToCollect: _int(earnings, const ['balance_to_collect']),
          ),
  );
}

MonthEarnings monthEarningsFromJson(Map<String, dynamic> j) => MonthEarnings(
      commissionPercent: _int(j, const ['commission_percent']),
      bookings: _int(j, const ['bookings']),
      completed: _int(j, const ['completed']),
      cancelled: _int(j, const ['cancelled']),
      bookingValue: _int(j, const ['booking_value']),
      advanceCollected: _int(j, const ['advance_collected']),
      commission: _int(j, const ['commission']),
      payoutFromPlatform: _int(j, const ['payout_from_platform']),
      balanceToCollect: _int(j, const ['balance_to_collect']),
    );
