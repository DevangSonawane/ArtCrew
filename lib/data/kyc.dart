// Phase 4: KYC (partner verification). Models, JSON parsing and the
// client-side checks that mirror the server's rules.
import '../core/l10n.dart';
import 'api/api_client.dart' show ApiException;
import 'api/mappers.dart' show partnerTypeFromApi;
import 'models.dart';

// ───────────────────────── Enums ─────────────────────────

enum KycState { notSubmitted, pending, approved, rejected }

extension KycStateX on KycState {
  static KycState parse(String? s) => switch (s) {
        'pending' => KycState.pending,
        'approved' => KycState.approved,
        'rejected' => KycState.rejected,
        _ => KycState.notSubmitted,
      };

  String get api => switch (this) {
        KycState.notSubmitted => 'not_submitted',
        KycState.pending => 'pending',
        KycState.approved => 'approved',
        KycState.rejected => 'rejected',
      };

  String get label => switch (this) {
        KycState.notSubmitted => tr('Not verified'),
        KycState.pending => tr('Under review'),
        KycState.approved => tr('Verified'),
        KycState.rejected => tr('Needs changes'),
      };
}

enum KycDocType { aadhaarFront, aadhaarBack, pan, gstCertificate, bankProof }

extension KycDocTypeX on KycDocType {
  String get api => switch (this) {
        KycDocType.aadhaarFront => 'aadhaar_front',
        KycDocType.aadhaarBack => 'aadhaar_back',
        KycDocType.pan => 'pan',
        KycDocType.gstCertificate => 'gst_certificate',
        KycDocType.bankProof => 'bank_proof',
      };

  String get label => switch (this) {
        KycDocType.aadhaarFront => tr('Aadhaar (front)'),
        KycDocType.aadhaarBack => tr('Aadhaar (back)'),
        KycDocType.pan => tr('PAN card'),
        KycDocType.gstCertificate => tr('GST certificate'),
        KycDocType.bankProof => tr('Cancelled cheque or bank statement'),
      };

  static KycDocType? parse(String? s) {
    for (final t in KycDocType.values) {
      if (t.api == s) return t;
    }
    return null;
  }
}

enum PayoutMethod { bank, upi }

// ───────────────────────── Partner side ─────────────────────────

/// Masked details as the partner sees them (`details` in GET /partners/me/kyc).
class KycDetails {
  final String legalName;
  final String aadhaar; // "XXXX XXXX 0124"
  final String pan; // "XXXXXX234F"
  final String? gstin;
  final PayoutMethod payoutMethod;
  final String? bankAccountName;
  final String? bankAccount; // "XXXXXXXX6789"
  final String? bankIfsc;
  final String? upiId;
  const KycDetails({
    required this.legalName,
    required this.aadhaar,
    required this.pan,
    this.gstin,
    this.payoutMethod = PayoutMethod.bank,
    this.bankAccountName,
    this.bankAccount,
    this.bankIfsc,
    this.upiId,
  });
}

/// One stored document. [key] and [viewUrl] are only in admin answers.
class KycDocument {
  final KycDocType? type;
  final String docType;
  final String label;
  final String contentType;
  final DateTime? uploadedAt;
  final String? key;
  final String? viewUrl;
  const KycDocument({
    required this.type,
    required this.docType,
    required this.label,
    required this.contentType,
    this.uploadedAt,
    this.key,
    this.viewUrl,
  });

  bool get isPdf => contentType == 'application/pdf';
}

/// GET /partners/me/kyc (and the POST answer).
class KycStatus {
  final KycState status;
  final bool canSubmit;
  final String? rejectionReason;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final KycDetails? details;
  final List<KycDocument> documents;
  const KycStatus({
    this.status = KycState.notSubmitted,
    this.canSubmit = true,
    this.rejectionReason,
    this.submittedAt,
    this.reviewedAt,
    this.details,
    this.documents = const [],
  });

  static const none = KycStatus();
}

/// Answer of POST /partners/me/kyc/uploads.
class KycUploadTicket {
  final String uploadUrl;
  final String method;
  final Map<String, String> headers;
  final String key;
  final int expiresIn;
  const KycUploadTicket(this.uploadUrl, this.method, this.headers, this.key, this.expiresIn);
}

/// Body of POST /partners/me/kyc. Numbers are sent as typed; the server
/// normalises spaces, dashes and case.
class KycSubmission {
  final String legalName;
  final String aadhaarNumber;
  final String pan;
  final String? gstin;
  final PayoutMethod payoutMethod;
  final String? bankAccountName;
  final String? bankAccountNumber;
  final String? bankIfsc;
  final String? upiId;

  /// doc_type → key from the upload step.
  final Map<KycDocType, String> documents;
  const KycSubmission({
    required this.legalName,
    required this.aadhaarNumber,
    required this.pan,
    this.gstin,
    required this.payoutMethod,
    this.bankAccountName,
    this.bankAccountNumber,
    this.bankIfsc,
    this.upiId,
    required this.documents,
  });

  Map<String, dynamic> toJson() {
    final bank = payoutMethod == PayoutMethod.bank;
    final gst = (gstin ?? '').trim();
    return {
      'legal_name': legalName.trim(),
      // Digits only: the server has refused valid numbers sent with spaces.
      'aadhaar_number': _digits(aadhaarNumber),
      'pan': pan.trim().toUpperCase(),
      if (gst.isNotEmpty) 'gstin': gst.toUpperCase(),
      'payout_method': bank ? 'bank' : 'upi',
      if (bank) 'bank_account_name': bankAccountName?.trim(),
      if (bank) 'bank_account_number': bankAccountNumber?.replaceAll(RegExp(r'\s'), ''),
      if (bank) 'bank_ifsc': bankIfsc?.trim().toUpperCase(),
      if (!bank) 'upi_id': upiId?.trim(),
      'documents': {
        for (final e in documents.entries)
          // bank_proof only with bank payout; gst_certificate only with a GSTIN.
          if ((e.key != KycDocType.bankProof || bank) && (e.key != KycDocType.gstCertificate || gst.isNotEmpty))
            e.key.api: e.value,
      },
    };
  }
}

/// Documents the server will ask for, given the GSTIN and payout choice.
List<KycDocType> requiredKycDocs({required bool hasGstin, required PayoutMethod payout}) => [
      KycDocType.aadhaarFront,
      KycDocType.aadhaarBack,
      KycDocType.pan,
      if (hasGstin) KycDocType.gstCertificate,
      if (payout == PayoutMethod.bank) KycDocType.bankProof,
    ];

// ───────────────────────── Admin side ─────────────────────────

class KycPartnerRef {
  final String id;
  final String displayName;
  final VendorType? type;
  final PartnerStatus status;
  final bool verified;
  const KycPartnerRef({required this.id, required this.displayName, this.type, this.status = PartnerStatus.draft, this.verified = false});
}

class KycOwnerRef {
  final String id;
  final String name;
  final String? phone;
  final String? email;
  const KycOwnerRef({required this.id, required this.name, this.phone, this.email});
}

/// One row of GET /admin/kyc.
class KycQueueItem {
  final String id;
  final KycState status;
  final String legalName;
  final PayoutMethod payoutMethod;
  final bool hasGstin;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final String? rejectionReason;
  final KycPartnerRef partner;
  final KycOwnerRef owner;
  const KycQueueItem({
    required this.id,
    required this.status,
    required this.legalName,
    required this.payoutMethod,
    required this.hasGstin,
    this.submittedAt,
    this.reviewedAt,
    this.rejectionReason,
    required this.partner,
    required this.owner,
  });
}

class KycQueuePage {
  final List<KycQueueItem> items;
  final int page;
  final int totalPages;
  final int total;
  const KycQueuePage(this.items, this.page, this.totalPages, this.total);
}

/// GET /admin/kyc/{id}: full numbers and signed document links.
class KycSubmissionDetail {
  final String id;
  final KycState status;
  final KycPartnerRef partner;
  final String legalName;
  final String aadhaar; // last 4 only, masked
  final String pan; // full
  final String? gstin;
  final PayoutMethod payoutMethod;
  final String? bankAccountName;
  final String? bankAccountNumber; // full
  final String? bankIfsc;
  final String? upiId;
  final String? rejectionReason;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final String? reviewedBy;
  final List<KycDocument> documents;

  /// Seconds each `view_url` works for, counted from [fetchedAt].
  final int viewExpiresIn;
  final DateTime fetchedAt;
  const KycSubmissionDetail({
    required this.id,
    required this.status,
    required this.partner,
    required this.legalName,
    required this.aadhaar,
    required this.pan,
    this.gstin,
    required this.payoutMethod,
    this.bankAccountName,
    this.bankAccountNumber,
    this.bankIfsc,
    this.upiId,
    this.rejectionReason,
    this.submittedAt,
    this.reviewedAt,
    this.reviewedBy,
    this.documents = const [],
    this.viewExpiresIn = 300,
    required this.fetchedAt,
  });

  /// True once the signed links have (almost) run out; keep 15 s spare.
  bool get linksExpired => DateTime.now().isAfter(fetchedAt.add(Duration(seconds: viewExpiresIn - 15)));
}

/// `kyc` on GET /admin/partners/{id}.
class PartnerKycRef {
  final KycState status;
  final String? submissionId;
  const PartnerKycRef(this.status, this.submissionId);
}

// ───────────────────────── JSON ─────────────────────────

String? _s(dynamic v) => v == null ? null : '$v';
DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
PayoutMethod _payout(dynamic v) => v == 'upi' ? PayoutMethod.upi : PayoutMethod.bank;
Map<String, dynamic> _map(dynamic v) => v is Map<String, dynamic> ? v : const {};

KycDocument kycDocumentFromJson(Map<String, dynamic> j) {
  final type = KycDocTypeX.parse(_s(j['doc_type']));
  return KycDocument(
    type: type,
    docType: _s(j['doc_type']) ?? '',
    label: _s(j['label']) ?? type?.label ?? '${j['doc_type'] ?? tr('Document')}',
    contentType: _s(j['content_type']) ?? '',
    uploadedAt: _date(j['uploaded_at']),
    key: _s(j['key']),
    viewUrl: _s(j['view_url']),
  );
}

List<KycDocument> _docs(dynamic v) => [for (final d in (v is List ? v : const [])) if (d is Map<String, dynamic>) kycDocumentFromJson(d)];

KycDetails? kycDetailsFromJson(dynamic v) {
  if (v is! Map<String, dynamic>) return null;
  return KycDetails(
    legalName: _s(v['legal_name']) ?? '',
    aadhaar: _s(v['aadhaar']) ?? '',
    pan: _s(v['pan']) ?? '',
    gstin: _s(v['gstin']),
    payoutMethod: _payout(v['payout_method']),
    bankAccountName: _s(v['bank_account_name']),
    bankAccount: _s(v['bank_account']),
    bankIfsc: _s(v['bank_ifsc']),
    upiId: _s(v['upi_id']),
  );
}

KycStatus kycStatusFromJson(Map<String, dynamic> j) {
  final status = KycStateX.parse(_s(j['status']));
  return KycStatus(
    status: status,
    canSubmit: j['can_submit'] is bool ? j['can_submit'] as bool : status == KycState.notSubmitted || status == KycState.rejected,
    rejectionReason: _s(j['rejection_reason']),
    submittedAt: _date(j['submitted_at']),
    reviewedAt: _date(j['reviewed_at']),
    details: kycDetailsFromJson(j['details']),
    documents: _docs(j['documents']),
  );
}

KycUploadTicket kycUploadTicketFromJson(Map<String, dynamic> j) => KycUploadTicket(
      _s(j['upload_url']) ?? '',
      _s(j['method']) ?? 'PUT',
      {for (final e in _map(j['headers']).entries) e.key: '${e.value}'},
      _s(j['key']) ?? '',
      (j['expires_in'] as num?)?.toInt() ?? 900,
    );

KycPartnerRef kycPartnerFromJson(dynamic v) {
  final j = _map(v);
  return KycPartnerRef(
    id: _s(j['id']) ?? '',
    displayName: _s(j['display_name']) ?? _s(j['name']) ?? '',
    type: j['type'] == null ? null : partnerTypeFromApi(_s(j['type'])),
    status: PartnerStatusX.parse(_s(j['status'])),
    verified: j['verified'] == true,
  );
}

KycOwnerRef kycOwnerFromJson(dynamic v) {
  final j = _map(v);
  return KycOwnerRef(id: _s(j['id']) ?? '', name: _s(j['name']) ?? '', phone: _s(j['phone']), email: _s(j['email']));
}

KycQueueItem kycQueueItemFromJson(Map<String, dynamic> j) => KycQueueItem(
      id: _s(j['id']) ?? '',
      status: KycStateX.parse(_s(j['status'])),
      legalName: _s(j['legal_name']) ?? '',
      payoutMethod: _payout(j['payout_method']),
      hasGstin: j['has_gstin'] == true,
      submittedAt: _date(j['submitted_at']),
      reviewedAt: _date(j['reviewed_at']),
      rejectionReason: _s(j['rejection_reason']),
      partner: kycPartnerFromJson(j['partner']),
      owner: kycOwnerFromJson(j['owner']),
    );

KycSubmissionDetail kycSubmissionFromJson(Map<String, dynamic> j, {DateTime? fetchedAt}) {
  final reviewer = j['reviewed_by'];
  return KycSubmissionDetail(
    id: _s(j['id']) ?? '',
    status: KycStateX.parse(_s(j['status'])),
    partner: kycPartnerFromJson(j['partner']),
    legalName: _s(j['legal_name']) ?? '',
    aadhaar: _s(j['aadhaar']) ?? '',
    pan: _s(j['pan']) ?? '',
    gstin: _s(j['gstin']),
    payoutMethod: _payout(j['payout_method']),
    bankAccountName: _s(j['bank_account_name']),
    bankAccountNumber: _s(j['bank_account_number']),
    bankIfsc: _s(j['bank_ifsc']),
    upiId: _s(j['upi_id']),
    rejectionReason: _s(j['rejection_reason']),
    submittedAt: _date(j['submitted_at']),
    reviewedAt: _date(j['reviewed_at']),
    reviewedBy: reviewer is Map ? _s(reviewer['name'] ?? reviewer['email'] ?? reviewer['id']) : _s(reviewer),
    documents: _docs(j['documents']),
    viewExpiresIn: (j['view_expires_in'] as num?)?.toInt() ?? 300,
    fetchedAt: fetchedAt ?? DateTime.now(),
  );
}

PartnerKycRef? partnerKycFromJson(dynamic v) {
  if (v is! Map) return null;
  return PartnerKycRef(KycStateX.parse(_s(v['status'])), _s(v['submission_id']));
}

// ───────────────────────── Checks (same rules as the server) ─────────────────────────

String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

/// 12 digits (spaces and dashes allowed), not starting with 0 or 1, passing
/// the Verhoeff checksum that UIDAI uses.
bool validAadhaar(String input) {
  if (!RegExp(r'^[\d\s-]+$').hasMatch(input.trim())) return false;
  final n = _digits(input);
  if (n.length != 12 || n.startsWith('0') || n.startsWith('1')) return false;
  return _verhoeff(n);
}

const _vD = [
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
  [1, 2, 3, 4, 0, 6, 7, 8, 9, 5],
  [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
  [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
  [4, 0, 1, 2, 3, 9, 5, 6, 7, 8],
  [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
  [6, 5, 9, 8, 7, 1, 0, 4, 3, 2],
  [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
  [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
  [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
];
const _vP = [
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
  [1, 5, 7, 6, 2, 8, 3, 0, 9, 4],
  [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
  [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
  [9, 4, 5, 3, 1, 2, 6, 8, 7, 0],
  [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
  [2, 7, 9, 3, 8, 0, 6, 4, 1, 5],
  [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
];

bool _verhoeff(String n) {
  var c = 0;
  final rev = n.split('').reversed.map(int.parse).toList();
  for (var i = 0; i < rev.length; i++) {
    c = _vD[c][_vP[i % 8][rev[i]]];
  }
  return c == 0;
}

/// e.g. ABCPS1234F (lowercase accepted).
bool validPan(String s) => RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(s.trim().toUpperCase());

/// 15 characters: state code, PAN, entity number, Z, check character.
bool validGstin(String s) => RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$').hasMatch(s.trim().toUpperCase());

/// e.g. HDFC0001234.
bool validIfsc(String s) => RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(s.trim().toUpperCase());

/// 9–18 digits.
bool validAccountNumber(String s) => RegExp(r'^\d{9,18}$').hasMatch(s.replaceAll(RegExp(r'\s'), ''));

/// e.g. name@okhdfcbank.
bool validUpi(String s) => RegExp(r'^[a-zA-Z0-9.\-_]{2,256}@[a-zA-Z][a-zA-Z0-9.\-]{1,63}$').hasMatch(s.trim());

bool validLegalName(String s) {
  final t = s.trim();
  return t.length >= 2 && t.length <= 120;
}

/// "2345 6789 0124" as the user types.
String formatAadhaar(String s) {
  final d = _digits(s);
  final b = StringBuffer();
  for (var i = 0; i < d.length && i < 12; i++) {
    if (i > 0 && i % 4 == 0) b.write(' ');
    b.write(d[i]);
  }
  return b.toString();
}

const kycMaxBytes = 10 * 1024 * 1024;

/// The document type from the file's first bytes (the server checks the real
/// bytes, so the name can't be trusted): PDF, JPEG, PNG, WebP or HEIC.
String kycContentTypeOf(List<int> b) {
  bool at(int i, List<int> sig) => b.length >= i + sig.length && [for (var k = 0; k < sig.length; k++) b[i + k] == sig[k]].every((x) => x);
  if (at(0, const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf'; // %PDF
  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  if (at(4, const [0x66, 0x74, 0x79, 0x70])) return 'image/heic';
  throw const ApiException(
    status: 422,
    code: 'INVALID_IMAGE',
    message: 'Please choose a PDF, JPEG, PNG, WebP or HEIC file.',
  );
}
