import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/kyc.dart';
import '../../data/models.dart';
import '../../data/support.dart';
import '../../state/app_state.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/common.dart';
import '../shared/raise_ticket_screen.dart';

// ───────────────────────── Status screen ─────────────────────────

/// GET /partners/me/kyc: where the partner's verification stands.
///
/// not_submitted → "Verify your identity"; pending → under review;
/// approved → verified badge; rejected → the reason and "Submit again".
/// There are no push notifications yet, so it refreshes every time it opens.
class KycScreen extends StatefulWidget {
  const KycScreen({super.key});

  @override
  State<KycScreen> createState() => _KycScreenState();
}

class _KycScreenState extends State<KycScreen> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      await context.read<AppState>().loadKyc();
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.userMessage : tr('Couldn\'t load your verification.'));
    }
  }

  Future<void> _start() async {
    final done = await Navigator.of(context).push<bool>(fadeRoute(const KycFormScreen()));
    if (done == true && mounted) showToast(context, tr('Submitted for review'));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final kyc = state.kyc;
    final isCreator = state.partnerType == VendorType.creator;

    Widget body;
    if (!state.kycLoaded && _error == null) {
      body = ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: const [
        ShimmerBox(height: 160, radius: 14),
        SizedBox(height: 12),
        ShimmerBox(height: 220, radius: 14),
      ]);
    } else if (_error != null && !state.kycLoaded) {
      body = Center(child: ErrorRetry(message: _error!, onRetry: _load));
    } else if (state.kycUnavailable) {
      body = ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
        SizedBox(height: 80),
        EmptyState(
          icon: Icons.schedule_rounded,
          title: tr('Verification isn\'t open yet'),
          subtitle: tr('Please try again later.'),
        ),
      ]);
    } else {
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          _Hero(kyc: kyc, isCreator: isCreator).animate().fadeIn(duration: 250.ms),
          if (kyc.status == KycState.rejected && (kyc.rejectionReason ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Card2(
              color: AppColors.danger.withValues(alpha: 0.06),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('WHAT TO FIX'), style: Txt.tiny.copyWith(color: AppColors.danger)),
                const SizedBox(height: 6),
                Text(kyc.rejectionReason!, style: Txt.body),
              ]),
            ),
          ],
          if (kyc.details != null) ...[
            const SizedBox(height: 20),
            Text(tr('Submitted details'), style: Txt.h3),
            const SizedBox(height: 8),
            KycDetailsCard(details: kyc.details!),
          ],
          if (kyc.documents.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(tr('Documents'), style: Txt.h3),
            const SizedBox(height: 8),
            Card2(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(children: [
                for (final (i, d) in kyc.documents.indexed) ...[
                  if (i > 0) Divider(height: 1, color: AppColors.border),
                  _DocRow(doc: d),
                ],
              ]),
            ),
          ],
          if (kyc.status == KycState.approved) ...[
            const SizedBox(height: 16),
            Text(tr('To change your details, such as a new bank account, contact Art Crew support.'), style: Txt.small),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlineBtn(
                label: tr('Contact support'),
                icon: Icons.support_agent_rounded,
                height: 38,
                onTap: () => Navigator.of(context).push(
                  fadeRoute(const RaiseTicketScreen(initialCategory: TicketCategory.account)),
                ),
              ),
            ),
          ],
          if (kyc.submittedAt != null) ...[
            const SizedBox(height: 16),
            Text(
              [
                tr('Submitted {0}', [dateLabel(kyc.submittedAt!)]),
                if (kyc.reviewedAt != null) tr('reviewed {0}', [dateLabel(kyc.reviewedAt!)]),
              ].join(' · '),
              style: Txt.small,
            ),
          ],
        ],
      );
    }

    final canSubmit = state.kycLoaded && !state.kycUnavailable && kyc.canSubmit;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
            child: Row(children: [
              const BackBtn(),
              const SizedBox(width: 4),
              Expanded(child: Text(tr('Verification'), style: Txt.h3)),
            ]),
          ),
          Expanded(child: RefreshIndicator(color: AppColors.text, onRefresh: _load, child: body)),
          if (canSubmit)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: GradientButton(
                label: kyc.status == KycState.rejected ? tr('Submit again') : tr('Verify your identity'),
                height: 52,
                onTap: _start,
              ),
            ),
        ]),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  final KycStatus kyc;
  final bool isCreator;
  const _Hero({required this.kyc, required this.isCreator});

  @override
  Widget build(BuildContext context) {
    final live = context.watch<AppState>().partnerStatus == PartnerStatus.live;
    final (IconData icon, Color color, String title, String body) = switch (kyc.status) {
      KycState.notSubmitted => (
          Icons.verified_user_outlined,
          AppColors.accent,
          tr('Verify your identity'),
          isCreator
              ? tr('Get the verified badge and receive payouts. You\'ll need your Aadhaar, PAN and bank or UPI details.')
              : live
              ? tr('Art Crew checks your ID and pays you to the account you add. You\'ll need your Aadhaar, PAN and bank or UPI details.')
              : tr('You go live once Art Crew approves it. You\'ll need your Aadhaar, PAN and bank or UPI details.'),
        ),
      KycState.pending => (
          Icons.hourglass_top_rounded,
          AppColors.info,
          tr('Under review'),
          tr('Usually within 1–2 working days. We\'ll update this page once it\'s checked.'),
        ),
      KycState.approved => (
          Icons.verified_rounded,
          AppColors.info,
          tr('You\'re verified'),
          tr('Clients see the verified badge on your profile.'),
        ),
      KycState.rejected => (
          Icons.error_outline_rounded,
          AppColors.danger,
          tr('Needs changes'),
          tr('Fix the issue below and submit again with fresh uploads.'),
        ),
    };
    return Card2(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: Txt.h2)),
          KycChip(kyc.status),
        ]),
        const SizedBox(height: 8),
        Text(body, style: Txt.bodyMuted),
      ]),
    );
  }
}

/// Small status pill used on the dashboard, profile and admin queue.
class KycChip extends StatelessWidget {
  final KycState status;
  const KycChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      KycState.notSubmitted => AppColors.muted,
      KycState.pending => AppColors.accent,
      KycState.approved => AppColors.info,
      KycState.rejected => AppColors.danger,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(status.label.toUpperCase(), style: Txt.tiny.copyWith(color: color)),
    );
  }
}

/// Masked details as the partner submitted them.
class KycDetailsCard extends StatelessWidget {
  final KycDetails details;
  const KycDetailsCard({super.key, required this.details});

  @override
  Widget build(BuildContext context) {
    final d = details;
    final rows = <(String, String)>[
      (tr('Legal name'), d.legalName),
      (tr('Aadhaar'), d.aadhaar),
      ('PAN', d.pan),
      if ((d.gstin ?? '').isNotEmpty) ('GSTIN', d.gstin!),
      if (d.payoutMethod == PayoutMethod.bank) ...[
        (tr('Payout'), tr('Bank account')),
        (tr('Account name'), d.bankAccountName ?? ''),
        (tr('Account'), d.bankAccount ?? ''),
        ('IFSC', d.bankIfsc ?? ''),
      ] else ...[
        (tr('Payout'), 'UPI'),
        (tr('UPI ID'), d.upiId ?? ''),
      ],
    ];
    return Card2(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(children: [
        for (final (i, r) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, color: AppColors.border),
          KycInfoRow(r.$1, r.$2),
        ],
      ]),
    );
  }
}

class KycInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool copyable;
  const KycInfoRow(this.label, this.value, {super.key, this.copyable = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 116, child: Text(label, style: Txt.small)),
          Expanded(
            child: GestureDetector(
              onLongPress: copyable && value.isNotEmpty
                  ? () {
                      Clipboard.setData(ClipboardData(text: value));
                      showToast(context, tr('{0} copied', [label]));
                    }
                  : null,
              child: Text(value.isEmpty ? '—' : value, style: Txt.body.copyWith(fontWeight: FontWeight.w500)),
            ),
          ),
        ]),
      );
}

class _DocRow extends StatelessWidget {
  final KycDocument doc;
  const _DocRow({required this.doc});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Icon(doc.isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined, size: 20, color: AppColors.muted),
          const SizedBox(width: 12),
          Expanded(child: Text(doc.label, style: Txt.body)),
          if (doc.uploadedAt != null) Text(dateLabel(doc.uploadedAt!), style: Txt.small),
        ]),
      );
}

/// Dashboard / sign-up row: verification state, tap to open [KycScreen].
class KycStatusCard extends StatelessWidget {
  const KycStatusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final kyc = state.kyc;
    final isCreator = state.partnerType == VendorType.creator;
    final sub = switch (kyc.status) {
      KycState.notSubmitted => state.partnerStatus == PartnerStatus.live
          ? tr('Add your ID and payout details')
          : isCreator
              ? tr('Get the verified badge and payouts')
              : tr('Needed before you go live'),
      KycState.pending => tr('Under review · usually 1–2 working days'),
      KycState.approved => tr('Verified badge on your profile'),
      KycState.rejected => kyc.rejectionReason ?? tr('Needs changes. Submit again.'),
    };
    return Card2(
      onTap: () => Navigator.of(context).push(fadeRoute(const KycScreen())),
      child: Row(children: [
        Icon(
          kyc.status == KycState.approved ? Icons.verified_rounded : Icons.verified_user_outlined,
          size: 20,
          color: kyc.status == KycState.approved ? AppColors.info : AppColors.accent,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Verification & payouts'), style: Txt.h3),
            Text(state.kycUnavailable ? tr('Opens soon') : sub, style: Txt.small, maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const SizedBox(width: 8),
        if (state.kycLoaded && !state.kycUnavailable) KycChip(kyc.status),
        Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      ]),
    );
  }
}

// ───────────────────────── Submit flow ─────────────────────────

enum _K { identity, documents, gst, payout, review }

/// One picked document: uploading, uploaded (has [key]) or failed.
class _Doc {
  final String name;
  final String? key;
  final bool uploading;
  final String? error;
  const _Doc({required this.name, this.key, this.uploading = false, this.error});
}

/// Upload each document privately, then POST /partners/me/kyc.
///
/// Identity → ID documents → GST (optional) → payout → review. Each document
/// uploads as soon as it's picked; only the returned key is kept. Pops with
/// `true` once submitted.
class KycFormScreen extends StatefulWidget {
  const KycFormScreen({super.key});

  @override
  State<KycFormScreen> createState() => _KycFormScreenState();
}

class _KycFormScreenState extends State<KycFormScreen> {
  final _pages = PageController();
  int _index = 0;
  late final AppState _app = context.read<AppState>();

  final _legalName = TextEditingController();
  final _aadhaar = TextEditingController();
  final _pan = TextEditingController();
  final _gstin = TextEditingController();
  final _accountName = TextEditingController();
  final _account = TextEditingController();
  final _ifsc = TextEditingController();
  final _upi = TextEditingController();
  PayoutMethod _payout = PayoutMethod.bank;

  final Map<KycDocType, _Doc> _docs = {};
  Map<String, String> _errors = {};
  bool _submitting = false;
  bool _done = false;

  static const _steps = _K.values;
  _K get _step => _steps[_index];

  @override
  void initState() {
    super.initState();
    // After a rejection, bring back what isn't masked. Numbers and documents
    // are entered again (the server needs fresh uploads).
    final d = _app.kyc.details;
    if (d != null) {
      _legalName.text = d.legalName;
      _gstin.text = d.gstin ?? '';
      _payout = d.payoutMethod;
      _accountName.text = d.bankAccountName ?? '';
      _ifsc.text = d.bankIfsc ?? '';
      _upi.text = d.upiId ?? '';
    } else {
      _legalName.text = _app.myVendor?.ownerName ?? _app.user?.name ?? '';
    }
  }

  @override
  void dispose() {
    for (final c in [_legalName, _aadhaar, _pan, _gstin, _accountName, _account, _ifsc, _upi]) {
      c.dispose();
    }
    _pages.dispose();
    super.dispose();
  }

  bool get _hasGstin => _gstin.text.trim().isNotEmpty;
  bool _has(KycDocType t) => _docs[t]?.key != null;
  bool get _anyUploading => _docs.values.any((d) => d.uploading);

  bool _valid(_K s) => switch (s) {
        _K.identity => validLegalName(_legalName.text) && _aadhaar.text.isNotEmpty && validPan(_pan.text),
        _K.documents => _has(KycDocType.aadhaarFront) && _has(KycDocType.aadhaarBack) && _has(KycDocType.pan),
        _K.gst => !_hasGstin || (validGstin(_gstin.text) && _has(KycDocType.gstCertificate)),
        _K.payout => _payout == PayoutMethod.upi
            ? validUpi(_upi.text)
            : _accountName.text.trim().length >= 2 && validAccountNumber(_account.text) && validIfsc(_ifsc.text) && _has(KycDocType.bankProof),
        _K.review => true,
      } &&
      !_anyUploading;

  String? _hint(_K s) {
    if (_anyUploading) return tr('Uploading…');
    return switch (s) {
      _K.documents => tr('Upload all three'),
      _K.gst => _hasGstin && validGstin(_gstin.text) ? tr('Upload your GST certificate') : null,
      _K.payout => _payout == PayoutMethod.bank && !_has(KycDocType.bankProof) ? tr('Upload a cancelled cheque or bank statement') : null,
      _ => null,
    };
  }

  void _go(int i) {
    FocusScope.of(context).unfocus();
    setState(() => _index = i);
    _pages.animateToPage(i, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
  }

  // ───────────── documents ─────────────

  Future<void> _pick(KycDocType type) async {
    FocusScope.of(context).unfocus();
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(type.label, style: Txt.h2),
            const SizedBox(height: 4),
            Text(tr('PDF, JPEG, PNG, WebP or HEIC, up to 10 MB.'), style: Txt.small),
            const SizedBox(height: 8),
            for (final (key, icon, label) in [
              ('camera', Icons.photo_camera_outlined, tr('Take a photo')),
              ('gallery', Icons.photo_library_outlined, tr('Choose a photo')),
              ('file', Icons.picture_as_pdf_outlined, tr('Choose a PDF or file')),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon, color: AppColors.text),
                title: Text(label, style: Txt.body),
                onTap: () => Navigator.pop(ctx, key),
              ),
          ]),
        ),
      ),
    );
    if (source == null || !mounted) return;

    List<int>? bytes;
    String name = type.label;
    try {
      if (source == 'file') {
        final f = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'],
        );
        if (f == null) return;
        final len = f.lengthSync() ?? await f.length();
        if (len != null && len > kycMaxBytes) {
          if (mounted) showToast(context, tr('That file is over 10 MB. Pick a smaller one.'), icon: Icons.error_outline_rounded);
          return;
        }
        bytes = await f.readAsBytes();
        name = f.name;
      } else {
        final x = await ImagePicker().pickImage(
          source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
          imageQuality: 85,
          maxWidth: 2400,
        );
        if (x == null) return;
        bytes = await File(x.path).readAsBytes();
        name = x.name;
      }
    } catch (e) {
      if (mounted) showToast(context, tr('Couldn\'t open that file.'), icon: Icons.error_outline_rounded);
      return;
    }
    if (!mounted) return;
    await _upload(type, bytes, name);
  }

  Future<void> _upload(KycDocType type, List<int> bytes, String name) async {
    setState(() {
      _docs[type] = _Doc(name: name, uploading: true);
      _errors.remove('documents.${type.api}');
    });
    try {
      final key = await _app.uploadKycDocument(type, bytes);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _docs[type] = _Doc(name: name, key: key));
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = switch (e.code) {
        'FILE_TOO_LARGE' => tr('Over 10 MB. Pick a smaller file.'),
        'INVALID_IMAGE' => tr('Not a PDF or photo we can read. Try another file.'),
        _ => e.userMessage,
      };
      setState(() => _docs[type] = _Doc(name: name, error: msg));
      if (e.code == 'PARTNER_SUSPENDED' || e.code == 'FORBIDDEN' || e.code == 'PARTNER_NOT_FOUND') showError(context, e);
    } catch (e) {
      if (mounted) setState(() => _docs[type] = _Doc(name: name, error: tr('Upload failed. Try again.')));
    }
  }

  // ───────────── submit ─────────────

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _errors = {};
    });
    final hasGst = _hasGstin;
    final bank = _payout == PayoutMethod.bank;
    try {
      await _app.submitKyc(KycSubmission(
        legalName: _legalName.text,
        aadhaarNumber: _aadhaar.text,
        pan: _pan.text,
        gstin: hasGst ? _gstin.text : null,
        payoutMethod: _payout,
        bankAccountName: bank ? _accountName.text : null,
        bankAccountNumber: bank ? _account.text : null,
        bankIfsc: bank ? _ifsc.text : null,
        upiId: bank ? null : _upi.text,
        documents: {
          for (final t in requiredKycDocs(hasGstin: hasGst, payout: _payout))
            if (_docs[t]?.key != null) t: _docs[t]!.key!,
        },
      ));
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() => _done = true);
      await Future.delayed(const Duration(milliseconds: 1600));
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      switch (e.code) {
        case 'KYC_PENDING' || 'KYC_ALREADY_APPROVED':
          await _app.loadKyc().catchError((_) {});
          if (!mounted) return;
          showToast(
            context,
            e.code == 'KYC_PENDING' ? tr('Your details are already under review.') : tr('You\'re already verified. Contact support to change details.'),
            icon: Icons.info_outline_rounded,
          );
          Navigator.pop(context, false);
        case 'DOCUMENT_REUSED':
          // Keys from an earlier submission can't be sent again.
          setState(() => _docs.clear());
          _go(_steps.indexOf(_K.documents));
          showToast(context, tr('Please upload your documents again.'), icon: Icons.upload_file_rounded);
        case 'INVALID_DOCUMENTS' || 'VALIDATION_ERROR':
          final errs = {for (final f in e.errors) f.field: f.message};
          // The number passed the official checksum here, so it isn't a typo.
          if (errs.containsKey('aadhaar_number') && validAadhaar(_aadhaar.text)) {
            if (kDebugMode) {
              final sent = _aadhaar.text.replaceAll(RegExp(r'\D'), '').length;
              final said = errs['aadhaar_number']!.replaceAll(RegExp(r'\d{4,}'), '…');
              debugPrint('[kyc] Aadhaar: app sent $sent digits, checksum passes here. Server said: $said');
            }
            errs['aadhaar_number'] = tr('This number looks right, but we couldn\'t verify it. Please try again later or contact support.');
          }
          setState(() {
            _errors = errs;
            for (final f in errs.keys.where((k) => k.startsWith('documents.'))) {
              final t = KycDocTypeX.parse(f.substring('documents.'.length));
              if (t != null) _docs[t] = _Doc(name: _docs[t]?.name ?? t.label, error: errs[f]);
            }
          });
          final first = [for (final f in errs.keys) ?_stepFor(f)]..sort((a, b) => a.index - b.index);
          if (first.isNotEmpty) _go(_steps.indexOf(first.first));
          showToast(context, errs.isEmpty ? e.userMessage : errs.values.first, icon: Icons.error_outline_rounded);
        case 'KYC_NOT_CONFIGURED':
          showToast(context, tr('Verification isn\'t open yet. Please try again later.'), icon: Icons.schedule_rounded);
        default:
          showError(context, e);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showError(context, e);
    }
  }

  static _K? _stepFor(String field) => switch (field) {
        'legal_name' || 'aadhaar_number' || 'pan' => _K.identity,
        'documents.aadhaar_front' || 'documents.aadhaar_back' || 'documents.pan' => _K.documents,
        'gstin' || 'documents.gst_certificate' => _K.gst,
        'payout_method' || 'bank_account_name' || 'bank_account_number' || 'bank_ifsc' || 'upi_id' || 'documents.bank_proof' => _K.payout,
        _ => null,
      };

  // ───────────── build ─────────────

  @override
  Widget build(BuildContext context) {
    final last = _index == _steps.length - 1;
    final ok = _valid(_step);
    final hint = ok ? null : _hint(_step);
    return PopScope(
      canPop: _index == 0 && !_submitting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_submitting && _index > 0) _go(_index - 1);
      },
      child: Scaffold(
        body: Stack(children: [
          GestureDetector(
            onTap: () => FocusScope.of(context).unfocus(),
            child: SafeArea(
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Row(children: [
                    RoundBack(onTap: () => _index == 0 ? Navigator.pop(context) : _go(_index - 1)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(tr('Verification  ·  {0} of {1}', [_index + 1, _steps.length]), style: Txt.small)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: (_index + 1) / _steps.length),
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 3, backgroundColor: AppColors.border, color: AppColors.text),
                    ),
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final s in _steps)
                        ListView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(24, 26, 24, 40),
                          children: _page(s),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (hint != null) ...[Text(hint, style: Txt.small), const SizedBox(height: 8)],
                    GradientButton(
                      label: last ? tr('Submit for review') : tr('Continue'),
                      height: 52,
                      loading: _submitting,
                      onTap: ok && !_submitting ? () => last ? _submit() : _go(_index + 1) : null,
                    ),
                  ]),
                ),
              ]),
            ),
          ),
          if (_done) _DoneOverlay(isCreator: _app.partnerType == VendorType.creator),
        ]),
      ),
    );
  }

  List<Widget> _page(_K s) => switch (s) {
        _K.identity => _identity(),
        _K.documents => _documents(),
        _K.gst => _gst(),
        _K.payout => _payoutStep(),
        _K.review => _review(),
      };

  Widget _heading(String title, String sub) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Txt.display),
        const SizedBox(height: 8),
        Text(sub, style: Txt.bodyMuted),
        const SizedBox(height: 6),
      ]);

  /// Shows a format problem once the value is complete enough to judge.
  String? _err(String field, TextEditingController c, bool Function(String) ok, String msg, {int judgeAt = 1}) {
    if (_errors[field] != null) return _errors[field];
    final t = c.text.trim();
    if (t.replaceAll(RegExp(r'[\s-]'), '').length < judgeAt) return null;
    return ok(t) ? null : msg;
  }

  TextField _field(
    TextEditingController c,
    String field, {
    required String hint,
    IconData? icon,
    String? error,
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.none,
    List<TextInputFormatter>? formatters,
  }) =>
      TextField(
        controller: c,
        onChanged: (_) => setState(() => _errors.remove(field)),
        style: Txt.body,
        keyboardType: keyboard,
        textCapitalization: caps,
        inputFormatters: formatters,
        autocorrect: false,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: icon == null ? null : Icon(icon, color: AppColors.muted),
          errorText: error,
          errorMaxLines: 2,
        ),
      );

  List<Widget> _identity() {
    final aadhaarError = _errors['aadhaar_number'];
    return [
        _heading(tr('Verify your identity'), tr('Enter the details exactly as they appear on your PAN card.')),
        FieldLabel(tr('Legal name')),
        _field(_legalName, 'legal_name',
            hint: tr('Name as printed on your PAN'),
            icon: Icons.person_outline_rounded,
            caps: TextCapitalization.words,
            formatters: [LengthLimitingTextInputFormatter(120)],
            error: _errors['legal_name']),
        FieldLabel(tr('Aadhaar number')),
        _field(_aadhaar, 'aadhaar_number',
            hint: '2345 6789 0124',
            icon: Icons.badge_outlined,
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12), _AadhaarFormatter()],
            error: aadhaarError),
        if (aadhaarError == null) Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(tr('We keep only the last 4 digits.'), style: Txt.small),
        ),
        const FieldLabel('PAN'),
        _field(_pan, 'pan',
            hint: 'ABCPS1234F',
            icon: Icons.credit_card_outlined,
            caps: TextCapitalization.characters,
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')), LengthLimitingTextInputFormatter(10), _UpperCase()],
            error: _err('pan', _pan, validPan, tr('Enter a valid PAN, e.g. ABCPS1234F.'), judgeAt: 10)),
      ];
  }

  List<Widget> _documents() => [
        _heading(tr('Upload your ID'), tr('Upload the masked Aadhaar (first 8 digits hidden). Download it from the UIDAI website or the mAadhaar app.')),
        const SizedBox(height: 8),
        for (final t in const [KycDocType.aadhaarFront, KycDocType.aadhaarBack, KycDocType.pan]) ...[
          _slot(t),
          const SizedBox(height: 10),
        ],
        Text(tr('Files stay private. Only the Art Crew review team can open them.'), style: Txt.small),
      ];

  List<Widget> _gst() => [
        _heading(tr('GST details'), tr('Optional. Add your GSTIN if your business is registered.')),
        FieldLabel('GSTIN', trailing: tr('Optional')),
        _field(_gstin, 'gstin',
            hint: '03ABCPS1234F1Z5',
            icon: Icons.receipt_long_outlined,
            caps: TextCapitalization.characters,
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')), LengthLimitingTextInputFormatter(15), _UpperCase()],
            error: _err('gstin', _gstin, validGstin, tr('Enter a valid 15-character GSTIN.'), judgeAt: 15)),
        if (_hasGstin) ...[
          const SizedBox(height: 16),
          _slot(KycDocType.gstCertificate),
        ],
      ];

  List<Widget> _payoutStep() => [
        _heading(tr('Where should we pay you?'), tr('Booking payouts go here.')),
        const SizedBox(height: 8),
        SegmentedToggle(
          options: [tr('Bank account'), 'UPI'],
          index: _payout == PayoutMethod.bank ? 0 : 1,
          onChanged: (i) => setState(() => _payout = i == 0 ? PayoutMethod.bank : PayoutMethod.upi),
        ),
        if (_payout == PayoutMethod.bank) ...[
          FieldLabel(tr('Account holder name')),
          _field(_accountName, 'bank_account_name',
              hint: tr('As on your bank account'), icon: Icons.person_outline_rounded, caps: TextCapitalization.words, error: _errors['bank_account_name']),
          FieldLabel(tr('Account number')),
          _field(_account, 'bank_account_number',
              hint: tr('9–18 digits'),
              icon: Icons.account_balance_outlined,
              keyboard: TextInputType.number,
              formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(18)],
              error: _err('bank_account_number', _account, validAccountNumber, tr('Enter 9–18 digits.'), judgeAt: 9)),
          const FieldLabel('IFSC'),
          _field(_ifsc, 'bank_ifsc',
              hint: 'HDFC0001234',
              icon: Icons.tag_rounded,
              caps: TextCapitalization.characters,
              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')), LengthLimitingTextInputFormatter(11), _UpperCase()],
              error: _err('bank_ifsc', _ifsc, validIfsc, tr('Enter a valid IFSC, e.g. HDFC0001234.'), judgeAt: 11)),
          const SizedBox(height: 16),
          _slot(KycDocType.bankProof),
        ] else ...[
          FieldLabel(tr('UPI ID')),
          _field(_upi, 'upi_id',
              hint: 'name@okhdfcbank',
              icon: Icons.alternate_email_rounded,
              keyboard: TextInputType.emailAddress,
              error: _errors['upi_id'] ?? (_upi.text.contains('@') ? _err('upi_id', _upi, validUpi, tr('Enter a valid UPI ID, e.g. name@okhdfcbank.')) : null)),
        ],
      ];

  List<Widget> _review() {
    final aadhaarDigits = _aadhaar.text.replaceAll(RegExp(r'\D'), '');
    String tail(String s, int n) => s.length <= n ? s : s.substring(s.length - n);
    Widget row(String label, String value, _K step) => InkWell(
          onTap: () => _go(_steps.indexOf(step)),
          child: Row(children: [
            Expanded(child: KycInfoRow(label, value)),
            Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
          ]),
        );
    final docs = requiredKycDocs(hasGstin: _hasGstin, payout: _payout);
    return [
      _heading(tr('Check and submit'), tr('Tap a row to change it. You can\'t edit these while they\'re under review.')),
      const SizedBox(height: 8),
      Card2(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Material(
          type: MaterialType.transparency,
          child: Column(children: [
            row(tr('Legal name'), _legalName.text.trim(), _K.identity),
            Divider(height: 1, color: AppColors.border),
            row(tr('Aadhaar'), tr('XXXX XXXX {0}', [tail(aadhaarDigits, 4)]), _K.identity),
            Divider(height: 1, color: AppColors.border),
            row('PAN', _pan.text.trim().toUpperCase(), _K.identity),
            if (_hasGstin) ...[
              Divider(height: 1, color: AppColors.border),
              row('GSTIN', _gstin.text.trim().toUpperCase(), _K.gst),
            ],
            Divider(height: 1, color: AppColors.border),
            if (_payout == PayoutMethod.bank) ...[
              row(tr('Account name'), _accountName.text.trim(), _K.payout),
              Divider(height: 1, color: AppColors.border),
              row(tr('Account'), tr('XXXXXXXX{0}', [tail(_account.text, 4)]), _K.payout),
              Divider(height: 1, color: AppColors.border),
              row('IFSC', _ifsc.text.trim().toUpperCase(), _K.payout),
            ] else
              row(tr('UPI ID'), _upi.text.trim(), _K.payout),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Card2(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(children: [
          for (final (i, t) in docs.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Icon(_has(t) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    size: 18, color: _has(t) ? AppColors.success : AppColors.muted),
                const SizedBox(width: 10),
                Expanded(child: Text(t.label, style: Txt.body)),
              ]),
            ),
          ],
        ]),
      ),
    ];
  }

  Widget _slot(KycDocType t) {
    final d = _docs[t];
    final error = d?.error ?? _errors['documents.${t.api}'];
    final done = d?.key != null;
    return Card2(
      onTap: d?.uploading == true ? null : () => _pick(t),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: done ? AppColors.success.withValues(alpha: 0.12) : AppColors.surface2, borderRadius: BorderRadius.circular(10)),
          child: d?.uploading == true
              ? Padding(padding: const EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))
              : Icon(done ? Icons.check_rounded : Icons.upload_file_rounded, size: 20, color: done ? AppColors.success : AppColors.text),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.label, style: Txt.h3),
            Text(
              error ?? (d == null ? tr('Tap to upload') : d.uploading ? tr('Uploading…') : d.name),
              style: Txt.small.copyWith(color: error != null ? AppColors.danger : null),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ]),
        ),
        if (done || error != null) Text(done ? tr('Replace') : tr('Retry'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _DoneOverlay extends StatelessWidget {
  final bool isCreator;
  const _DoneOverlay({required this.isCreator});

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            color: AppColors.bg.withValues(alpha: 0.88),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                child: Icon(Icons.hourglass_top_rounded, color: AppColors.onPrimary, size: 38),
              ).animate().scale(begin: const Offset(0.5, 0.5), end: const Offset(1, 1), duration: 600.ms, curve: Curves.elasticOut),
              const SizedBox(height: 20),
              Text(tr('Submitted for review'), style: Txt.h1, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text(
                isCreator
                    ? tr('Usually within 1–2 working days. You\'ll get the verified badge once it\'s approved.')
                    : context.watch<AppState>().partnerStatus == PartnerStatus.live
                    ? tr('Usually within 1–2 working days.')
                    : tr('Usually within 1–2 working days. You go live once it\'s approved.'),
                style: Txt.bodyMuted,
                textAlign: TextAlign.center,
              ),
            ]),
          ),
        ),
      );
}

class _AadhaarFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final f = formatAadhaar(newValue.text);
    return TextEditingValue(text: f, selection: TextSelection.collapsed(offset: f.length));
  }
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
