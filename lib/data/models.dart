import 'package:flutter/material.dart';

import '../core/l10n.dart';
import '../core/format.dart';
import '../core/theme.dart';

enum Role { customer, vendor }

enum VendorType { photographer, studio, creator }

extension VendorTypeX on VendorType {
  String get label => switch (this) {
        VendorType.photographer => tr('Freelancer'),
        VendorType.studio => tr('Studio'),
        VendorType.creator => tr('Content creator'),
      };
  String get plural => switch (this) {
        VendorType.photographer => tr('Freelancers'),
        VendorType.studio => tr('Studios'),
        VendorType.creator => tr('Creators'),
      };
  IconData get icon => switch (this) {
        VendorType.photographer => Icons.camera_alt_outlined,
        VendorType.studio => Icons.storefront_outlined,
        VendorType.creator => Icons.auto_awesome_outlined,
      };
}

/// `held`: time locked while the client pays. `expired`: never paid.
/// `pending`: paid, waiting for the partner. See API phase 3.
enum BookingStatus { held, expired, pending, confirmed, completed, cancelled }

enum NotifKind { booking, payment, reminder, message, offer, review, kyc, enquiry, gallery, support, shortlist }

class ReviewReply {
  final String text;
  final DateTime? at;
  final DateTime? editedAt;
  const ReviewReply({required this.text, this.at, this.editedAt});

  bool get isEdited => editedAt != null;
}

class Review {
  final String id;
  final String name;
  final String? avatar;
  final double rating;
  final String text;
  final String when;
  final ReviewReply? reply;
  final bool canEditReply;
  const Review(
    this.name,
    this.avatar,
    this.rating,
    this.text,
    this.when, {
    this.id = '',
    this.reply,
    this.canEditReply = false,
  });

  Review copyWith({
    ReviewReply? reply,
    bool clearReply = false,
    bool? canEditReply,
  }) =>
      Review(
        name,
        avatar,
        rating,
        text,
        when,
        id: id,
        reply: clearReply ? null : (reply ?? this.reply),
        canEditReply: canEditReply ?? this.canEditReply,
      );
}

class Vendor {
  final String id;
  final String name;
  final VendorType type;
  final String tagline;
  final String area;
  final double rating;
  final int reviewCount;

  /// Studios only — photographers are booked by full day or package.
  final int hourlyRate;
  final int dayRate;
  final String cover;
  final String avatar;


  /// Every photo, in order; [albums] groups the same photos when the partner did.
  final List<String> portfolio;
  final List<PortfolioAlbum> albums;
  final List<String> specialties;
  final List<String> amenities;
  final int experienceYears;
  final int shootsDone;
  final String responseTime;
  final String bio;
  final String maskedNumber;
  final List<Review> reviews;

  /// Working days (1 = Mon … 7 = Sun) and hours, set during creator signup.
  final Set<int> workDays;
  final int openHour;
  final int closeHour;
  // Studio details (studios only).
  final String? ownerName;
  /// Instagram handle and follower count (creators only).
  final String? handle;
  final String? followers;
  final bool verified;
  final String? address;
  final int? sizeSqft;
  final int? sets;
  final int? capacity;
  final int minHours;

  /// Server-side status and what is still missing (own profile only).
  final PartnerStatus status;
  final List<String> missing;

  /// Lowest bookable price, when the listing sends it.
  final int? fromPrice;
  final List<String> studioTypes;
  final List<String> equipment;
  final String? gstin;

  const Vendor({
    required this.id,
    required this.name,
    required this.type,
    required this.tagline,
    required this.area,
    required this.rating,
    required this.reviewCount,
    required this.hourlyRate,
    required this.dayRate,
    required this.cover,
    required this.avatar,
    required this.portfolio,
    this.albums = const [],
    required this.specialties,
    this.amenities = const [],
    required this.experienceYears,
    required this.shootsDone,
    required this.responseTime,
    required this.bio,
    required this.maskedNumber,
    required this.reviews,
    this.workDays = const {1, 2, 3, 4, 5, 6, 7},
    this.openHour = 9,
    this.closeHour = 21,
    this.ownerName,
    this.handle,
    this.followers,
    this.verified = true,
    this.address,
    this.sizeSqft,
    this.sets,
    this.capacity,
    this.minHours = 1,
    this.status = PartnerStatus.live,
    this.missing = const [],
    this.fromPrice,
    this.studioTypes = const [],
    this.equipment = const [],
    this.gstin,
  });

  bool get isNew => reviewCount == 0;
  String get ratingLabel => isNew ? tr('New') : '$rating';
  bool get isStudio => type == VendorType.studio;
  bool get isCreator => type == VendorType.creator;
  String get typeLabel => type.label;
}

/// Portfolio photos under one name, e.g. "Maternity".
class PortfolioAlbum {
  static const maxAlbums = 20, maxPhotos = 50, maxTotal = 100;
  final String name;
  final List<String> photos;
  const PortfolioAlbum(this.name, this.photos);
}

enum AddOnKind { lighting, props, wallpaper, makeup, reel, album, travel, delivery, other }

/// An optional extra a studio or photographer charges for on top of the base rate
/// (lighting, props, extra wallpaper/backdrop…). Flat price per booking.
class AddOn {
  final String id;
  final String name;
  final String description;
  final int price;
  final AddOnKind kind;

  /// Only for the sub packages of this main package, or only for one package.
  /// Neither set: for every package. Never both.
  final String? groupId;
  final String? packageId;

  const AddOn({
    required this.id,
    required this.name,
    this.description = '',
    required this.price,
    required this.kind,
    this.groupId,
    this.packageId,
  });

  bool get isGeneral => groupId == null && packageId == null;

  /// Whether it can be booked with [p] (null: the day rate, or a studio).
  bool fits(Package? p) => isGeneral || (p != null && (packageId != null ? packageId == p.id : groupId == p.groupId));

  AddOn copyWith({
    String? name,
    String? description,
    int? price,
    AddOnKind? kind,
  }) => AddOn(
    id: id,
    name: name ?? this.name,
    description: description ?? this.description,
    price: price ?? this.price,
    kind: kind ?? this.kind,
    groupId: groupId,
    packageId: packageId,
  );

  static String kindLabel(AddOnKind k) => switch (k) {
    AddOnKind.lighting => tr('Lighting'),
    AddOnKind.props => tr('Props'),
    AddOnKind.wallpaper => tr('Wallpaper'),
    AddOnKind.makeup => tr('Makeup'),
    AddOnKind.reel => tr('Reel'),
    AddOnKind.album => tr('Album'),
    AddOnKind.travel => tr('Travel'),
    AddOnKind.delivery => tr('Delivery'),
    AddOnKind.other => tr('Other'),
  };

  static IconData kindIcon(AddOnKind k) => switch (k) {
    AddOnKind.lighting => Icons.light_rounded,
    AddOnKind.props => Icons.chair_rounded,
    AddOnKind.wallpaper => Icons.wallpaper_rounded,
    AddOnKind.makeup => Icons.brush_rounded,
    AddOnKind.reel => Icons.movie_outlined,
    AddOnKind.album => Icons.photo_album_outlined,
    AddOnKind.travel => Icons.directions_car_outlined,
    AddOnKind.delivery => Icons.local_shipping_outlined,
    AddOnKind.other => Icons.add_circle_outline_rounded,
  };

  IconData get icon => kindIcon(kind);
  String get kindName => kindLabel(kind);
}

/// One deliverable inside a package: counted (10 reels), or plain text
/// ("20–25 edited HD photos") when [count] is null.
class Deliverable {
  final int? count;
  final String label;
  const Deliverable(this.count, this.label);

  /// "1 reel", "10 reels", "3 photo albums".
  @override
  String toString() => count == null ? label : '$count $displayLabel';
  String get displayLabel {
    if (count == 1 && label.endsWith('s')) {
      return tr(label.substring(0, label.length - 1));
    }
    if (count != null && count! > 1 && !label.endsWith('s')) return tr('${label}s');
    return tr(label);
  }
}

/// One event inside a multi-event package, e.g. Haldi inside a Wedding package.
/// Clients can book any mix of events; each has its own price and deliverables.
/// Parts of a combo have no price of their own.
class SubPackage {
  final String id;
  final String name;
  final int? ownPrice;
  final String duration;
  final List<Deliverable> deliverables;
  final List<String> inclusions;

  const SubPackage({
    required this.id,
    required this.name,
    required int? price,
    required this.duration,
    this.deliverables = const [],
    this.inclusions = const [],
  }) : ownPrice = price;

  int get price => ownPrice ?? 0;
  bool get hasPrice => ownPrice != null;

  SubPackage get withoutPrice =>
      SubPackage(id: id, name: name, price: null, duration: duration, deliverables: deliverables, inclusions: inclusions);

  String get deliverablesLine =>
      deliverables.map((d) => d.toString()).join(' · ');
}

/// A fixed-price bundle a photographer sells for an occasion
/// (Maternity, Newborn, Birthday, Wedding…). Booked by date — no hourly slots.
class Package {
  final String id;
  final String name;
  final String occasion;

  /// The main package this belongs to, if any.
  final String? groupId;

  /// A category slug from `GET /categories`.
  final String? category;

  /// Short highlight, e.g. "Best seller".
  final String? badge;
  final String description;

  /// The package's own price; priced services replace it with their sum.
  final int fixedPrice;
  final String duration;
  final List<Deliverable> deliverables;

  /// Free-text lines: setups, outfits, makeup, celebrations, props…
  final List<String> inclusions;
  final List<String> bonuses;

  /// Optional bookable services inside this package (Haldi, Mehendi,
  /// Reception…). When present, the package price is always the sum of its
  /// services: Haldi 3 + Mehendi 5 + Reception 2 = Wedding 10.
  /// When none has a price this is a [combo]: one price, booked whole.
  final List<SubPackage> parts;

  const Package({
    required this.id,
    required this.name,
    required this.occasion,
    this.groupId,
    this.category,
    this.badge,
    this.description = '',
    required int price,
    required this.duration,
    this.deliverables = const [],
    this.inclusions = const [],
    this.bonuses = const [],
    this.parts = const [],
  }) : fixedPrice = price;

  bool get combo => parts.isNotEmpty && parts.every((p) => !p.hasPrice);

  /// Has services a client can pick from. False for a combo.
  bool get hasParts => parts.isNotEmpty && !combo;
  int get partsTotal => parts.fold(0, (s, p) => s + p.price);

  /// Complete package price: the sum of all services, or the fixed price
  /// for a package without services.
  int get price => hasParts ? partsTotal : fixedPrice;

  /// Price for the chosen services. Removing a service removes exactly its price.
  int priceFor(Iterable<SubPackage> chosen) =>
      hasParts ? chosen.fold(0, (s, p) => s + p.price) : fixedPrice;

  static const occasions = [
    'Wedding',
    'Pre-wedding',
    'Birthday',
    'Maternity',
    'Newborn',
    'Engagement',
    'Family',
    'Corporate',
    'Brand collab',
    'Fashion',
    'Beauty',
    'Event',
    'Other',
  ];

  static IconData occasionIcon(String o) => switch (o) {
    'Wedding' => Icons.favorite_rounded,
    'Pre-wedding' => Icons.favorite_border_rounded,
    'Birthday' => Icons.cake_rounded,
    'Maternity' => Icons.pregnant_woman_rounded,
    'Newborn' => Icons.child_friendly_rounded,
    'Engagement' => Icons.diamond_rounded,
    'Family' => Icons.family_restroom_rounded,
    'Corporate' => Icons.business_center_rounded,
    'Brand collab' => Icons.handshake_rounded,
    'Fashion' => Icons.checkroom_rounded,
    'Beauty' => Icons.face_retouching_natural_rounded,
    'Event' => Icons.celebration_rounded,
    _ => Icons.auto_awesome_rounded,
  };

  IconData get icon => occasionIcon(occasion);
  String get deliverablesLine =>
      deliverables.map((d) => d.toString()).join(' · ');
}

/// Something a main package comes with. [optional] ones cost extra.
class Facility {
  final String name;
  final String description;
  final bool optional;
  const Facility(this.name, {this.description = '', this.optional = false});
}

/// One titled section of a main package's terms & conditions.
class TermsSection {
  final String title;
  final List<String> points;
  const TermsSection(this.title, this.points);
}

/// A main package ("Maternity Shoots"). Its sub packages are the [Package]s
/// with this id as their `groupId`, and add-ons can belong to it the same way.
class PackageGroup {
  static const maxGroups = 20, maxFacilities = 30, maxTerms = 20, maxPoints = 15;
  final String id;
  final String name;
  final String? category;
  final String description;
  final String? coverUrl;
  final List<Facility> facilities;
  final List<TermsSection> terms;

  /// The partner's own stated amount. Only shown: checkout charges the app's advance.
  final int? bookingAmount;
  final bool active;
  final int sortOrder;

  const PackageGroup({
    required this.id,
    required this.name,
    this.category,
    this.description = '',
    this.coverUrl,
    this.facilities = const [],
    this.terms = const [],
    this.bookingAmount,
    this.active = true,
    this.sortOrder = 0,
  });

  PackageGroup copyWith({bool? active, int? sortOrder}) => PackageGroup(
        id: id,
        name: name,
        category: category,
        description: description,
        coverUrl: coverUrl,
        facilities: facilities,
        terms: terms,
        bookingAmount: bookingAmount,
        active: active ?? this.active,
        sortOrder: sortOrder ?? this.sortOrder,
      );
}

/// What a partner sells: main packages, and flat lists of every package and add-on.
class Catalogue {
  final List<PackageGroup> groups;
  final List<Package> packages;
  final List<AddOn> addOns;
  const Catalogue({this.groups = const [], this.packages = const [], this.addOns = const []});

  List<Package> packagesIn(String groupId) => [for (final p in packages) if (p.groupId == groupId) p];

  /// Packages to list on their own: in no main package we know of.
  List<Package> get loosePackages => [for (final p in packages) if (!groups.any((g) => g.id == p.groupId)) p];

  /// What clients see: no hidden or empty main packages.
  Catalogue get visible {
    final hidden = {for (final g in groups) if (!g.active) g.id};
    final shown = [for (final p in packages) if (!hidden.contains(p.groupId)) p];
    return Catalogue(
      groups: [for (final g in groups) if (g.active && shown.any((p) => p.groupId == g.id)) g],
      packages: shown,
      addOns: addOns,
    );
  }

  List<AddOn> addOnsFor(Package? p) => [for (final a in addOns) if (a.fits(p)) a];

  int? startingPrice(String groupId) =>
      packagesIn(groupId).map((p) => p.price).fold<int?>(null, (m, x) => m == null || x < m ? x : m);
}

/// One priced line of a quote or booking (package, event, add-on, hours…).
class BookingItem {
  final String kind;
  final String name;
  final int unitPrice;
  final int quantity;
  final int amount;
  const BookingItem({required this.kind, required this.name, required this.unitPrice, required this.quantity, required this.amount});

  /// "Studio hire × 3" when more than one.
  /// Studio lines already say it ("Studio time (2 h)"), so nothing is added.
  String get label => quantity > 1 && !name.contains('($quantity h)') ? '$name × $quantity' : name;
}

/// What the client wants to book. Sent to both `/bookings/quote` and `/bookings`;
/// the server works out every price.
class BookingRequest {
  final String partnerId;
  final List<DateTime> dates;

  /// Studios, by the hour.
  final int? startHour;
  final int? hours;

  /// Studios, whole day.
  final bool fullDay;

  /// Freelancers and creators. No package = day rate × dates.
  final String? packageId;
  final List<String> partIds;
  final List<String> addOnIds;
  final String shootType;
  final String location;
  final String notes;

  const BookingRequest({
    required this.partnerId,
    required this.dates,
    this.startHour,
    this.hours,
    this.fullDay = false,
    this.packageId,
    this.partIds = const [],
    this.addOnIds = const [],
    this.shootType = '',
    this.location = '',
    this.notes = '',
  });
}

/// `POST /bookings/quote`: the price, with the time checked as free.
class BookingQuote {
  final List<BookingItem> items;
  final int total;
  final int advance;
  final int balance;
  final int advancePercent;
  const BookingQuote({required this.items, required this.total, required this.advance, required this.balance, required this.advancePercent});
}

/// The Razorpay (or test-mode) order for a held booking's advance.
class PaymentOrder {
  final String gateway;
  final String keyId;
  final String orderId;
  final int amount;
  final int amountPaise;
  final String currency;
  final String name;
  final String description;
  final Map<String, String> prefill;
  const PaymentOrder({
    required this.gateway,
    required this.keyId,
    required this.orderId,
    required this.amount,
    required this.amountPaise,
    this.currency = 'INR',
    this.name = 'Art Crew',
    this.description = '',
    this.prefill = const {},
  });

  /// The server runs `PAYMENTS_MODE=mock`: no money moves.
  bool get isMock => gateway == 'mock';
}

/// Which buttons to show; the server decides per viewer.
class BookingActions {
  final bool pay, cancel, reschedule, review, accept, decline, complete, invoice;
  const BookingActions({
    this.pay = false,
    this.cancel = false,
    this.reschedule = false,
    this.review = false,
    this.accept = false,
    this.decline = false,
    this.complete = false,
    this.invoice = false,
  });
}

/// An advance or refund on a booking.
class BookingPayment {
  final String kind;
  final int amount;
  final String status;
  final String? method;
  final DateTime? createdAt;
  const BookingPayment({required this.kind, required this.amount, required this.status, this.method, this.createdAt});
  bool get isRefund => kind == 'refund';
}

/// The partner's share of one booking.
class BookingEarnings {
  final int commissionPercent;
  final int commission;
  final int payoutFromPlatform;
  final int balanceToCollect;
  const BookingEarnings({required this.commissionPercent, required this.commission, required this.payoutFromPlatform, required this.balanceToCollect});
}

/// `GET /partners/me/earnings`: one month's totals.
class MonthEarnings {
  final int commissionPercent;
  final int bookings;
  final int completed;
  final int cancelled;
  final int bookingValue;
  final int advanceCollected;
  final int commission;
  final int payoutFromPlatform;
  final int balanceToCollect;
  const MonthEarnings({
    this.commissionPercent = 0,
    this.bookings = 0,
    this.completed = 0,
    this.cancelled = 0,
    this.bookingValue = 0,
    this.advanceCollected = 0,
    this.commission = 0,
    this.payoutFromPlatform = 0,
    this.balanceToCollect = 0,
  });
}

/// A booking as the server sends it. Never edited locally: every action
/// returns a fresh one.
class Booking {
  final String id;

  /// Human reference, e.g. AC1042.
  final String code;
  final BookingStatus status;
  final String shootType;

  final String partnerId;
  final VendorType partnerType;
  final String partnerName;
  final String partnerArea;
  final String? partnerAvatar;
  final String clientName;
  final String? clientAvatar;

  final String? packageId;
  final String? packageName;

  /// Shoot dates (IST), in order.
  final List<DateTime> dates;

  /// Set for hourly studio bookings only.
  final int? startHour;
  final int? hours;

  final String location;
  final String notes;
  final List<BookingItem> items;
  final int total;
  final int advance;
  final int balance;
  final int refundAmount;

  final DateTime? holdExpiresAt;
  final DateTime? paidAt;
  final DateTime? respondBy;
  final String? cancelledBy;
  final String? cancelReason;
  final bool reviewed;
  final DateTime createdAt;
  final BookingActions actions;

  /// What the client would get back by cancelling now.
  final ({int percent, int amount})? cancelPreview;

  /// Detail endpoints only.
  final List<BookingPayment> payments;

  /// Partner's view only.
  final BookingEarnings? earnings;

  Booking({
    required this.id,
    required this.code,
    required this.status,
    this.shootType = '',
    required this.partnerId,
    this.partnerType = VendorType.photographer,
    required this.partnerName,
    this.partnerArea = '',
    this.partnerAvatar,
    this.clientName = 'Client',
    this.clientAvatar,
    this.packageId,
    this.packageName,
    required this.dates,
    this.startHour,
    this.hours,
    this.location = '',
    this.notes = '',
    this.items = const [],
    required this.total,
    required this.advance,
    required this.balance,
    this.refundAmount = 0,
    this.holdExpiresAt,
    this.paidAt,
    this.respondBy,
    this.cancelledBy,
    this.cancelReason,
    this.reviewed = false,
    DateTime? createdAt,
    this.actions = const BookingActions(),
    this.cancelPreview,
    this.payments = const [],
    this.earnings,
  }) : createdAt = createdAt ?? DateTime.now();

  DateTime get start => dates.first;
  bool get isHourly => startHour != null && hours != null;

  /// Not finished yet: unpaid, waiting or confirmed.
  bool get isActive => status == BookingStatus.held || status == BookingStatus.pending || status == BookingStatus.confirmed;

  /// Paid for and still ahead (or today).
  bool get isAhead =>
      (status == BookingStatus.pending || status == BookingStatus.confirmed) && !dates.last.isBefore(dayOnly(DateTime.now()));

  /// "Wedding Functions", "Full day" or "11:00 AM – 2:00 PM".
  String get slotLabel => packageName != null
      ? packageName!
      : isHourly
          ? '${hourLabel(startHour!)} – ${hourLabel(startHour! + hours!)}'
          : tr('Full day');

  /// "Sun, 14 Feb" or "Sun, 14 Feb + 2 more".
  String get datesShort => dates.length == 1 ? relativeDay(start) : tr('{0} + {1} more', [relativeDay(start), dates.length - 1]);
}

/// A bell item (`GET /notifications`) or a banner for a live event.
class AppNotification {
  final String id;

  /// Server type, e.g. `booking_confirmed` (see PHASE5_API.md).
  final String type;
  final NotifKind kind;
  final String title;
  final String body;

  /// Where a tap goes: `screen` = booking | chat | kyc, plus ids.
  final Map<String, String> data;
  final DateTime time;
  bool read;

  AppNotification({
    required this.id,
    this.type = '',
    required this.kind,
    required this.title,
    required this.body,
    this.data = const {},
    DateTime? time,
    this.read = false,
  }) : time = time ?? DateTime.now();

  IconData get icon => switch (kind) {
    NotifKind.booking => Icons.event_available_rounded,
    NotifKind.payment => Icons.account_balance_wallet_rounded,
    NotifKind.reminder => Icons.alarm_rounded,
    NotifKind.message => Icons.chat_bubble_rounded,
    NotifKind.offer => Icons.local_offer_rounded,
    NotifKind.review => Icons.star_rounded,
    NotifKind.kyc => Icons.verified_user_rounded,
    NotifKind.enquiry => Icons.request_quote_rounded,
    NotifKind.gallery => Icons.photo_library_rounded,
    NotifKind.support => Icons.support_agent_rounded,
    NotifKind.shortlist => Icons.playlist_add_check_rounded,
  };

  /// Monochrome on purpose: icons carry the meaning, colour stays on-brand.
  Color get color => AppColors.text;
}

/// The signed-in account, from `GET /me` (or the auth result).
class AppUser {
  final String id;
  final String name;
  final String email;
  final String? phone;

  /// `customer`, `vendor_owner`, `vendor_member`, `admin`, `support`, `finance`.
  final String role;

  /// Full image URL (uploaded through `POST /uploads`).
  final String? avatar;
  final String area;
  final String language;
  final bool emailVerified;
  final bool phoneVerified;
  final DateTime? createdAt;

  const AppUser({
    this.id = '',
    required this.name,
    required this.email,
    this.phone,
    this.role = 'customer',
    this.avatar,
    this.area = 'Ludhiana',
    this.language = 'en',
    this.emailVerified = false,
    this.phoneVerified = false,
    this.createdAt,
  });

  bool get isPartner => role == 'vendor_owner' || role == 'vendor_member';
  bool get isVendorOwner => role == 'vendor_owner';
  bool get isVendorMember => role == 'vendor_member';

  /// Art Crew staff who can open the KYC review queue.
  bool get isStaff => role == 'admin' || role == 'support';
}

/// Lifecycle of a partner profile on the server.
enum PartnerStatus { draft, pendingKyc, live, suspended }

extension PartnerStatusX on PartnerStatus {
  static PartnerStatus parse(String? s) => switch (s) {
        'pending_kyc' => PartnerStatus.pendingKyc,
        'live' => PartnerStatus.live,
        'suspended' => PartnerStatus.suspended,
        _ => PartnerStatus.draft,
      };
  String get label => switch (this) {
        PartnerStatus.draft => tr('Draft'),
        PartnerStatus.pendingKyc => tr('In review'),
        PartnerStatus.live => tr('Live'),
        PartnerStatus.suspended => tr('Suspended'),
      };
}

/// A saved location (`/me/addresses`).
class Address {
  final String id;
  final String label;
  final String line1;
  final String? line2;
  final String? landmark;
  final String? area;
  final String? city;
  final String? state;
  final String? pincode;
  final bool isDefault;

  const Address({
    required this.id,
    this.label = 'Home',
    required this.line1,
    this.line2,
    this.landmark,
    this.area,
    this.city,
    this.state,
    this.pincode,
    this.isDefault = false,
  });

  String get oneLine => [line1, line2, landmark, area, city, pincode]
      .where((e) => e != null && e.trim().isNotEmpty)
      .join(', ');
}

/// A signed-in device (`/me/sessions`).
class DeviceSession {
  final String id;
  final String app;
  final String? platform;
  final String? deviceName;
  final String? ip;
  final DateTime? lastUsed;
  final bool isCurrent;
  const DeviceSession({
    required this.id,
    required this.app,
    this.platform,
    this.deviceName,
    this.ip,
    this.lastUsed,
    this.isCurrent = false,
  });
}

/// Client preferences (`/me/preferences`).
class Preferences {
  final List<String> categories;
  final List<String> styles;
  final int? budgetMin;
  final int? budgetMax;
  final Map<String, bool> channels;
  const Preferences({
    this.categories = const [],
    this.styles = const [],
    this.budgetMin,
    this.budgetMax,
    this.channels = const {'push': true, 'sms': true, 'email': true, 'whatsapp': false},
  });
}

/// One day from `GET /partners/{id}/availability`.
class DayAvailability {
  final DateTime date;
  final bool available;

  /// Studios: slot start hours that cannot be booked.
  final Set<int> busyHours;

  /// `past`, `not_working`, `blocked` or `booked` when unavailable.
  final String? reason;
  const DayAvailability(this.date, this.available, {this.busyHours = const {}, this.reason});
}

/// Which sign-in options the server has switched on (`GET /auth/config`).
class AuthConfig {
  final bool passwordLogin;
  final bool otpRequired;
  final bool otpAvailable;
  final bool google;
  final bool apple;
  const AuthConfig({
    this.passwordLogin = true,
    this.otpRequired = false,
    this.otpAvailable = false,
    this.google = false,
    this.apple = false,
  });
}
