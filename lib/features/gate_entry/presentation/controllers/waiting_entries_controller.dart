import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../../../../core/auth/session_controller.dart';
import '../../../../core/auth/session_state.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/api_response.dart';
import '../../../approvals/data/approvals_repository.dart';
import '../../../reports/data/audit_repository_impl.dart';
import '../../data/dto/create_gate_entry_request.dart';
import '../../data/gate_entry_repository_impl.dart';
import '../../data/waiting_entries_store.dart';
import '../../domain/models/gate_entry.dart';
import 'entry_photo_sender.dart';
import 'gate_entry_controller.dart';

/// What became of a save.
sealed class SaveResult {
  const SaveResult();
}

class EntryStored extends SaveResult {
  const EntryStored(this.entry);
  final GateEntry entry;
}

class EntryHeld extends SaveResult {
  const EntryHeld(this.held);
  final EntryHeldForApproval held;
}

/// The server said no. It can be corrected and saved again under its id.
class EntryRefused extends SaveResult {
  const EntryRefused(this.reason);
  final String reason;
}

/// No answer. [kept]: it is on the device, and is sent from there.
class EntryUnanswered extends SaveResult {
  const EntryUnanswered({this.kept = false, this.trouble});
  final bool kept;

  /// What the server said, if it is the server that is in trouble.
  final String? trouble;
}

class WaitingEntries {
  const WaitingEntries({this.mine = const [], this.others = const [], this.sending = const {}});

  /// Of the person signed in.
  final List<WaitingEntry> mine;

  /// Not sent yet, of colleagues who used this device. They are sent when those
  /// sign in here.
  final List<WaitingEntry> others;
  final Set<String> sending;

  WaitingEntries copyWith({List<WaitingEntry>? mine, List<WaitingEntry>? others, Set<String>? sending}) =>
      WaitingEntries(mine: mine ?? this.mine, others: others ?? this.others, sending: sending ?? this.sending);

  /// What would be left behind on this device by signing out.
  int get unsent => mine.where((e) => e.hasWork || e.status == WaitingStatus.refused).length;
}

final waitingEntriesProvider =
    NotifierProvider<WaitingEntriesController, WaitingEntries>(WaitingEntriesController.new);

/// Saves gate entries on the device first and sends them from there, until the
/// server has answered. Each has an id of its own, so that one that arrived
/// without its answer coming back is stored once.
class WaitingEntriesController extends Notifier<WaitingEntries> {
  /// Between two rounds while something waits: soon at first.
  static const _pauses = [Duration(seconds: 10), Duration(seconds: 20), Duration(seconds: 40), Duration(minutes: 1)];

  /// An answered entry stays in the list this long, unless put away before.
  static const _keepAnswered = Duration(hours: 24);

  /// A device that is slow to write must not hold up the vehicle.
  static const _storageWait = Duration(seconds: 2);

  Timer? _timer;
  int _round = 0;
  int _run = 0;
  Authenticated? _user;
  bool _busy = false;

  WaitingEntriesStore get _store => ref.read(waitingEntriesStoreProvider);

  @override
  WaitingEntries build() {
    // Starts again for each person who signs in.
    final user = ref.watch(sessionControllerProvider.select((s) => s is Authenticated ? s : null));
    final run = ++_run;
    _user = user;
    ref.onDispose(() {
      _run++;
      _timer?.cancel();
    });
    if (user != null) {
      final life = AppLifecycleListener(onResume: sendAll);
      ref.onDispose(life.dispose);
      Future.microtask(() => _load(run));
    }
    return const WaitingEntries();
  }

  Future<void> _load(int run) async {
    final user = _user;
    if (user == null) return;
    final List<WaitingEntry> kept;
    try {
      kept = await _store.all();
    } catch (_) {
      return; // No storage on this device: nothing can be waiting there.
    }
    if (run != _run) return;
    final mine = <WaitingEntry>[];
    for (final e in kept.where((e) => e.userId == user.userId)) {
      final old = !e.hasWork &&
          e.status != WaitingStatus.refused &&
          DateTime.now().difference(e.answeredAt ?? e.savedAt) > _keepAnswered;
      if (old) {
        await _store.remove(e.id);
      } else if (!state.mine.any((m) => m.id == e.id)) {
        mine.add(e);
      }
    }
    if (run != _run) return;
    state = state.copyWith(
      mine: [...mine, ...state.mine],
      others: kept
          .where((e) => e.userId != user.userId && e.orgId == user.organization.id && e.hasWork)
          .toList(),
    );
    await sendAll();
  }

  /// Saves [request] from the form. It is on the device before it is sent, so
  /// it is not lost if the app is closed meanwhile.
  Future<SaveResult> save(
    CreateGateEntryRequest request, {
    required String saveId,
    String? sheetNo,
    String? photoName,
    String? photoPath,
    List<int>? photoBytes,
  }) async {
    final user = _user;
    // Corrected after it was refused: it came when it came.
    final before = state.mine.where((e) => e.id == saveId).firstOrNull;
    var entry = WaitingEntry(
      id: saveId,
      userId: user?.userId ?? '',
      userName: user?.fullName ?? '',
      orgId: user?.organization.id ?? '',
      savedAt: before?.savedAt ?? DateTime.now(),
      request: request,
      sheetNo: sheetNo,
      // Kept with the refused entry already, unless it was changed in the form.
      photoName: photoName != null && photoName == before?.photoName ? photoName : null,
    );
    var kept = false;
    if (user != null) {
      try {
        await _store.keep(entry).timeout(_storageWait);
        kept = true;
      } catch (_) {
        // Sent all the same; the form stays open if there is no answer.
      }
    }

    final result = await _send(entry);
    switch (result) {
      case EntryStored() || EntryHeld():
        if (result is EntryStored) ref.read(gateEntryControllerProvider.notifier).entryStored();
        // The form says it, and sees to the photo. Not waited for: were the app
        // closed before it is off the device, the entry is sent again and stored
        // once.
        unawaited(_forget(entry));
      case EntryRefused(:final reason):
        if (before == null) {
          unawaited(_forget(entry));
        } else {
          await _update(entry.copyWith(status: WaitingStatus.refused, problem: () => reason, photoName: () => before.photoName));
        }
      case EntryUnanswered(:final trouble):
        if (!kept) return result;
        entry = entry.copyWith(unanswered: 1, problem: () => trouble);
        if (photoName != null) entry = await _keepPhoto(entry, photoName, photoPath, photoBytes);
        await _update(entry);
        _round = 0;
        _next();
        return EntryUnanswered(kept: true, trouble: trouble);
    }
    return result;
  }

  Future<WaitingEntry> _keepPhoto(WaitingEntry entry, String name, String? path, List<int>? bytes) async {
    try {
      final photo = UnsentPhoto('', name, bytes: bytes ?? await XFile(path!).readAsBytes(), isNew: true);
      await photo.shrink();
      if (await _store.keepPhoto(entry.id, photo.bytes!)) {
        return entry.copyWith(photoName: () => photo.fileName);
      }
    } catch (_) {}
    return entry.copyWith(photoProblem: 'It was too large to keep on this device.');
  }

  /// Sends everything that waits, one after the other.
  Future<void> sendAll() async {
    if (_busy || _user == null) return;
    _busy = true;
    _timer?.cancel();
    try {
      for (final id in [for (final e in state.mine) if (e.hasWork) e.id]) {
        if (!await _sendKept(id)) break; // The line is down: no use trying the next.
      }
    } finally {
      _busy = false;
    }
    _next();
  }

  /// "Send now".
  Future<void> sendNow() {
    _round = 0;
    return sendAll();
  }

  void _next() {
    _timer?.cancel();
    if (_user == null || !state.mine.any((e) => e.hasWork)) return;
    _timer = Timer(_pauses[_round.clamp(0, _pauses.length - 1)], sendAll);
    _round++;
  }

  /// False: there was no answer at all. A server that has trouble with this one
  /// may take the next.
  Future<bool> _sendKept(String id) async {
    final run = _run;
    var entry = state.mine.where((e) => e.id == id).firstOrNull;
    if (entry == null || run != _run) return true;
    state = state.copyWith(sending: {...state.sending, id});
    try {
      if (entry.isWaiting) {
        switch (await _send(entry)) {
          case EntryStored(entry: final stored):
            entry = entry.copyWith(
              status: WaitingStatus.sent,
              entryId: stored.id,
              entryNo: stored.gateEntryNo,
              savedSheetNo: stored.countSheetNo,
              gateTimestamp: stored.gateTimestamp,
              answeredAt: DateTime.now(),
              problem: () => null,
            );
            // The list, if it is open: the page that is being read.
            if (ref.exists(gateEntryControllerProvider)) {
              unawaited(ref.read(gateEntryControllerProvider.notifier).fetchEntries());
            }
          case EntryHeld(:final held):
            entry = entry.copyWith(status: WaitingStatus.held, entryId: held.heldEntryId, answeredAt: DateTime.now(), problem: () => null);
          case EntryRefused(:final reason):
            entry = entry.copyWith(status: WaitingStatus.refused, problem: () => reason);
          case EntryUnanswered(:final trouble):
            await _update(entry.copyWith(unanswered: entry.unanswered + 1, problem: () => trouble));
            return trouble != null;
        }
        await _update(entry);
      }
      return await _sendPhoto(entry);
    } finally {
      if (run == _run) state = state.copyWith(sending: {...state.sending}..remove(id));
    }
  }

  Future<bool> _sendPhoto(WaitingEntry entry) async {
    final name = entry.photoName;
    if (name == null || entry.status == WaitingStatus.refused) return true;
    final bytes = await _store.photo(entry.id);
    if (bytes != null) {
      final sender = ref.read(entryPhotoSenderProvider);
      final answer = entry.status == WaitingStatus.held
          ? await sender.sendToHeld(entry.entryId!, name, bytes: bytes)
          // Looked for first: it may have arrived without an answer.
          : await sender.send(UnsentPhoto(entry.entryId!, name, bytes: bytes, isNew: true, tried: true));
      if (answer.refused) {
        entry = entry.copyWith(photoProblem: answer.why);
      } else if (!answer.arrived) {
        return answer.why.isNotEmpty;
      }
    }
    await _store.removePhoto(entry.id);
    await _update(entry.copyWith(photoName: () => null));
    return true;
  }

  Future<SaveResult> _send(WaitingEntry entry) async {
    final approvals = ref.read(approvalStatusProvider.notifier);
    final audit = ref.read(auditRepositoryProvider);
    final user = _user;
    ApiResponse<GateEntry> answer;
    try {
      final waited = DateTime.now().difference(entry.savedAt).inSeconds;
      answer = await ref.read(gateEntryRepositoryProvider).createGateEntry(
          entry.request.sentAs(entry.id, waitedSeconds: waited < 0 ? 0 : waited));
    } catch (_) {
      return const EntryUnanswered();
    }
    final stored = answer.data;
    if (answer.success && stored != null) {
      final invoices = entry.request.invoiceEntries.map((i) => i.challanNo).join(', ');
      unawaited(Future(() => audit.logAction(
          user?.userId ?? 'Unknown',
          user?.role.label ?? 'Unknown',
          'Gate Entry',
          'Create',
          'User triggered ${entry.request.gateMovement} Entry for Challan $invoices (Vendor: ${entry.request.vendorName})')).catchError((_) {}));
      return EntryStored(stored);
    }
    final details = answer.error?.details;
    if (details is EntryHeldForApproval) {
      unawaited(approvals.refresh());
      return EntryHeld(details);
    }
    return isRefusal(answer.statusCode, details)
        ? EntryRefused(answer.message)
        : EntryUnanswered(trouble: (answer.statusCode ?? 0) >= 500 ? answer.message : null);
  }

  /// Off the list: sent and seen, or given up by the guard.
  Future<void> remove(WaitingEntry entry) => _forget(entry);

  Future<void> _forget(WaitingEntry entry) async {
    if (state.mine.any((e) => e.id == entry.id)) {
      state = state.copyWith(mine: state.mine.where((e) => e.id != entry.id).toList());
    }
    try {
      await _store.remove(entry.id);
    } catch (_) {}
  }

  Future<void> _update(WaitingEntry entry) async {
    if (entry.userId == _user?.userId) {
      final known = state.mine.any((e) => e.id == entry.id);
      state = state.copyWith(mine: [
        for (final e in state.mine) e.id == entry.id ? entry : e,
        if (!known) entry,
      ]);
    }
    try {
      await _store.keep(entry);
    } catch (_) {
      // It was kept when it was saved, and is sent from there again.
    }
  }

  /// The count sheet number a form is given may be one that a waiting entry
  /// carries: until that is sent, the server takes it for unused.
  bool holdsSheet(String countSheetId, {String? except}) =>
      state.mine.any((e) => e.isWaiting && e.id != except && e.request.countSheetId == countSheetId);
}
