import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/dio_provider.dart';

/// Blocked materials (server migration 312). A gate entry with a blocked
/// material is not saved: it waits here ("held") until the admin approves or
/// rejects it. Per organisation; where it is off nothing of this shows.

String? _text(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

DateTime? _date(Object? v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;
List<Map<String, dynamic>> _maps(Object? v) =>
    v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : const [];
List<String> _strings(Object? v) => v is List ? v.map((e) => e.toString()).toList() : const [];

/// One material line of a held entry.
class HeldLine {
  final String? materialCode;
  final String? description;
  final String? poNumber;
  final num? qty;
  final String? uom;
  final bool blocked;

  const HeldLine({this.materialCode, this.description, this.poNumber, this.qty, this.uom, this.blocked = false});

  factory HeldLine.fromJson(Map<String, dynamic> j, {bool? blocked}) => HeldLine(
        materialCode: _text(j['materialCode']),
        description: _text(j['description']),
        poNumber: _text(j['poNumber']),
        qty: j['qty'] is num ? j['qty'] as num : num.tryParse('${j['qty']}'),
        uom: _text(j['uom']),
        blocked: blocked ?? j['blocked'] == true,
      );

  String get qtyLabel => qty == null || qty == 0 ? '' : '$qty ${uom ?? ''}'.trim();
}

class HeldInvoice {
  final String challanNo;
  final String? vendorName;
  final String? documentDate;
  final List<HeldLine> lines;
  const HeldInvoice({required this.challanNo, this.vendorName, this.documentDate, this.lines = const []});

  factory HeldInvoice.fromJson(Map<String, dynamic> j) => HeldInvoice(
        challanNo: _text(j['challanNo']) ?? '-',
        vendorName: _text(j['vendorName']),
        documentDate: _text(j['documentDate']),
        lines: _maps(j['items']).map(HeldLine.fromJson).toList(),
      );
}

/// A gate entry waiting for the admin, or decided.
class HeldEntry {
  final String id;

  /// pending | approved | rejected
  final String status;
  final bool inward;
  final DateTime? gateTime;
  final String? vehicleNo;
  final String? vendorName;
  final String? transporterName;
  final String? lrNumber;
  final String? remarks;
  final List<HeldInvoice> invoices;
  final List<HeldLine> blocked;
  final List<({String id, String name})> attachments;
  final String? submittedBy;
  final DateTime? submittedAt;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionRemark;
  final List<String> gateEntryNos;

  /// Given on approval. Only entries held by an older server have one while
  /// they wait, and those keep it.
  final String? countSheetNo;

  /// The saved count sheet this adds an invoice to, if it does.
  final String? addToCountSheet;

  const HeldEntry({
    required this.id,
    required this.status,
    this.inward = true,
    this.gateTime,
    this.vehicleNo,
    this.vendorName,
    this.transporterName,
    this.lrNumber,
    this.remarks,
    this.invoices = const [],
    this.blocked = const [],
    this.attachments = const [],
    this.submittedBy,
    this.submittedAt,
    this.decidedBy,
    this.decidedAt,
    this.decisionRemark,
    this.gateEntryNos = const [],
    this.countSheetNo,
    this.addToCountSheet,
  });

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';

  /// "MH12AB1234", or the first invoice when no vehicle was entered.
  String get title => vehicleNo ?? (invoices.isEmpty ? 'Gate entry' : 'Invoice ${invoices.first.challanNo}');

  factory HeldEntry.fromJson(Map<String, dynamic> j) => HeldEntry(
        id: j['id'].toString(),
        status: _text(j['status']) ?? 'pending',
        inward: j['gateMovement'] != 'out',
        gateTime: _date(j['gateTimestamp']),
        vehicleNo: _text(j['vehicleNo']),
        vendorName: _text(j['vendorName']),
        transporterName: _text(j['transporterName']),
        lrNumber: _text(j['lrNumber']),
        remarks: _text(j['remarks']),
        invoices: _maps(j['invoices']).map(HeldInvoice.fromJson).toList(),
        blocked: _maps(j['blocked']).map((b) => HeldLine.fromJson(b, blocked: true)).toList(),
        attachments:
            _maps(j['attachments']).map((a) => (id: a['id'].toString(), name: _text(a['fileName']) ?? 'Attachment')).toList(),
        submittedBy: _text(j['submittedBy']),
        submittedAt: _date(j['submittedAt']),
        decidedBy: _text(j['decidedBy']),
        decidedAt: _date(j['decidedAt']),
        decisionRemark: _text(j['decisionRemark']),
        gateEntryNos: _strings(j['gateEntryNos']),
        countSheetNo: _text(j['countSheetNo']),
        addToCountSheet: _text(j['addToCountSheet']),
      );
}

/// What the menu badge and the notifications need.
class ApprovalStatus {
  /// The organisation has blocked materials switched on.
  final bool enabled;

  /// Every invoice of a new gate entry needs its material number.
  final bool materialRequired;

  /// An entry sent for approval gets its count sheet number when approved, not
  /// the one shown on the form.
  final bool numberOnApproval;
  final bool canDecide;
  final int pending;

  /// My own entries the admin decided and I have not seen yet.
  final List<HeldEntry> decisions;

  /// The server has answered; before that [enabled] is only a guess.
  final bool known;

  const ApprovalStatus(
      {this.enabled = false,
      this.materialRequired = false,
      this.numberOnApproval = false,
      this.canDecide = false,
      this.pending = 0,
      this.decisions = const [],
      this.known = false});
  static const off = ApprovalStatus();

  factory ApprovalStatus.fromJson(Map<String, dynamic> j) => ApprovalStatus(
        enabled: j['enabled'] == true,
        materialRequired: j['materialRequired'] == true,
        numberOnApproval: j['numberOnApproval'] == true,
        canDecide: j['canDecide'] == true,
        pending: j['pending'] is int ? j['pending'] as int : 0,
        decisions: _maps(j['decisions']).map(HeldEntry.fromJson).toList(),
        known: true,
      );

  /// Number on the menu item: what waits for an approver, or news for a guard.
  int get badge => canDecide ? pending : decisions.length;
}

class BlockedMaterial {
  final String id;
  final String materialCode;
  final String? description;
  final String? updatedBy;
  final DateTime? updatedAt;
  const BlockedMaterial({required this.id, required this.materialCode, this.description, this.updatedBy, this.updatedAt});

  factory BlockedMaterial.fromJson(Map<String, dynamic> j) => BlockedMaterial(
        id: j['id'].toString(),
        materialCode: _text(j['materialCode']) ?? '',
        description: _text(j['description']),
        updatedBy: _text(j['updatedBy']),
        updatedAt: _date(j['updatedAt']),
      );
}

/// The save was not refused: it is stored and waits for the admin. Thrown by
/// the gate entry form's save instead of returning a created entry.
class EntryHeldForApproval implements Exception {
  final String heldEntryId;
  final List<String> materials;

  /// The invoice photo did not reach the server.
  final bool photoFailed;

  /// Null: it gets its number when approved. An older server kept the number
  /// on the form (or its replacement).
  final String? countSheetNo;
  const EntryHeldForApproval(this.heldEntryId, this.materials, {this.photoFailed = false, this.countSheetNo});

  /// From the create answer's data (`{held: true, heldEntry: {...}}`), or null
  /// when an ordinary gate entry was created.
  static EntryHeldForApproval? fromCreate(Object? data) {
    if (data is! Map || data['held'] != true || data['heldEntry'] is! Map) return null;
    final e = HeldEntry.fromJson(Map<String, dynamic>.from(data['heldEntry'] as Map));
    return EntryHeldForApproval(e.id, {for (final b in e.blocked) b.materialCode ?? ''}.where((c) => c.isNotEmpty).toList(),
        countSheetNo: e.countSheetNo);
  }

  @override
  String toString() => 'Sent to the admin for approval.';
}

class ApprovalsRepository {
  final ApiClient _api;
  ApprovalsRepository(this._api);

  Map<String, dynamic> _ok(Map<String, dynamic> res) {
    if (res['success'] != true) throw Exception(res['message']?.toString() ?? 'Something went wrong. Try again.');
    return res;
  }

  static int _total(Map<String, dynamic> res) {
    final p = res['pagination'];
    return p is Map && p['total'] is int ? p['total'] as int : 0;
  }

  Future<ApprovalStatus> status() async {
    final res = _ok(await _api.getRaw('/held-entries/status'));
    return ApprovalStatus.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  Future<void> markSeen(List<String> ids) async => _ok(await _api.postRaw('/held-entries/seen', data: {'ids': ids}));

  /// [counts]: how many are pending / approved / rejected for this search.
  Future<({List<HeldEntry> entries, int total, Map<String, int> counts})> list(
      {required String status, String q = '', int page = 1}) async {
    final res = _ok(await _api.getRaw('/held-entries',
        queryParameters: {'status': status, 'page': page, if (q.trim().isNotEmpty) 'q': q.trim()}));
    final s = res['summary'];
    return (
      entries: _maps(res['data']).map(HeldEntry.fromJson).toList(),
      total: _total(res),
      counts: {
        if (s is Map)
          for (final k in const ['pending', 'approved', 'rejected']) k: s[k] is int ? s[k] as int : 0,
      },
    );
  }

  Future<HeldEntry> decide(String id, {required bool approve, String remark = ''}) async {
    final res = _ok(await _api.postRaw('/held-entries/${Uri.encodeComponent(id)}/${approve ? 'approve' : 'reject'}',
        data: {if (remark.trim().isNotEmpty) 'remark': remark.trim()}));
    return HeldEntry.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  Future<void> uploadAttachment(String id, {required String fileName, String? filePath, List<int>? bytes}) async {
    final file = filePath != null && filePath.isNotEmpty
        ? await MultipartFile.fromFile(filePath, filename: fileName)
        : MultipartFile.fromBytes(bytes ?? const [], filename: fileName);
    _ok(await _api.postRaw('/held-entries/${Uri.encodeComponent(id)}/attachments',
        data: FormData.fromMap({'file': file}), options: fileUpload()));
  }

  Future<String> attachmentUrl(String id, String attachmentId) async {
    final res = _ok(await _api
        .getRaw('/held-entries/${Uri.encodeComponent(id)}/attachments/${Uri.encodeComponent(attachmentId)}/url'));
    return (res['data'] as Map)['signedUrl'].toString();
  }

  // The admin's list of blocked materials.
  Future<({List<BlockedMaterial> items, int total})> materials({String q = '', int page = 1}) async {
    final res = _ok(await _api.getRaw('/blocked-materials',
        queryParameters: {'page': page, if (q.trim().isNotEmpty) 'q': q.trim()}));
    return (items: _maps(res['data']).map(BlockedMaterial.fromJson).toList(), total: _total(res));
  }

  /// Which of [codes] this person may not bring in without approval: the code
  /// as sent, with its description.
  Future<Map<String, String?>> checkMaterials(Iterable<String> codes) async {
    final res = _ok(await _api.postRaw('/blocked-materials/check', data: {'codes': codes.toList()}));
    final data = res['data'];
    return {for (final b in _maps(data is Map ? data['blocked'] : null)) b['code'].toString(): _text(b['description'])};
  }

  /// Adds a material, or changes the one with [id].
  Future<void> saveMaterial({String? id, required String code, required String description}) async {
    final data = {'materialCode': code.trim(), 'description': description.trim()};
    _ok(id == null
        ? await _api.postRaw('/blocked-materials', data: data)
        : await _api.patchRaw('/blocked-materials/${Uri.encodeComponent(id)}', data: data));
  }

  Future<void> deleteMaterial(String id) async =>
      _ok(await _api.deleteRaw('/blocked-materials/${Uri.encodeComponent(id)}'));
}

final approvalsRepositoryProvider = Provider<ApprovalsRepository>((ref) => ApprovalsRepository(ref.read(apiClientProvider)));

/// Asks the server every 30 seconds while the app is open (every 10 minutes
/// where blocked materials are off), and when the app comes back to the front.
class ApprovalStatusController extends Notifier<ApprovalStatus> {
  static const _on = Duration(seconds: 30);
  static const _off = Duration(minutes: 10);
  Timer? _timer;
  int _run = 0;

  @override
  ApprovalStatus build() {
    // Starts again for each person who signs in.
    final user = ref.watch(sessionControllerProvider.select((s) => s is Authenticated ? s.userId : null));
    final run = ++_run;
    ref.onDispose(() {
      _run++;
      _timer?.cancel();
    });
    if (user == null) return ApprovalStatus.off;
    final life = AppLifecycleListener(onResume: refresh);
    ref.onDispose(life.dispose);
    Future.microtask(() {
      if (run == _run) refresh();
    });
    return ApprovalStatus.off;
  }

  Future<void> refresh() async {
    final run = _run;
    _timer?.cancel();
    try {
      final s = await ref.read(approvalsRepositoryProvider).status();
      if (run != _run) return;
      state = s;
    } catch (_) {
      // Offline, or an older server: keep what is known.
      if (run != _run) return;
    }
    _timer?.cancel();
    _timer = Timer(state.enabled ? _on : _off, refresh);
  }

  /// The guard has read these decisions.
  Future<void> seen(List<HeldEntry> read) async {
    if (read.isEmpty) return;
    final ids = read.map((e) => e.id).toList();
    state = ApprovalStatus(
      enabled: state.enabled,
      materialRequired: state.materialRequired,
      canDecide: state.canDecide,
      pending: state.pending,
      decisions: state.decisions.where((d) => !ids.contains(d.id)).toList(),
      known: state.known,
    );
    try {
      await ref.read(approvalsRepositoryProvider).markSeen(ids);
    } catch (_) {
      // Shown again at the next check.
    }
  }
}

/// Which list the Approvals page should show next (View on a decision), if any.
final approvalsTabProvider = StateProvider<String?>((ref) => null);

final approvalStatusProvider =
    NotifierProvider<ApprovalStatusController, ApprovalStatus>(ApprovalStatusController.new);
