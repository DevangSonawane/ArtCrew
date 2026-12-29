// Shortlists & Family Voting (SET5_APP_API.md Part 3).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../core/l10n.dart';
import 'api/mappers.dart' show vendorFromJson;
import 'models.dart';

String _s(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';
String? _sn(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

int _i(dynamic v, [int fallback = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;
DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
DateTime? _day(dynamic v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${v ?? ''}');
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

Map<String, dynamic> _map(dynamic v) => v is Map ? v.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};

class ShortlistShare {
  final String code;
  final String url;
  final String webPath;
  final DateTime? sharedAt;

  const ShortlistShare({
    required this.code,
    required this.url,
    this.webPath = '',
    this.sharedAt,
  });

  factory ShortlistShare.fromJson(Map<String, dynamic> j) => ShortlistShare(
        code: _s(j['code']),
        url: _s(j['url']),
        webPath: _s(j['web_path']),
        sharedAt: _dt(j['shared_at']),
      );
}

class ShortlistVoteEntry {
  final String name;
  final String vote; // 'up' or 'down'
  final String? comment;
  final DateTime? at;

  const ShortlistVoteEntry({
    required this.name,
    required this.vote,
    this.comment,
    this.at,
  });

  bool get isUp => vote == 'up';

  factory ShortlistVoteEntry.fromJson(Map<String, dynamic> j) => ShortlistVoteEntry(
        name: _s(j['name'], 'Family'),
        vote: _s(j['vote'], 'up'),
        comment: _sn(j['comment']),
        at: _dt(j['at']),
      );
}

class ShortlistVotes {
  final int up;
  final int down;
  final List<ShortlistVoteEntry> list;

  const ShortlistVotes({this.up = 0, this.down = 0, this.list = const []});

  factory ShortlistVotes.fromJson(Map<String, dynamic> j) => ShortlistVotes(
        up: _i(j['up']),
        down: _i(j['down']),
        list: [
          for (final e in (j['list'] as List? ?? const []))
            if (e is Map) ShortlistVoteEntry.fromJson(_map(e)),
        ],
      );
}

class ShortlistPartner {
  final Vendor partner;
  final String? note;
  final DateTime? addedAt;
  final ShortlistVotes votes;

  /// Family view only: `'up'`, `'down'`, or `null`.
  final String? myVote;

  const ShortlistPartner({
    required this.partner,
    this.note,
    this.addedAt,
    this.votes = const ShortlistVotes(),
    this.myVote,
  });

  factory ShortlistPartner.fromJson(Map<String, dynamic> j) => ShortlistPartner(
        partner: vendorFromJson(_map(j['partner'])),
        note: _sn(j['note']),
        addedAt: _dt(j['added_at']),
        votes: j['votes'] is Map ? ShortlistVotes.fromJson(_map(j['votes'])) : const ShortlistVotes(),
        myVote: _sn(j['my_vote']),
      );
}

class Shortlist {
  final String id;
  final String name;
  final DateTime? eventDate;
  final String? category;
  final ShortlistShare? share;
  final int partnerCount;
  final List<String> previewAvatars;
  final List<ShortlistPartner> partners;

  const Shortlist({
    required this.id,
    required this.name,
    this.eventDate,
    this.category,
    this.share,
    this.partnerCount = 0,
    this.previewAvatars = const [],
    this.partners = const [],
  });

  bool containsPartner(String partnerId) => partners.any((p) => p.partner.id == partnerId);

  factory Shortlist.fromJson(Map<String, dynamic> j) {
    final share = j['share'];
    final partners = [
      for (final p in (j['partners'] as List? ?? const []))
        if (p is Map) ShortlistPartner.fromJson(_map(p)),
    ];
    final avatars = [
      for (final a in (j['preview_avatars'] as List? ?? const []))
        if (a is String && a.isNotEmpty) a,
    ];
    return Shortlist(
      id: _s(j['id']),
      name: _s(j['name'], tr('Untitled list')),
      eventDate: _day(j['event_date']),
      category: _sn(j['category']),
      share: share is Map ? ShortlistShare.fromJson(_map(share)) : null,
      partnerCount: j.containsKey('partner_count') ? _i(j['partner_count']) : partners.length,
      previewAvatars: avatars,
      partners: partners,
    );
  }
}

class PublicShortlist {
  final String name;
  final DateTime? eventDate;
  final String? category;
  final String ownerName;
  final List<ShortlistPartner> partners;

  const PublicShortlist({
    required this.name,
    this.eventDate,
    this.category,
    this.ownerName = '',
    this.partners = const [],
  });

  factory PublicShortlist.fromJson(Map<String, dynamic> j) => PublicShortlist(
        name: _s(j['name'], 'Shortlist'),
        eventDate: _day(j['event_date']),
        category: _sn(j['category']),
        ownerName: _s(j['owner_name']),
        partners: [
          for (final p in (j['partners'] as List? ?? const []))
            if (p is Map) ShortlistPartner.fromJson(_map(p)),
        ],
      );
}

/// Persists this device's random `voter_key` and remembered `voter_name`
/// for anonymous family shortlist voting (SET5_APP_API.md section 3d).
class FamilyVoterIdentity {
  FamilyVoterIdentity._();

  @visibleForTesting
  static Directory? debugDir;

  @visibleForTesting
  static bool debugMemoryOnly = false;

  static String? _cachedKey;
  static String? _cachedName;

  static Future<File> _file() async {
    final dir = debugDir ?? await getApplicationSupportDirectory();
    return File('${dir.path}/shortlist_voter.json');
  }

  static Future<({String key, String? name})> load() async {
    if (_cachedKey != null) return (key: _cachedKey!, name: _cachedName);
    if (!debugMemoryOnly) {
      try {
        final f = await _file();
        if (await f.exists()) {
          final m = jsonDecode(await f.readAsString());
          if (m is Map && m['key'] is String && (m['key'] as String).length >= 8) {
            _cachedKey = m['key'] as String;
            _cachedName = _sn(m['name']);
            return (key: _cachedKey!, name: _cachedName);
          }
        }
      } catch (_) {}
    }
    final key = _generateKey();
    _cachedKey = key;
    await save(key: key, name: _cachedName);
    return (key: key, name: _cachedName);
  }

  static Future<void> save({required String key, String? name}) async {
    _cachedKey = key;
    _cachedName = name;
    if (debugMemoryOnly) return;
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({'key': key, if (name != null && name.isNotEmpty) 'name': name}));
    } catch (_) {}
  }

  @visibleForTesting
  static void resetMemory() {
    debugMemoryOnly = false;
    _cachedKey = null;
    _cachedName = null;
  }

  static String _generateKey() {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-';
    final r = Random.secure();
    return List.generate(24, (_) => chars[r.nextInt(chars.length)]).join();
  }
}
