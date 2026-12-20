import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/kyc.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/common.dart';
import '../auth/auth_screen.dart';
import '../shared/deep_links.dart';
import '../vendor/kyc_screen.dart' show KycChip, KycInfoRow;

// ───────────────────────── Queue ─────────────────────────

/// Home for Art Crew staff (admin, support): the KYC review queue.
///
/// GET /admin/kyc?status=&q=&page=&limit=. Pending shows oldest first, the
/// other tabs newest first (the server orders them).
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  static const _tabs = [KycState.pending, KycState.approved, KycState.rejected];
  int _tab = 0;
  final _search = TextEditingController();
  Timer? _debounce;

  final List<KycQueueItem> _items = [];
  int _page = 0;
  int _pages = 1;
  int _total = 0;
  bool _loading = false;
  String? _error;

  /// Drops answers that arrive after the tab or search changed.
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    DeepLinks.signedIn();
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _gen++;
    setState(() {
      _items.clear();
      _page = 0;
      _pages = 1;
      _total = 0;
      _error = null;
      _loading = false;
    });
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _page >= _pages) return;
    final gen = _gen;
    setState(() => _loading = true);
    try {
      final r = await ArtCrewApi.adminKycQueue(status: _tabs[_tab], q: _search.text.trim(), page: _page + 1);
      if (!mounted || gen != _gen) return;
      setState(() {
        _items.addAll(r.items);
        _page = r.page;
        _pages = r.totalPages;
        _total = r.total;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _loading = false;
        _error = e.status == 403 ? 'This account can\'t open KYC reviews.' : e.userMessage;
      });
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _reload);
  }

  Future<void> _open(KycQueueItem it) async {
    final changed = await Navigator.of(context).push<bool>(fadeRoute(AdminKycDetailScreen(id: it.id)));
    if (changed == true && mounted) unawaited(_reload());
  }

  Future<void> _logout() async {
    final state = context.read<AppState>();
    Navigator.of(context).pushAndRemoveUntil(fadeRoute(const AuthScreen()), (_) => false);
    await Future.delayed(const Duration(milliseconds: 500));
    await state.logout();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(state.isAdmin ? 'ADMIN' : 'SUPPORT', style: Txt.tiny),
                  const SizedBox(height: 2),
                  Text('KYC review', style: Txt.display),
                ]),
              ),
              const ThemeToggleButton(),
              IconBtn(icon: Icons.logout_rounded, onTap: _logout),
            ]),
          ),
          if (user != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
              child: Text(user.name, style: Txt.small),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: SegmentedToggle(
              options: const ['Pending', 'Approved', 'Rejected'],
              index: _tab,
              onChanged: (i) {
                if (i == _tab) return;
                setState(() => _tab = i);
                _reload();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
            child: TextField(
              controller: _search,
              onChanged: _onSearch,
              style: Txt.body,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _reload(),
              decoration: InputDecoration(
                hintText: 'Search name or phone',
                prefixIcon: Icon(Icons.search_rounded, color: AppColors.muted),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: Icon(Icons.close_rounded, color: AppColors.muted, size: 18),
                        onPressed: () {
                          _search.clear();
                          _reload();
                        },
                      ),
              ),
            ),
          ),
          if (_page > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(
                '$_total ${_tabs[_tab].api}${_tabs[_tab] == KycState.pending ? ' · oldest first' : ''}',
                style: Txt.small,
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.text,
              onRefresh: _reload,
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _more();
                  return false;
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
                  children: [
                    if (_error != null && _items.isEmpty)
                      ErrorRetry(message: _error!, onRetry: _reload)
                    else if (_items.isEmpty && !_loading && _page > 0)
                      EmptyState(
                        icon: _tabs[_tab] == KycState.pending ? Icons.inbox_outlined : Icons.search_off_rounded,
                        title: _search.text.isNotEmpty ? 'No matches' : _tabs[_tab] == KycState.pending ? 'Nothing to review' : 'None yet',
                        subtitle: _tabs[_tab] == KycState.pending ? 'New submissions appear here.' : 'Reviewed submissions appear here.',
                      ),
                    for (final (i, it) in _items.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _QueueRow(item: it, onTap: () => _open(it)).animate().fadeIn(delay: (i.clamp(0, 8) * 30).ms),
                      ),
                    if (_loading)
                      for (var i = 0; i < (_items.isEmpty ? 4 : 1); i++)
                        const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 86, radius: 14)),
                    if (_error != null && _items.isNotEmpty)
                      Center(child: TextButton(onPressed: _more, child: Text('Load more', style: Txt.small))),
                  ],
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  final KycQueueItem item;
  final VoidCallback onTap;
  const _QueueRow({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final it = item;
    final when = it.status == KycState.pending ? it.submittedAt : (it.reviewedAt ?? it.submittedAt);
    return Card2(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Row(children: [
              Flexible(child: Text(it.partner.displayName.isEmpty ? it.legalName : it.partner.displayName, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (it.partner.verified) ...[
                const SizedBox(width: 4),
                Icon(Icons.verified_rounded, size: 15, color: AppColors.info),
              ],
            ]),
          ),
          if (when != null) Text(_ago(when), style: Txt.small),
        ]),
        const SizedBox(height: 2),
        Text(
          [
            it.legalName,
            if (it.partner.type != null) it.partner.type!.label,
            if ((it.owner.phone ?? '').isNotEmpty) it.owner.phone!,
          ].join(' · '),
          style: Txt.small,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        Row(children: [
          KycChip(it.status),
          const SizedBox(width: 6),
          _Pill(it.payoutMethod == PayoutMethod.bank ? 'Bank' : 'UPI'),
          if (it.hasGstin) ...[const SizedBox(width: 6), const _Pill('GSTIN')],
          if (it.partner.status == PartnerStatus.pendingKyc) ...[const SizedBox(width: 6), const _Pill('Waiting to go live')],
        ]),
        if (it.status == KycState.rejected && (it.rejectionReason ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(it.rejectionReason!, style: Txt.small, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
  }
}

String _ago(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return dateLabel(d);
}

class _Pill extends StatelessWidget {
  final String label;
  const _Pill(this.label);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(20)),
        child: Text(label.toUpperCase(), style: Txt.tiny.copyWith(color: AppColors.text)),
      );
}

// ───────────────────────── Detail ─────────────────────────

/// GET /admin/kyc/{id}: full details and 5-minute document links. Admins
/// approve or reject; support can only look. Every open is audit-logged on
/// the server (`admin.kyc_viewed`). Pops with `true` after a decision.
class AdminKycDetailScreen extends StatefulWidget {
  final String id;
  const AdminKycDetailScreen({super.key, required this.id});

  @override
  State<AdminKycDetailScreen> createState() => _AdminKycDetailScreenState();
}

class _AdminKycDetailScreenState extends State<AdminKycDetailScreen> {
  KycSubmissionDetail? _d;
  String? _error;
  bool _busy = false;
  bool _changed = false;

  /// The partner's latest submission, when it isn't this one.
  String? _newerId;
  final Set<int> _checked = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await ArtCrewApi.adminKyc(widget.id);
      if (!mounted) return;
      setState(() => _d = d);
      _checkLatest(d);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.code == 'NOT_FOUND' ? 'This submission no longer exists.' : e.userMessage);
    }
  }

  /// History is kept, so an older submission may have been replaced.
  /// `kyc.submission_id` on GET /admin/partners/{id} is the current one.
  Future<void> _checkLatest(KycSubmissionDetail d) async {
    if (d.partner.id.isEmpty) return;
    try {
      final ref = await ArtCrewApi.adminPartnerKyc(d.partner.id);
      if (!mounted) return;
      final id = ref.submissionId;
      setState(() => _newerId = id != null && id.isNotEmpty && id != d.id ? id : null);
    } catch (_) {}
  }

  /// Signed links last [KycSubmissionDetail.viewExpiresIn] seconds; fetch
  /// fresh ones when they've run out.
  Future<KycDocument?> _fresh(KycDocument doc) async {
    var d = _d!;
    if (d.linksExpired) {
      d = await ArtCrewApi.adminKyc(widget.id);
      if (!mounted) return null;
      setState(() => _d = d);
    }
    return d.documents.where((x) => x.docType == doc.docType).firstOrNull;
  }

  Future<void> _openDoc(KycDocument doc) async {
    try {
      final f = await _fresh(doc);
      if (f == null || !mounted || (f.viewUrl ?? '').isEmpty) return;
      if (f.isPdf || f.contentType == 'image/heic') {
        await _openExternally(f);
      } else {
        await Navigator.of(context).push(fadeRoute(_DocViewer(doc: f, onOpenExternally: () => _openExternally(f))));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Downloads to the app cache and opens it in the phone's viewer.
  Future<void> _openExternally(KycDocument doc) async {
    if (kIsWeb) return;
    try {
      final res = await http.get(Uri.parse(doc.viewUrl!)).timeout(const Duration(seconds: 60));
      if (res.statusCode == 403) {
        // Link ran out between fetching and opening.
        if (mounted) showToast(context, 'The link expired. Tap the document again.', icon: Icons.refresh_rounded);
        if (mounted) setState(() => _d = null);
        await _load();
        return;
      }
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final ext = switch (doc.contentType) {
        'application/pdf' => 'pdf',
        'image/png' => 'png',
        'image/webp' => 'webp',
        'image/heic' => 'heic',
        _ => 'jpg',
      };
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/kyc-${doc.docType}.$ext');
      await file.writeAsBytes(res.bodyBytes, flush: true);
      final r = await OpenFilex.open(file.path, type: doc.contentType);
      if (r.type != ResultType.done && mounted) {
        showToast(context, r.type == ResultType.noAppToOpen ? 'No app on this phone can open this file.' : 'Couldn\'t open the file.',
            icon: Icons.error_outline_rounded);
      }
    } catch (e) {
      if (mounted) showToast(context, 'Couldn\'t download the document.', icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _approve() async {
    final d = _d!;
    final goesLive = d.partner.status == PartnerStatus.pendingKyc;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Approve KYC?', style: Txt.h2),
        content: Text(
          '${d.partner.displayName.isEmpty ? d.legalName : d.partner.displayName} gets the verified badge${goesLive ? ' and goes live in the client app' : ''}.',
          style: Txt.bodyMuted,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: Txt.body)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Approve', style: Txt.h3)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _decide(() => ArtCrewApi.approveKyc(d.id), goesLive ? 'Approved. The partner is verified and live.' : 'Approved. The partner is verified.');
  }

  Future<void> _reject() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _RejectSheet(),
    );
    if (reason == null || !mounted) return;
    await _decide(() => ArtCrewApi.rejectKyc(_d!.id, reason), 'Rejected. The partner can submit again.');
  }

  Future<void> _decide(Future<KycSubmissionDetail> Function() call, String done) async {
    setState(() => _busy = true);
    try {
      final d = await call();
      if (!mounted) return;
      setState(() {
        _d = d;
        _busy = false;
        _changed = true;
      });
      showToast(context, done);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'KYC_NOT_PENDING') {
        showToast(context, 'Someone already reviewed this submission.', icon: Icons.info_outline_rounded);
        _changed = true;
        await _load();
      } else if (e.status == 403) {
        showToast(context, 'Only admins can approve or reject.', icon: Icons.lock_outline_rounded);
      } else {
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.select<AppState, bool>((s) => s.isAdmin);
    final d = _d;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
              child: Row(children: [
                IconBtn(icon: Icons.arrow_back_ios_new_rounded, onTap: () => Navigator.pop(context, _changed)),
                const SizedBox(width: 4),
                Expanded(child: Text('KYC submission', style: Txt.h3)),
                if (d != null) KycChip(d.status),
              ]),
            ),
            Expanded(
              child: d == null
                  ? (_error != null
                      ? Center(child: ErrorRetry(message: _error!, onRetry: _load))
                      : ListView(padding: const EdgeInsets.all(20), children: const [
                          ShimmerBox(height: 90, radius: 14),
                          SizedBox(height: 12),
                          ShimmerBox(height: 260, radius: 14),
                        ]))
                  : RefreshIndicator(color: AppColors.text, onRefresh: _load, child: _body(d, isAdmin)),
            ),
            if (d != null && d.status == KycState.pending && isAdmin)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Row(children: [
                  Expanded(child: OutlineBtn(label: 'Reject', color: AppColors.danger, height: 52, onTap: _busy ? null : _reject)),
                  const SizedBox(width: 10),
                  Expanded(child: GradientButton(label: 'Approve', height: 52, loading: _busy, onTap: _busy ? null : _approve)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _body(KycSubmissionDetail d, bool isAdmin) {
    final p = d.partner;
    Widget divider() => Divider(height: 1, color: AppColors.border);
    final bank = d.payoutMethod == PayoutMethod.bank;
    final checks = [
      'Name on the PAN matches the legal name',
      'PAN number matches',
      'Last 4 Aadhaar digits match',
      if (bank) ...[
        'Name on the cheque or statement matches the account name',
        'Account number and IFSC match',
      ],
    ];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Card2(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(p.displayName.isEmpty ? d.legalName : p.displayName, style: Txt.h2)),
              if (p.verified) ...[const SizedBox(width: 6), Icon(Icons.verified_rounded, color: AppColors.info, size: 18)],
            ]),
            const SizedBox(height: 2),
            Text([if (p.type != null) p.type!.label, 'Profile: ${p.status.label}'].join(' · '), style: Txt.small),
            if (d.submittedAt != null) Text('Submitted ${dateLabel(d.submittedAt!)}, ${timeLabel(d.submittedAt!)}', style: Txt.small),
          ]),
        ),
        if (_newerId != null) ...[
          const SizedBox(height: 10),
          Card2(
            onTap: () => Navigator.of(context).pushReplacement(fadeRoute(AdminKycDetailScreen(id: _newerId!))),
            child: Row(children: [
              Icon(Icons.history_rounded, size: 20, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(child: Text('This partner has a newer submission.', style: Txt.body)),
              Text('Open', style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
            ]),
          ),
        ],
        if (d.status != KycState.pending) ...[
          const SizedBox(height: 10),
          Card2(
            color: d.status == KycState.rejected ? AppColors.danger.withValues(alpha: 0.06) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                [
                  d.status == KycState.approved ? 'Approved' : 'Rejected',
                  if (d.reviewedAt != null) dateLabel(d.reviewedAt!),
                  if ((d.reviewedBy ?? '').isNotEmpty) 'by ${d.reviewedBy}',
                ].join(' · '),
                style: Txt.h3,
              ),
              if ((d.rejectionReason ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(d.rejectionReason!, style: Txt.body),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 20),
        Text('Details', style: Txt.h3),
        const SizedBox(height: 8),
        Card2(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            KycInfoRow('Legal name', d.legalName, copyable: true),
            divider(),
            KycInfoRow('Aadhaar', d.aadhaar),
            divider(),
            KycInfoRow('PAN', d.pan, copyable: true),
            if ((d.gstin ?? '').isNotEmpty) ...[divider(), KycInfoRow('GSTIN', d.gstin!, copyable: true)],
            divider(),
            KycInfoRow('Payout', bank ? 'Bank account' : 'UPI'),
            if (bank) ...[
              divider(),
              KycInfoRow('Account name', d.bankAccountName ?? '', copyable: true),
              divider(),
              KycInfoRow('Account no.', d.bankAccountNumber ?? '', copyable: true),
              divider(),
              KycInfoRow('IFSC', d.bankIfsc ?? '', copyable: true),
            ] else ...[
              divider(),
              KycInfoRow('UPI ID', d.upiId ?? '', copyable: true),
            ],
          ]),
        ),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: Text('Documents', style: Txt.h3)),
          Text('Links last ${(d.viewExpiresIn / 60).round()} min', style: Txt.small),
        ]),
        const SizedBox(height: 8),
        Card2(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Material(
            type: MaterialType.transparency,
            child: Column(children: [
              if (d.documents.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('No documents', style: Txt.small)),
              for (final (i, doc) in d.documents.indexed) ...[
                if (i > 0) divider(),
                ListTile(
                  onTap: () => _openDoc(doc),
                  dense: true,
                  leading: Icon(doc.isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: AppColors.text),
                  title: Text(doc.label, style: Txt.body),
                  subtitle: Text(
                    [doc.isPdf ? 'PDF' : doc.contentType.replaceFirst('image/', '').toUpperCase(), if (doc.uploadedAt != null) dateLabel(doc.uploadedAt!)].join(' · '),
                    style: Txt.small,
                  ),
                  trailing: Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.muted),
                ),
              ],
            ]),
          ),
        ),
        if (d.status == KycState.pending) ...[
          const SizedBox(height: 20),
          Text('What to check', style: Txt.h3),
          const SizedBox(height: 8),
          Card2(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Material(
              type: MaterialType.transparency,
              child: Column(children: [
                for (final (i, c) in checks.indexed)
                  CheckboxListTile(
                    value: _checked.contains(i),
                    onChanged: (v) => setState(() => v == true ? _checked.add(i) : _checked.remove(i)),
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: AppColors.text,
                    checkColor: AppColors.bg,
                    title: Text(c, style: Txt.body),
                  ),
              ]),
            ),
          ),
          if (!isAdmin) ...[
            const SizedBox(height: 14),
            Text('Only admins can approve or reject.', style: Txt.small),
          ],
        ],
      ],
    );
  }
}

class _RejectSheet extends StatefulWidget {
  const _RejectSheet();

  @override
  State<_RejectSheet> createState() => _RejectSheetState();
}

class _RejectSheetState extends State<_RejectSheet> {
  final _c = TextEditingController();
  static const _quick = [
    'PAN photo is blurry. Please upload a clear scan.',
    'Name on the PAN doesn\'t match the legal name.',
    'Please upload the masked Aadhaar (first 8 digits hidden).',
    'Name on the cheque doesn\'t match the account name.',
  ];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool get _ok => _c.text.trim().length >= 5 && _c.text.trim().length <= 500;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SheetContainer(
          child: Material(
            type: MaterialType.transparency,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Reject submission', style: Txt.h1),
              const SizedBox(height: 4),
              Text('The partner sees this as written. Say what to fix.', style: Txt.bodyMuted),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final q in _quick)
                  ActionChip(
                    label: Text(q, style: Txt.small.copyWith(color: AppColors.text)),
                    backgroundColor: AppColors.surface2,
                    side: BorderSide(color: AppColors.border),
                    onPressed: () => setState(() => _c.text = q),
                  ),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _c,
                autofocus: true,
                minLines: 3,
                maxLines: 5,
                maxLength: 500,
                style: Txt.body,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(hintText: 'e.g. PAN photo is blurry. Please upload a clear scan.'),
              ),
              const SizedBox(height: 8),
              GradientButton(
                label: 'Reject',
                height: 50,
                onTap: _ok ? () => Navigator.pop(context, _c.text.trim()) : null,
              ),
            ]),
          ),
        ),
      );
}

/// Full-screen image with pinch to zoom.
class _DocViewer extends StatelessWidget {
  final KycDocument doc;
  final VoidCallback onOpenExternally;
  const _DocViewer({required this.doc, required this.onOpenExternally});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(children: [
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 6,
                child: Center(
                  child: Image.network(
                    doc.viewUrl!,
                    fit: BoxFit.contain,
                    loadingBuilder: (_, child, p) => p == null ? child : const CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    errorBuilder: (_, _, _) => Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 40),
                      const SizedBox(height: 10),
                      Text('Couldn\'t show this image here.', style: Txt.body.copyWith(color: Colors.white70)),
                      TextButton(onPressed: onOpenExternally, child: const Text('Open in another app')),
                    ]),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 8,
              top: 4,
              right: 8,
              child: Row(children: [
                GlassButton(icon: Icons.close_rounded, onTap: () => Navigator.pop(context)),
                const SizedBox(width: 10),
                Expanded(child: Text(doc.label, style: Txt.h3.copyWith(color: Colors.white))),
                GlassButton(icon: Icons.open_in_new_rounded, onTap: onOpenExternally),
              ]),
            ),
          ]),
        ),
      );
}
