import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/ribbon.dart';
import '../../../core/ui/widgets/section_header.dart';
import '../../../core/ui/widgets/theme_toggle_button.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../../gate_entry/presentation/count_sheet_print.dart';
import '../data/approvals_repository.dart';

final _when = DateFormat('dd MMM yyyy, hh:mm a');
String _plain(Object e) => e.toString().replaceFirst('Exception: ', '');

/// Gate entries with a blocked material: waiting, approved, rejected. An
/// approver decides here; a guard follows what happened to the entries.
class ApprovalsPage extends ConsumerStatefulWidget {
  const ApprovalsPage({super.key});

  @override
  ConsumerState<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends ConsumerState<ApprovalsPage> {
  final _searchCtrl = TextEditingController();
  Timer? _typing;
  late String _status;
  List<HeldEntry>? _entries;
  int _total = 0;
  int _page = 1;
  Map<String, int> _counts = const {};
  String? _error;
  bool _loading = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    // A guard with news finds the decided entry, not the empty Pending list.
    final s = ref.read(approvalStatusProvider);
    _status = ref.read(approvalsTabProvider) ??
        (!s.canDecide && s.decisions.isNotEmpty ? s.decisions.last.status : 'pending');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(approvalsTabProvider.notifier).state = null;
    });
    _load();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final run = ++_run;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = more ? _page + 1 : 1;
      final r = await ref.read(approvalsRepositoryProvider).list(status: _status, q: _searchCtrl.text, page: page);
      if (!mounted || run != _run) return;
      setState(() {
        _entries = [if (more) ...?_entries, ...r.entries];
        _page = page;
        _total = r.total;
        _counts = r.counts;
        _loading = false;
      });
      // My decided entries on this list have now been read.
      final shown = {for (final e in r.entries) e.id};
      final read = ref.read(approvalStatusProvider).decisions.where((d) => shown.contains(d.id)).toList();
      if (read.isNotEmpty) ref.read(approvalStatusProvider.notifier).seen(read);
    } catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _error = _plain(e);
        _loading = false;
      });
    }
  }

  void _show(String status) {
    if (status == _status) return;
    setState(() {
      _status = status;
      _entries = null;
    });
    _load();
  }

  Future<void> _decide(HeldEntry entry, bool approve) async {
    final done = await showDialog<HeldEntry>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DecideDialog(entry: entry, approve: approve),
    );
    if (!mounted) return;
    // Also after Cancel: the attempt may have found it already decided.
    _load();
    ref.read(approvalStatusProvider.notifier).refresh();
    if (done == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(approve
          ? '${done.title} approved${done.countSheetNo == null ? '' : '. Count Sheet ${done.countSheetNo}'}'
          : '${done.title} rejected'),
    ));
  }

  Future<void> _openPhoto(HeldEntry e, String attachmentId) async {
    try {
      final url = await ref.read(approvalsRepositoryProvider).attachmentUrl(e.id, attachmentId);
      if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) throw Exception('Unable to open the photo.');
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_plain(err))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canDecide = ref.watch(approvalStatusProvider.select((s) => s.canDecide));
    // Something was sent or decided elsewhere: show it without a refresh.
    ref.listen(approvalStatusProvider, (before, now) {
      if (before != null && (before.pending != now.pending || before.decisions.length != now.decisions.length)) _load();
    });
    // View on a decision while this page is already open.
    ref.listen(approvalsTabProvider, (_, tab) {
      if (tab == null) return;
      _show(tab);
      Future.microtask(() {
        if (mounted) ref.read(approvalsTabProvider.notifier).state = null;
      });
    });
    final entries = _entries;
    final searching = _searchCtrl.text.trim().isNotEmpty;
    const labels = {'pending': 'Pending', 'approved': 'Approved', 'rejected': 'Rejected'};

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Row(children: [RibbonAccentBar(height: 22), SizedBox(width: 10), Text('Approvals')]),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
          const ThemeToggleButton(),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(isMobile(context) ? 14 : 24, 8, isMobile(context) ? 14 : 24, 110),
          children: [
            SectionHeader(
              title: 'Entries with a blocked material',
              subtitle: canDecide
                  ? 'The gate entry is saved only when you approve it.'
                  : 'These wait for the admin. An approved entry appears in Gate Entry.',
            ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in labels.entries)
                ChoiceChip(
                  label: Text(_counts[s.key] == null ? s.value : '${s.value} (${_counts[s.key]})'),
                  selected: _status == s.key,
                  onSelected: (_) => _show(s.key),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              onChanged: (_) {
                _typing?.cancel();
                _typing = Timer(const Duration(milliseconds: 400), _load);
              },
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search count sheet, vehicle, invoice, vendor or material',
              ),
            ),
            const SizedBox(height: 14),
            if (_error != null)
              VistarCard(
                child: Row(children: [
                  Icon(Icons.error_outline, color: theme.colorScheme.error),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!)),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ]),
              )
            else if (entries == null)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(children: [
                  Icon(Icons.task_alt, size: 36, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(height: 10),
                  Text(searching
                      ? 'Nothing matches your search.'
                      : _status == 'pending'
                          ? 'Nothing is waiting for approval.'
                          : 'No ${_status == 'approved' ? 'approved' : 'rejected'} entries yet.'),
                ]),
              )
            else ...[
              for (final e in entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: HeldEntryCard(
                    key: ValueKey(e.id),
                    entry: e,
                    onApprove: canDecide && e.isPending ? () => _decide(e, true) : null,
                    onReject: canDecide && e.isPending ? () => _decide(e, false) : null,
                    onPrint: e.isApproved && e.countSheetNo != null ? () => offerCountSheetPrint(context, ref, e.countSheetNo!) : null,
                    onPhoto: (id) => _openPhoto(e, id),
                  ),
                ),
              if (entries.length < _total)
                Center(
                  child: OutlinedButton(
                    onPressed: _loading ? null : () => _load(more: true),
                    child: Text(_loading ? 'Loading...' : 'Show more (${_total - entries.length} left)'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class HeldEntryCard extends StatefulWidget {
  final HeldEntry entry;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onPrint;
  final void Function(String attachmentId) onPhoto;
  const HeldEntryCard({super.key, required this.entry, this.onApprove, this.onReject, this.onPrint, required this.onPhoto});

  @override
  State<HeldEntryCard> createState() => _HeldEntryCardState();
}

class _HeldEntryCardState extends State<HeldEntryCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final e = widget.entry;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final (label, color) = switch (e.status) {
      'approved' => ('Approved', Colors.green.shade700),
      'rejected' => ('Rejected', scheme.error),
      _ => ('Pending', Colors.orange.shade800),
    };
    String by(String verb, String? who, DateTime? at) =>
        '$verb${who == null ? '' : ' by $who'}${at == null ? '' : ', ${_when.format(at)}'}';

    return VistarCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(e.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
            child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            e.inward ? 'Gate In' : 'Gate Out',
            if (e.vendorName != null) e.vendorName!,
            '${e.invoices.length} invoice${e.invoices.length == 1 ? '' : 's'}',
          ].join(' · '),
          style: muted,
        ),
        // Approved: shown with the gate entry numbers below.
        if (e.countSheetNo != null && !e.isApproved)
          Text('Count Sheet ${e.countSheetNo}${e.isPending ? '' : ' (not used)'}', style: muted)
        else if (e.isPending)
          Text(
              e.addToCountSheet != null
                  ? 'Adds to Count Sheet ${e.addToCountSheet}'
                  : 'Gets its count sheet number when approved',
              style: muted),
        Text(by('Entered', e.submittedBy, e.submittedAt), style: muted),
        const SizedBox(height: 12),
        for (final b in e.blocked) _line(theme, b),
        if (_all) ...[
          const Divider(height: 20),
          for (final i in e.invoices) ...[
            Text(
              ['Invoice ${i.challanNo}', if (i.documentDate != null) i.documentDate!, if (i.vendorName != null) i.vendorName!].join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            for (final l in i.lines)
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 2),
                child: Text(
                  [
                    l.materialCode ?? 'No material code',
                    if (l.poNumber != null) 'PO ${l.poNumber}',
                    if (l.qtyLabel.isNotEmpty) l.qtyLabel,
                  ].join(' · '),
                  style: l.blocked ? muted?.copyWith(color: scheme.error) : muted,
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (e.transporterName != null) Text('Transporter: ${e.transporterName}', style: muted),
          if (e.lrNumber != null) Text('LR number: ${e.lrNumber}', style: muted),
          if (e.remarks != null) Text('Remark at the gate: ${e.remarks}', style: muted),
        ],
        if (!e.isPending) ...[
          const SizedBox(height: 8),
          Text(by(label, e.decidedBy, e.decidedAt), style: theme.textTheme.bodyMedium),
          if (e.decisionRemark != null) Text('Remark: ${e.decisionRemark}', style: theme.textTheme.bodyMedium),
          if (e.gateEntryNos.isNotEmpty)
            Text(
              '${e.gateEntryNos.length == 1 ? 'Gate entry' : 'Gate entries'} ${e.gateEntryNos.join(', ')}'
              '${e.countSheetNo == null ? '' : ' · Count Sheet ${e.countSheetNo}'}',
              style: muted,
            ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(onPressed: () => setState(() => _all = !_all), child: Text(_all ? 'Hide details' : 'Show details')),
            for (final a in e.attachments)
              TextButton.icon(
                onPressed: () => widget.onPhoto(a.id),
                icon: const Icon(Icons.attach_file, size: 18),
                label: Text(e.attachments.length == 1 ? 'Invoice photo' : a.name),
              ),
            if (widget.onPrint != null)
              OutlinedButton.icon(
                  onPressed: widget.onPrint, icon: const Icon(Icons.print_outlined, size: 18), label: const Text('Print count sheet')),
            if (widget.onReject != null)
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                onPressed: widget.onReject,
                child: const Text('Reject'),
              ),
            if (widget.onApprove != null) FilledButton(onPressed: widget.onApprove, child: const Text('Approve')),
          ],
        ),
      ]),
    );
  }

  Widget _line(ThemeData theme, HeldLine b) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.block, size: 18, color: theme.colorScheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: b.materialCode ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
              if (b.description != null) TextSpan(text: '  ${b.description}'),
              if (b.qtyLabel.isNotEmpty) TextSpan(text: '  ·  ${b.qtyLabel}'),
            ])),
          ),
        ]),
      );
}

/// Approve or reject, with an optional remark. Pops with the decided entry.
class DecideDialog extends ConsumerStatefulWidget {
  final HeldEntry entry;
  final bool approve;
  const DecideDialog({super.key, required this.entry, required this.approve});

  @override
  ConsumerState<DecideDialog> createState() => _DecideDialogState();
}

class _DecideDialogState extends ConsumerState<DecideDialog> {
  final _remark = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _remark.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final done = await ref
          .read(approvalsRepositoryProvider)
          .decide(widget.entry.id, approve: widget.approve, remark: _remark.text);
      if (mounted) Navigator.of(context).pop(done);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _plain(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final action = widget.approve ? 'Approve' : 'Reject';
    return AlertDialog(
      title: Text('$action ${widget.entry.title}?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.approve
                ? 'The gate entry is saved now, in the name of ${widget.entry.submittedBy ?? 'the person who entered it'}.'
                : 'No gate entry is saved. ${widget.entry.submittedBy ?? 'The person who entered it'} is told.'),
            const SizedBox(height: 14),
            TextField(
              controller: _remark,
              enabled: !_saving,
              autofocus: true,
              maxLength: 500,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Remark (optional)'),
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: scheme.error)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          style: widget.approve ? null : FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(action),
        ),
      ],
    );
  }
}
