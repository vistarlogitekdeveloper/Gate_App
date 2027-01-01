import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dto/create_gate_entry_request.dart';

/// Where a gate entry kept on the device stands.
enum WaitingStatus {
  /// No answer yet. It may have arrived all the same: sent again under its id,
  /// the server stores it once.
  waiting,

  /// The server said no; nothing is stored there.
  refused,

  /// Stored; kept until the guard has seen its number, or while its photo waits.
  sent,

  /// With the admin, for a blocked material.
  held,
}

/// A saved gate entry (one vehicle) that was not answered at once.
class WaitingEntry {
  const WaitingEntry({
    required this.id,
    required this.userId,
    required this.userName,
    required this.orgId,
    required this.savedAt,
    required this.request,
    this.status = WaitingStatus.waiting,
    this.problem,
    this.unanswered = 0,
    this.sheetNo,
    this.photoName,
    this.photoProblem,
    this.entryId,
    this.entryNo,
    this.savedSheetNo,
    this.gateTimestamp,
    this.answeredAt,
  });

  /// The id it is sent under each time ([CreateGateEntryRequest.clientSaveId]).
  final String id;

  /// Who saved it. Only they see it and send it.
  final String userId;
  final String userName;
  final String orgId;
  final DateTime savedAt;
  final CreateGateEntryRequest request;
  final WaitingStatus status;

  /// What the server said, when it said something.
  final String? problem;

  /// How often it was sent without an answer.
  final int unanswered;

  /// The count sheet number the form showed; the guard may have written it down.
  final String? sheetNo;

  /// A photo that still has to follow; its bytes are kept beside the entry.
  final String? photoName;

  /// Why its photo is not going to arrive; the guard has to add it again.
  final String? photoProblem;

  // What the server made of it.
  final String? entryId;
  final String? entryNo;
  final String? savedSheetNo;
  final DateTime? gateTimestamp;
  final DateTime? answeredAt;

  bool get isWaiting => status == WaitingStatus.waiting;
  bool get hasWork =>
      isWaiting || (photoName != null && status != WaitingStatus.refused);

  WaitingEntry copyWith({
    CreateGateEntryRequest? request,
    WaitingStatus? status,
    String? Function()? problem,
    int? unanswered,
    String? Function()? photoName,
    String? photoProblem,
    String? entryId,
    String? entryNo,
    String? savedSheetNo,
    DateTime? gateTimestamp,
    DateTime? answeredAt,
  }) =>
      WaitingEntry(
        id: id,
        userId: userId,
        userName: userName,
        orgId: orgId,
        savedAt: savedAt,
        request: request ?? this.request,
        status: status ?? this.status,
        problem: problem == null ? this.problem : problem(),
        unanswered: unanswered ?? this.unanswered,
        sheetNo: sheetNo,
        photoName: photoName == null ? this.photoName : photoName(),
        photoProblem: photoProblem ?? this.photoProblem,
        entryId: entryId ?? this.entryId,
        entryNo: entryNo ?? this.entryNo,
        savedSheetNo: savedSheetNo ?? this.savedSheetNo,
        gateTimestamp: gateTimestamp ?? this.gateTimestamp,
        answeredAt: answeredAt ?? this.answeredAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'userName': userName,
        'orgId': orgId,
        'savedAt': savedAt.toUtc().toIso8601String(),
        'request': request.toJson(),
        'status': status.name,
        'problem': problem,
        'unanswered': unanswered,
        'sheetNo': sheetNo,
        'photoName': photoName,
        'photoProblem': photoProblem,
        'entryId': entryId,
        'entryNo': entryNo,
        'savedSheetNo': savedSheetNo,
        'gateTimestamp': gateTimestamp?.toUtc().toIso8601String(),
        'answeredAt': answeredAt?.toUtc().toIso8601String(),
      };

  factory WaitingEntry.fromJson(Map<String, dynamic> json) => WaitingEntry(
        id: json['id'] as String,
        userId: json['userId'] as String,
        userName: json['userName'] as String? ?? '',
        orgId: json['orgId'] as String? ?? '',
        savedAt: DateTime.parse(json['savedAt'] as String),
        request: CreateGateEntryRequest.fromJson(json['request'] as Map<String, dynamic>),
        status: WaitingStatus.values.byName(json['status'] as String),
        problem: json['problem'] as String?,
        unanswered: json['unanswered'] as int? ?? 0,
        sheetNo: json['sheetNo'] as String?,
        photoName: json['photoName'] as String?,
        photoProblem: json['photoProblem'] as String?,
        entryId: json['entryId'] as String?,
        entryNo: json['entryNo'] as String?,
        savedSheetNo: json['savedSheetNo'] as String?,
        gateTimestamp: DateTime.tryParse(json['gateTimestamp'] as String? ?? ''),
        answeredAt: DateTime.tryParse(json['answeredAt'] as String? ?? ''),
      );
}

final waitingEntriesStoreProvider = Provider((ref) => WaitingEntriesStore());

/// The entries of everyone who uses this device, in the storage that survives
/// closing the app. An entry per key, so that two browser tabs do not overwrite
/// each other's.
class WaitingEntriesStore {
  static const _entry = 'gate_waiting_entry_';
  static const _photo = 'gate_waiting_photo_';

  Future<List<WaitingEntry>> all() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // Another tab may have sent some.
    final entries = <WaitingEntry>[];
    for (final key in prefs.getKeys().where((k) => k.startsWith(_entry))) {
      try {
        entries.add(WaitingEntry.fromJson(jsonDecode(prefs.getString(key)!) as Map<String, dynamic>));
      } catch (_) {
        // Written by another version of the app: left alone, not thrown away.
      }
    }
    return entries..sort((a, b) => a.savedAt.compareTo(b.savedAt));
  }

  Future<void> keep(WaitingEntry entry) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString('$_entry${entry.id}', jsonEncode(entry.toJson()))) {
      throw StateError('not kept');
    }
  }

  /// False: too large for this device (a browser keeps about 5 MB).
  Future<bool> keepPhoto(String id, List<int> bytes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString('$_photo$id', base64Encode(bytes));
    } catch (_) {
      return false;
    }
  }

  Future<List<int>?> photo(String id) async {
    final kept = (await SharedPreferences.getInstance()).getString('$_photo$id');
    return kept == null ? null : base64Decode(kept);
  }

  Future<void> removePhoto(String id) async =>
      (await SharedPreferences.getInstance()).remove('$_photo$id');

  Future<void> remove(String id) async {
    await removePhoto(id);
    await (await SharedPreferences.getInstance()).remove('$_entry$id');
  }
}

/// A random UUID (version 4).
String newSaveId() {
  final random = Random.secure();
  final b = List.generate(16, (_) => random.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final hex = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return [hex.substring(0, 8), hex.substring(8, 12), hex.substring(12, 16), hex.substring(16, 20), hex.substring(20)].join('-');
}
