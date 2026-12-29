// Home, categories, cities and autocomplete (HOME_APP_API.md): models, JSON
// and the small on-device cache. Every endpoint here is public.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../core/l10n.dart';
import 'api/mappers.dart';
import 'models.dart';

/// Languages the server translates discovery content into.
enum AppLang {
  en('English', 'English'),
  hi('हिन्दी', 'Hindi');

  /// Name in its own script, and in English.
  final String native, english;
  const AppLang(this.native, this.english);

  /// What the API takes as `lang`.
  String get code => name;

  static AppLang parse(Object? s) => values.where((l) => l.name == s).firstOrNull ?? en;
}

class AppCity {
  final String id, name, slug, state;
  final int partnerCount;
  const AppCity({required this.id, required this.name, required this.slug, this.state = '', this.partnerCount = 0});

  String get label => state.isEmpty ? name : '$name, $state';

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'slug': slug, 'state': state, 'partner_count': partnerCount};

  static AppCity? fromJson(dynamic j) {
    if (j is! Map || '${j['slug'] ?? ''}'.isEmpty) return null;
    return AppCity(
      id: '${j['id'] ?? ''}',
      name: '${j['name'] ?? j['slug']}',
      slug: '${j['slug']}',
      state: '${j['state'] ?? ''}',
      partnerCount: (j['partner_count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// What tapping a banner opens. Unknown types do nothing.
enum BannerLinkType { partner, category, search, url }

class HomeBanner {
  final String id, title, subtitle, imageUrl;

  /// Null for an image-only banner.
  final BannerLinkType? linkType;
  final String linkValue;
  const HomeBanner({required this.id, this.title = '', this.subtitle = '', required this.imageUrl, this.linkType, this.linkValue = ''});

  static HomeBanner fromJson(Map j) {
    final link = j['link'];
    final value = link is Map ? '${link['value'] ?? ''}'.trim() : '';
    var type = link is Map ? BannerLinkType.values.where((t) => t.name == link['type']).firstOrNull : null;
    if (value.isEmpty) type = null;
    // Only https ever leaves the app.
    if (type == BannerLinkType.url && Uri.tryParse(value)?.scheme != 'https') type = null;
    return HomeBanner(
      id: '${j['id'] ?? ''}',
      title: '${j['title'] ?? ''}',
      subtitle: '${j['subtitle'] ?? ''}',
      imageUrl: '${j['image_url'] ?? ''}',
      linkType: type,
      linkValue: value,
    );
  }
}

class ServiceCategory {
  final String slug, name;
  final Map<String, String> names;
  final String? iconUrl, imageUrl;
  final Set<VendorType> partnerTypes;
  final int partnerCount;
  const ServiceCategory({
    required this.slug,
    required this.name,
    this.names = const {},
    this.iconUrl,
    this.imageUrl,
    this.partnerTypes = const {},
    this.partnerCount = 0,
  });

  /// Follows a language switch without another call.
  String nameIn(AppLang lang) => names[lang.code] ?? names['en'] ?? name;

  /// The English name: what partners' specialties are matched on.
  String get tag => names['en'] ?? name;

  static ServiceCategory? fromJson(dynamic j) {
    if (j is! Map || '${j['slug'] ?? ''}'.isEmpty) return null;
    String? url(String k) => '${j[k] ?? ''}'.isEmpty ? null : '${j[k]}';
    final names = j['names'];
    return ServiceCategory(
      slug: '${j['slug']}',
      name: '${j['name'] ?? j['slug']}',
      names: {
        if (names is Map)
          for (final e in names.entries)
            if ('${e.value ?? ''}'.isNotEmpty) '${e.key}': '${e.value}',
      },
      iconUrl: url('icon_url'),
      imageUrl: url('image_url'),
      partnerTypes: {for (final t in (j['partner_types'] as List? ?? const [])) partnerTypeFromApi('$t')},
      partnerCount: (j['partner_count'] as num?)?.toInt() ?? 0,
    );
  }

  static List<ServiceCategory> listFrom(dynamic l) => [if (l is List) for (final c in l) ?fromJson(c)];
}

class HomeSection {
  final String key, title;
  final VendorType? type;
  final List<Vendor> partners;
  const HomeSection({required this.key, required this.title, this.type, required this.partners});

  /// "See all" for this row.
  PartnerQuery get seeAll => switch (key) {
        'top_rated' => const PartnerQuery(sort: PartnerSort.rating),
        'new' => const PartnerQuery(sort: PartnerSort.newest),
        _ => PartnerQuery(type: type),
      };
}

class HomeFeed {
  final AppCity? city;
  final List<HomeBanner> banners;
  final List<ServiceCategory> categories;
  final List<HomeSection> sections;
  const HomeFeed({this.city, this.banners = const [], this.categories = const [], this.sections = const []});

  static HomeFeed fromJson(Map<String, dynamic> j) => HomeFeed(
        city: AppCity.fromJson(j['city']),
        banners: [
          for (final b in (j['banners'] as List? ?? const []))
            if (b is Map && '${b['image_url'] ?? ''}'.isNotEmpty) HomeBanner.fromJson(b),
        ],
        categories: ServiceCategory.listFrom(j['categories']),
        sections: [
          for (final s in (j['sections'] as List? ?? const []))
            if (s is Map && s['partners'] is List && (s['partners'] as List).isNotEmpty)
              HomeSection(
                key: '${s['key'] ?? ''}',
                title: '${s['title'] ?? ''}',
                type: s['type'] == null ? null : partnerTypeFromApi('${s['type']}'),
                partners: [for (final p in s['partners'] as List) if (p is Map<String, dynamic>) vendorFromJson(p)],
              ),
        ],
      );
}

enum PartnerSort {
  rating('rating', 'Top rated'),
  reviews('reviews', 'Most reviewed'),
  newest('newest', 'Newest'),
  priceLow('price_asc', 'Price: low to high'),
  priceHigh('price_desc', 'Price: high to low');

  final String api, _label;
  const PartnerSort(this.api, this._label);

  String get label => tr(_label);
}

/// Filters of `GET /partners`. A null sort leaves the order to the server.
class PartnerQuery {
  final VendorType? type;

  /// Category slug.
  final String? category;
  final String? area;
  final int? priceMin, priceMax;
  final PartnerSort? sort;
  const PartnerQuery({this.type, this.category, this.area, this.priceMin, this.priceMax, this.sort});

  PartnerQuery withType(VendorType? t) =>
      PartnerQuery(type: t, category: category, area: area, priceMin: priceMin, priceMax: priceMax, sort: sort);

  Map<String, dynamic> toQuery() => {
        'type': type == null ? null : partnerTypeToApi(type!),
        'category': category,
        'area': area,
        'price_min': priceMin,
        'price_max': priceMax,
        'sort': sort?.api,
      };
}

class PartnersPage {
  final List<Vendor> partners;
  final int totalPages;
  final int? total;
  const PartnersPage(this.partners, this.totalPages, this.total);
}

/// `GET /search/suggest`: up to five of each.
class Suggestions {
  final List<Vendor> partners;
  final List<ServiceCategory> categories;
  final List<(String area, int partnerCount)> areas;
  const Suggestions({this.partners = const [], this.categories = const [], this.areas = const []});

  bool get isEmpty => partners.isEmpty && categories.isEmpty && areas.isEmpty;

  static Suggestions fromJson(Map<String, dynamic> j) => Suggestions(
        partners: [for (final p in (j['partners'] as List? ?? const [])) if (p is Map<String, dynamic>) vendorFromJson(p)],
        categories: ServiceCategory.listFrom(j['categories']),
        areas: [
          for (final a in (j['areas'] as List? ?? const []))
            if (a is Map && '${a['area'] ?? ''}'.isNotEmpty) ('${a['area']}', (a['partner_count'] as num?)?.toInt() ?? 0),
        ],
      );
}

/// The chosen language and city, and the last `/home` answer for offline
/// launches. Public data only, so plain files are fine.
class DiscoveryStore {
  DiscoveryStore._();

  /// Tests only: an in-memory stand-in for the phone's storage.
  @visibleForTesting
  static Map<String, String>? debugMemory;

  static Future<void> _writes = Future.value();

  static Future<File> _file(String name) async => File('${(await getApplicationSupportDirectory()).path}/$name.json');

  static Future<Map<String, dynamic>?> _read(String name) async {
    try {
      final String? raw;
      if (debugMemory != null) {
        raw = debugMemory![name];
      } else {
        final f = await _file(name);
        raw = await f.exists() ? await f.readAsString() : null;
      }
      final j = raw == null ? null : jsonDecode(raw);
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null; // missing or damaged: same as never saved
    }
  }

  /// One write at a time, swapped in whole, so a killed app leaves no half file.
  static Future<void> _write(String name, Map<String, dynamic> v) => _writes = _writes.then((_) async {
        try {
          final raw = jsonEncode(v);
          if (debugMemory != null) {
            debugMemory![name] = raw;
            return;
          }
          final f = await _file(name);
          final tmp = await File('${f.path}.tmp').writeAsString(raw, flush: true);
          await tmp.rename(f.path);
        } catch (_) {
          // Best effort.
        }
      });

  /// Null until the user has picked once.
  static Future<(AppLang, AppCity?)?> loadPlace() async {
    final j = await _read('place');
    return j == null ? null : (AppLang.parse(j['lang']), AppCity.fromJson(j['city']));
  }

  static Future<void> savePlace(AppLang lang, AppCity? city) => _write('place', {'lang': lang.code, 'city': city?.toJson()});

  /// The saved home screen, if it is for this language and city.
  static Future<HomeFeed?> loadHome(AppLang lang, String? citySlug) async {
    final j = await _read('home');
    final data = j?['data'];
    if (j?['lang'] != lang.code || data is! Map<String, dynamic>) return null;
    try {
      final feed = HomeFeed.fromJson(data);
      return citySlug == null || feed.city?.slug == citySlug ? feed : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveHome(AppLang lang, Map<String, dynamic> data) => _write('home', {'lang': lang.code, 'data': data});
}
