// Phase 4: KYC rules, JSON shapes from PHASE4_API.md, and the upload →
// submit → admin review round trip against a fake server.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/art_crew_api.dart';
import 'package:tangoproductions/data/kyc.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/state/app_state.dart';

/// In-memory KYC server: private uploads, submit, admin approve / reject.
class FakeKycApi {
  final calls = <String>[];
  final uploaded = <String>{};
  final usedKeys = <String>{};
  final putHeaders = <Map<String, String>>[];
  Map<String, dynamic>? submission;
  String partnerStatus = 'pending_kyc';
  bool verified = false;
  int _n = 0;

  http.Client get client => MockClient(_handle);

  http.Response _ok(Object? data, {int status = 200}) => http.Response(jsonEncode({'success': true, 'message': 'ok', 'data': data}), status);
  http.Response _err(int status, String code, [List<Map<String, String>> errors = const []]) =>
      http.Response(jsonEncode({'success': false, 'message': code, 'code': code, 'errors': errors}), status);

  Map<String, dynamic> _mine() => submission == null
      ? {'status': 'not_submitted', 'can_submit': true, 'details': null, 'documents': []}
      : {
          'status': submission!['status'],
          'can_submit': submission!['status'] == 'rejected',
          'rejection_reason': submission!['rejection_reason'],
          'submitted_at': '2026-12-17T10:30:00.000Z',
          'reviewed_at': null,
          'details': {
            'legal_name': submission!['legal_name'],
            'aadhaar': 'XXXX XXXX ${(submission!['aadhaar_number'] as String).replaceAll(' ', '').substring(8)}',
            'pan': 'XXXXXX${(submission!['pan'] as String).substring(6)}',
            'gstin': submission!['gstin'],
            'payout_method': submission!['payout_method'],
            'bank_account_name': submission!['bank_account_name'],
            'bank_account': submission!['bank_account_number'] == null ? null : 'XXXXXXXX6789',
            'bank_ifsc': submission!['bank_ifsc'],
            'upi_id': submission!['upi_id'],
          },
          'documents': [
            for (final k in (submission!['documents'] as Map).keys)
              {'doc_type': k, 'label': KycDocTypeX.parse(k)!.label, 'content_type': 'application/pdf', 'uploaded_at': '2026-12-17T10:00:00.000Z'},
          ],
        };

  Map<String, dynamic> _admin() => {
        'id': 'k1',
        'status': submission!['status'],
        'partner': {'id': 'p1', 'display_name': 'Lens & Light', 'type': 'freelancer', 'status': partnerStatus, 'verified': verified},
        'legal_name': submission!['legal_name'],
        'aadhaar': 'XXXX XXXX 0124',
        'pan': submission!['pan'],
        'payout_method': submission!['payout_method'],
        'bank_account_number': submission!['bank_account_number'],
        'rejection_reason': submission!['rejection_reason'],
        'documents': [
          {'doc_type': 'pan', 'label': 'PAN card', 'content_type': 'application/pdf', 'key': 'kyc/p1/pan/x.pdf', 'view_url': 'https://s3.example/kyc/p1/pan/x.pdf?sig'},
        ],
        'view_expires_in': 300,
      };

  Future<http.Response> _handle(http.Request r) async {
    if (r.url.host == 's3.example') {
      calls.add('PUT ${r.url.path}');
      putHeaders.add(r.headers);
      uploaded.add(r.url.path.substring(1));
      return http.Response('', 200);
    }
    final path = r.url.path.split('/api/v1').last;
    calls.add('${r.method} $path');
    final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;

    if (path == '/partners/me/kyc/uploads') {
      final key = 'kyc/p1/${body['doc_type']}/2026-12-17/u${++_n}.pdf';
      return _ok({
        'upload_url': 'https://s3.example/$key',
        'method': 'PUT',
        'headers': {'Content-Type': body['content_type']},
        'key': key,
        'expires_in': 900,
      }, status: 201);
    }
    if (path == '/partners/me/kyc' && r.method == 'GET') return _ok(_mine());
    if (path == '/partners/me/kyc' && r.method == 'POST') {
      if (submission?['status'] == 'pending') return _err(409, 'KYC_PENDING');
      if (submission?['status'] == 'approved') return _err(409, 'KYC_ALREADY_APPROVED');
      final docs = (body['documents'] as Map).cast<String, String>();
      if (docs.values.any(usedKeys.contains)) return _err(409, 'DOCUMENT_REUSED');
      final missing = [
        for (final t in ['aadhaar_front', 'aadhaar_back', 'pan', if (body['payout_method'] == 'bank') 'bank_proof'])
          if (!uploaded.contains(docs[t])) {'field': 'documents.$t', 'message': 'Upload your ${KycDocTypeX.parse(t)!.label}'},
      ];
      if (missing.isNotEmpty) return _err(422, 'INVALID_DOCUMENTS', missing);
      usedKeys.addAll(docs.values);
      submission = {...body, 'status': 'pending'};
      return _ok(_mine(), status: 201);
    }
    if (path == '/admin/kyc') return _ok([]);
    if (path == '/admin/kyc/k1') return _ok(_admin());
    if (path == '/admin/kyc/k1/approve') {
      if (submission!['status'] != 'pending') return _err(409, 'KYC_NOT_PENDING');
      submission!['status'] = 'approved';
      verified = true;
      if (partnerStatus == 'pending_kyc') partnerStatus = 'live';
      return _ok(_admin());
    }
    if (path == '/admin/kyc/k1/reject') {
      if (submission!['status'] != 'pending') return _err(409, 'KYC_NOT_PENDING');
      submission!['status'] = 'rejected';
      submission!['rejection_reason'] = body['reason'];
      return _ok(_admin());
    }
    if (path == '/partners/me') {
      return _ok({'id': 'p1', 'type': 'freelancer', 'name': 'Lens & Light', 'status': partnerStatus, 'verified': verified});
    }
    if (path == '/partners/me/blocks') return _ok([]);
    return _err(404, 'NOT_FOUND');
  }
}

const _pdf = [0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('checks', () {
    test('Aadhaar is sent as 12 digits, however it was typed', () {
      for (final typed in ['2345 6789 0124', '2345-6789-0124', ' 234567890124 ']) {
        final json = KycSubmission(legalName: 'A B', aadhaarNumber: typed, pan: 'ABCPS1234F', payoutMethod: PayoutMethod.upi, documents: const {}).toJson();
        expect(json['aadhaar_number'], '234567890124');
      }
    });

    test('server field names are put in plain words', () {
      expect(plainFieldMessage('aadhaar_number', 'aadhaar_number is not a valid 12-digit Aadhaar number'),
          'Aadhaar number is not a valid 12-digit Aadhaar number');
      expect(plainFieldMessage('bank_ifsc', 'bank_ifsc is required'), 'Bank IFSC is required');
      expect(plainFieldMessage('documents.pan', 'documents.pan is missing'), 'PAN is missing');
      expect(plainFieldMessage('email', 'Enter a valid email'), 'Enter a valid email');
      expect(plainFieldMessage('', 'Something is wrong'), 'Something is wrong');
    });

    test('Aadhaar checksum (Verhoeff)', () {
      expect(validAadhaar('2345 6789 0124'), isTrue);
      expect(validAadhaar('2345-6789-0124'), isTrue);
      expect(validAadhaar('2345 6789 0125'), isFalse); // one digit off
      expect(validAadhaar('2345 6789 012'), isFalse);
      expect(validAadhaar('1345 6789 0124'), isFalse); // can't start with 0/1
    });
    test('PAN, GSTIN, IFSC, account, UPI', () {
      expect(validPan('ABCPS1234F'), isTrue);
      expect(validPan('abcps1234f'), isTrue);
      expect(validPan('ABCP1234F'), isFalse);
      expect(validGstin('03ABCPS1234F1Z5'), isTrue);
      expect(validGstin('03ABCPS1234F1Y5'), isFalse);
      expect(validIfsc('HDFC0001234'), isTrue);
      expect(validIfsc('HDFC1001234'), isFalse);
      expect(validAccountNumber('50100123456789'), isTrue);
      expect(validAccountNumber('12345678'), isFalse);
      expect(validUpi('studio@okhdfcbank'), isTrue);
      expect(validUpi('studio'), isFalse);
      expect(formatAadhaar('234567890124'), '2345 6789 0124');
    });
    test('content type from bytes, not the name', () {
      expect(kycContentTypeOf(_pdf), 'application/pdf');
      expect(kycContentTypeOf(const [0xFF, 0xD8, 0xFF, 0xE0]), 'image/jpeg');
      expect(() => kycContentTypeOf(const [0x47, 0x49, 0x46, 0x38]), throwsA(isA<ApiException>()));
    });
    test('required documents follow GSTIN and payout', () {
      expect(requiredKycDocs(hasGstin: false, payout: PayoutMethod.upi), [KycDocType.aadhaarFront, KycDocType.aadhaarBack, KycDocType.pan]);
      expect(requiredKycDocs(hasGstin: true, payout: PayoutMethod.bank), contains(KycDocType.gstCertificate));
      expect(requiredKycDocs(hasGstin: true, payout: PayoutMethod.bank), contains(KycDocType.bankProof));
    });
  });

  group('JSON', () {
    test('not submitted', () {
      final s = kycStatusFromJson({'status': 'not_submitted', 'can_submit': true, 'details': null, 'documents': []});
      expect(s.status, KycState.notSubmitted);
      expect(s.canSubmit, isTrue);
      expect(s.details, isNull);
    });
    test('UPI submission body leaves out bank fields and bank_proof', () {
      final j = const KycSubmission(
        legalName: ' Harpreet Singh ',
        aadhaarNumber: '2345 6789 0124',
        pan: 'abcps1234f',
        payoutMethod: PayoutMethod.upi,
        upiId: 'studio@okhdfcbank',
        bankAccountNumber: '50100123456789',
        documents: {KycDocType.pan: 'k1', KycDocType.bankProof: 'k2', KycDocType.gstCertificate: 'k3'},
      ).toJson();
      expect(j['pan'], 'ABCPS1234F');
      expect(j['legal_name'], 'Harpreet Singh');
      expect(j['payout_method'], 'upi');
      expect(j.containsKey('bank_account_number'), isFalse);
      expect(j.containsKey('gstin'), isFalse);
      expect(j['documents'], {'pan': 'k1'});
    });
    test('admin queue row', () {
      final it = kycQueueItemFromJson({
        'id': 'c1',
        'status': 'pending',
        'legal_name': 'Harpreet Singh',
        'payout_method': 'bank',
        'has_gstin': true,
        'submitted_at': '2026-12-17T10:30:00.000Z',
        'partner': {'id': 'p1', 'display_name': 'Lens & Light', 'type': 'freelancer', 'status': 'pending_kyc', 'verified': false},
        'owner': {'id': 'u1', 'name': 'Harpreet Singh', 'phone': '+919876543210', 'email': 'h@x.in'},
      });
      expect(it.partner.type, VendorType.photographer);
      expect(it.partner.status, PartnerStatus.pendingKyc);
      expect(it.hasGstin, isTrue);
      expect(it.owner.phone, '+919876543210');
    });
    test('view links expire', () {
      final d = kycSubmissionFromJson({'id': 'x', 'view_expires_in': 300}, fetchedAt: DateTime.now().subtract(const Duration(minutes: 6)));
      expect(d.linksExpired, isTrue);
    });
  });

  group('round trip', () {
    late FakeKycApi api;
    late AppState app;
    setUp(() {
      api = FakeKycApi();
      ApiClient.instance.httpClient = api.client;
      ApiClient.instance.tokens.access = 'tok';
      app = AppState()
        ..debugSeed(
          user: const AppUser(id: 'u1', name: 'Harpreet', email: 'h@x.in', role: 'vendor_owner'),
          role: Role.vendor,
          status: PartnerStatus.pendingKyc,
        );
    });

    Future<Map<KycDocType, String>> uploadAll() async => {
          for (final t in [KycDocType.aadhaarFront, KycDocType.aadhaarBack, KycDocType.pan, KycDocType.bankProof])
            t: await app.uploadKycDocument(t, _pdf),
        };

    KycSubmission sub(Map<KycDocType, String> docs) => KycSubmission(
          legalName: 'Harpreet Singh',
          aadhaarNumber: '2345 6789 0124',
          pan: 'ABCPS1234F',
          payoutMethod: PayoutMethod.bank,
          bankAccountName: 'Harpreet Singh',
          bankAccountNumber: '50100123456789',
          bankIfsc: 'HDFC0001234',
          documents: docs,
        );

    test('upload is a private PUT without the auth header', () async {
      final key = await app.uploadKycDocument(KycDocType.pan, _pdf);
      expect(key, startsWith('kyc/p1/pan/'));
      expect(api.putHeaders.single.containsKey('Authorization'), isFalse);
      expect(api.putHeaders.single['Content-Type'], 'application/pdf');
    });

    test('submit → pending → approve → verified and live', () async {
      await app.loadKyc();
      expect(app.kyc.status, KycState.notSubmitted);
      final s = await app.submitKyc(sub(await uploadAll()));
      expect(s.status, KycState.pending);
      expect(s.canSubmit, isFalse);
      expect(s.details!.pan, 'XXXXXX234F');
      await expectLater(app.submitKyc(sub(await uploadAll())), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'KYC_PENDING')));

      final approved = await ArtCrewApi.approveKyc('k1');
      expect(approved.status, KycState.approved);
      await expectLater(ArtCrewApi.approveKyc('k1'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'KYC_NOT_PENDING')));

      await app.loadKyc();
      expect(app.kyc.status, KycState.approved);
      expect(app.partnerStatus, PartnerStatus.live);
      expect(app.myVendor?.verified, isTrue);
    });

    test('rejected → resubmit needs fresh uploads', () async {
      final docs = await uploadAll();
      await app.submitKyc(sub(docs));
      await ArtCrewApi.rejectKyc('k1', 'PAN photo is blurry. Please upload a clear scan.');
      await app.loadKyc();
      expect(app.kyc.status, KycState.rejected);
      expect(app.kyc.canSubmit, isTrue);
      expect(app.kyc.rejectionReason, contains('blurry'));
      await expectLater(app.submitKyc(sub(docs)), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'DOCUMENT_REUSED')));
      final again = await app.submitKyc(sub(await uploadAll()));
      expect(again.status, KycState.pending);
    });

    test('missing document → INVALID_DOCUMENTS with the field', () async {
      final docs = await uploadAll()..remove(KycDocType.bankProof);
      try {
        await app.submitKyc(sub(docs));
        fail('should throw');
      } on ApiException catch (e) {
        expect(e.code, 'INVALID_DOCUMENTS');
        expect(e.errors.single.field, 'documents.bank_proof');
      }
    });
  });
}
