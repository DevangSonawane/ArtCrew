// Parses JSON shaped like the Art Crew API (Phase 1 & 2 spec) into app models.
import 'package:flutter_test/flutter_test.dart';
import 'package:tangoproductions/data/api/api_client.dart' show ApiException;
import 'package:tangoproductions/data/api/art_crew_api.dart' show imageTypeOf;
import 'package:tangoproductions/data/api/mappers.dart';
import 'package:tangoproductions/data/models.dart';

void main() {
  test('PartnerCard → Vendor', () {
    final v = vendorFromJson({
      'id': 'p_1',
      'type': 'freelancer',
      'name': 'Aman Lens',
      'tagline': 'Candid weddings',
      'area': 'Model Town',
      'rating': 4.8,
      'review_count': 12,
      'starting_price': 25000,
      'day_rate': 18000,
      'cover': 'https://cdn.example.com/c.jpg',
      'avatar': 'https://cdn.example.com/a.jpg',
      'specialties': ['Wedding', 'Pre-wedding'],
      'verified': true,
      'experience_years': 6,
    });
    expect(v.type, VendorType.photographer);
    expect(v.name, 'Aman Lens');
    expect(v.fromPrice, 25000);
    expect(v.dayRate, 18000);
    expect(v.specialties, contains('Wedding'));
    expect(v.verified, isTrue);
  });

  test('creator handle, followers and niches', () {
    final v = vendorFromJson({
      'id': 'p_2',
      'type': 'creator',
      'name': 'Foodie Ludhiana',
      'handle': 'foodieldh',
      'followers': 48000,
      'niches': ['Food'],
    });
    expect(v.type, VendorType.creator);
    expect(v.handle, '@foodieldh');
    expect(v.followers, '48K');
    expect(v.specialties, ['Food']);
    expect(followersValue('48K'), 48000);
    expect(followersValue('1.2M'), 1200000);
  });

  test('PartnerOwn status, schedule and checklist', () {
    final v = vendorFromJson({
      'id': 'p_3',
      'type': 'studio',
      'name': 'White Box',
      'status': 'pending_kyc',
      'work_days': [1, 2, 3, 4, 5],
      'open_hour': 9,
      'close_hour': 21,
      'hourly_rate': 1500,
      'min_hours': 2,
      'checklist': {
        'ready': false,
        'missing': [
          {'field': 'portfolio', 'message': 'Add at least 3 photos'},
        ],
      },
    });
    expect(v.status, PartnerStatus.pendingKyc);
    expect(v.workDays, {1, 2, 3, 4, 5});
    expect(v.closeHour, 21);
    expect(v.minHours, 2);
    expect(v.missing, ['Add at least 3 photos']);
  });

  test('package with parts round-trips', () {
    final p = packageFromJson({
      'id': 'pk_1',
      'name': 'Wedding',
      'occasion': 'Wedding',
      'price': 90000,
      'deliverables': [
        {'count': 10, 'label': 'reels'},
      ],
      'parts': [
        {'name': 'Haldi', 'price': 30000, 'deliverables': []},
        {'name': 'Wedding day', 'price': 60000, 'deliverables': []},
      ],
    });
    expect(p.parts.length, 2);
    final json = packageToJson(p);
    expect(json.containsKey('price'), isFalse, reason: 'price is only sent for packages without parts');
    expect((json['parts'] as List).length, 2);
  });

  test('availability day', () {
    final d = dayAvailabilityFromJson({'date': '2026-12-20', 'available': false, 'reason': 'blocked', 'busy_hours': []})!;
    expect(d.date, DateTime(2026, 12, 20));
    expect(d.available, isFalse);
    expect(d.reason, 'blocked');
    expect(apiDate(DateTime(2026, 1, 5)), '2026-01-05');
  });

  test('auth config', () {
    final c = authConfigFromJson({
      'password_login': true,
      'signup_phone_otp_required': false,
      'phone_otp_available': false,
      'google_sign_in': false,
    });
    expect(c.otpRequired, isFalse);
    expect(c.google, isFalse);
  });

  test('image type comes from the bytes, not the file name', () {
    expect(imageTypeOf([0xFF, 0xD8, 0xFF, 0xE1]), 'image/jpeg'); // e.g. "scaled_1.png"
    expect(imageTypeOf([0x89, 0x50, 0x4E, 0x47]), 'image/png');
    expect(() => imageTypeOf('GIF89a'.codeUnits), throwsA(isA<ApiException>()));
  });
}
