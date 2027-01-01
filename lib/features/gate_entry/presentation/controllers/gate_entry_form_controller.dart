import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'entry_photo_sender.dart';
import 'gate_entry_controller.dart';
import 'waiting_entries_controller.dart';
import '../../../../core/auth/session_controller.dart';
import '../../../../core/auth/session_state.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../approvals/data/approvals_repository.dart';
import '../../../reports/data/audit_repository_impl.dart';
import '../../data/gate_entry_repository_impl.dart';
import '../../data/dto/create_gate_entry_request.dart';
import '../../domain/models/gate_entry.dart';

class GateEntryFormController extends AsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  Future<GateEntry?> submit(Map<String, dynamic> params,
      {String? gateEntryId,
      String? attachmentFileName,
      String? attachmentPath,
      List<int>? bytes}) async {
    state = const AsyncLoading();
    _unsentPhoto = null;
    try {
      final invoiceEntries = (params['invoice_entries'] as List<dynamic>? ??
              const <dynamic>[])
          .map((entry) {
            final rawQuantity = entry['quantity'];
            final quantity = rawQuantity is num
                ? rawQuantity.toInt()
                : int.tryParse((rawQuantity ?? '').toString()) ?? 0;
            return CreateGateEntryInvoiceEntryRequest(
              challanNo: (entry['challanNo'] ?? '').toString().trim(),
              documentDate: (entry['documentDate'] ?? '').toString().trim(),
              poNumber: (entry['poNumber'] ?? '').toString().trim(),
              partNumber: (entry['partNumber'] ?? '').toString().trim(),
              quantity: quantity,
              uom: (entry['uom'] ?? 'EA').toString().trim().toUpperCase(),
              // Another vendor's invoice on the same vehicle.
              vendorCode: (entry['vendorCode'] ?? '').toString().trim(),
              vendorName: (entry['vendorName'] ?? '').toString().trim(),
            );
          })
          .where((entry) => entry.challanNo.isNotEmpty)
          .toList();
      final invoiceChallanNos =
          invoiceEntries.map((entry) => entry.challanNo).toList();
      final challanNos = invoiceChallanNos.isNotEmpty
          ? invoiceChallanNos
          : (params['challan_nos'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
      final primaryChallanNo = challanNos.isNotEmpty
          ? challanNos.first
          : params['challan_no'].toString().trim();

      final isUpdate = gateEntryId != null && gateEntryId.isNotEmpty;
      final session = ref.read(sessionControllerProvider);
      final userId = session is Authenticated ? session.userId : 'Unknown';
      final role = session is Authenticated ? session.role.label : 'Unknown';
      GateEntry? createdEntry;

      if (isUpdate) {
        final updatePayload = _buildUpdatePayload(params);

        // Update existing entry
        final response = await ref
            .read(gateEntryRepositoryProvider)
            .updateGateEntry(gateEntryId, updatePayload);

        if (!response.success) {
          throw Exception(response.message.isNotEmpty
              ? response.message
              : 'Failed to update gate entry');
        }

        _keepPhoto(gateEntryId, attachmentFileName, attachmentPath, bytes,
            isNew: false);

        _fireAndForget(() => ref.read(auditRepositoryProvider).logAction(
            userId,
            role,
            'Gate Entry',
            'Edit',
            'User updated Gate Entry $gateEntryId (Challan: ${params['challan_no']})'));
      } else {
        if (invoiceEntries.isEmpty) {
          throw Exception('At least one invoice entry is required');
        }

        // Create new entry
        final request = CreateGateEntryRequest(
          gateMovement: params['gate_movement'],
          vendorName: params['vendor_name'],
          vendorCode: params['vendor_code'],
          invoiceEntries: invoiceEntries,
          challanNo: primaryChallanNo,
          challanNos: challanNos.length > 1 ? challanNos : null,
          lrNumber: params['lr_number'],
          driverContactNo: params['driver_contact_no'],
          vehicleNo: params['vehicle_no'],
          transporterName: params['transporter_name'],
          noOfLineItems: _parseOptionalInt(params['no_of_line_items']),
          remark: _normalizeOptionalString(params['remark']),
          gateTimestamp: _normalizeOptionalString(params['gate_timestamp']),
          countSheetId: _normalizeOptionalString(params['count_sheet_id']),
          appendToCountSheet:
              _normalizeOptionalString(params['append_to_count_sheet']),
          vehicleReportId:
              _normalizeOptionalString(params['vehicle_report_id']),
          requestApproval: params['request_approval'] as bool?,
        );

        final result = await ref.read(waitingEntriesProvider.notifier).save(
              request,
              saveId: params['save_id'] as String,
              sheetNo: _normalizeOptionalString(params['count_sheet_no']),
              photoName: attachmentFileName,
              photoPath: attachmentPath,
              photoBytes: bytes,
            );
        switch (result) {
          case EntryStored(:final entry):
            createdEntry = entry;
            if (entry.id.isNotEmpty) {
              _keepPhoto(entry.id, attachmentFileName, attachmentPath, bytes,
                  isNew: true);
            }
          case EntryHeld(:final held):
            // Waits for the admin: the photo goes with it.
            final hasPhoto = attachmentFileName != null &&
                attachmentFileName.isNotEmpty &&
                (attachmentPath != null || bytes != null);
            final photoSent = !hasPhoto ||
                (await ref.read(entryPhotoSenderProvider).sendToHeld(
                        held.heldEntryId, attachmentFileName,
                        path: attachmentPath, bytes: bytes))
                    .arrived;
            throw EntryHeldForApproval(held.heldEntryId, held.materials,
                photoFailed: !photoSent, countSheetNo: held.countSheetNo);
          case EntryRefused(:final reason):
            // What the server said: "Duplicate challan detected", a missing
            // material number. The guard corrects it here.
            throw RefusedException(reason);
          case EntryUnanswered(kept: true):
            throw const EntryKeptOnDevice();
          case EntryUnanswered(:final trouble):
            throw RefusedException(trouble ??
                'There was no answer from the server. Save again: it is not stored twice.');
        }
      }

      // The list, in the background. A create has read it again already.
      if (isUpdate) {
        _fireAndForget(
          () => ref.read(gateEntryControllerProvider.notifier).fetchEntries(),
        );
      }
      state = const AsyncData(null);
      return isUpdate ? null : createdEntry;
    } on EntryHeldForApproval {
      state = const AsyncData(null);
      rethrow;
    } on EntryKeptOnDevice {
      state = const AsyncData(null);
      rethrow;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  /// The photo of the entry just saved, still to be sent. It goes after the
  /// save, so that the guard knows the entry is in while it is on its way.
  UnsentPhoto? get unsentPhoto => _unsentPhoto;
  UnsentPhoto? _unsentPhoto;

  void _keepPhoto(String id, String? fileName, String? path, List<int>? bytes,
      {required bool isNew}) {
    if (fileName == null || fileName.isEmpty) return;
    if (path == null && bytes == null) return;
    _unsentPhoto =
        UnsentPhoto(id, fileName, path: path, bytes: bytes, isNew: isNew);
  }

  /// Sends [unsentPhoto]. Null: it is there. Otherwise why not, and it can be
  /// sent again.
  Future<String?> sendPhoto() async {
    final photo = _unsentPhoto;
    if (photo == null) return null;
    final answer = await ref.read(entryPhotoSenderProvider).send(photo);
    if (!answer.arrived) return answer.why;
    _unsentPhoto = null;
    return null;
  }

  void _fireAndForget(Future<void> Function() action) {
    Future.microtask(() async {
      try {
        await action();
      } catch (_) {
        // best-effort background work
      }
    });
  }

  Map<String, dynamic> _buildUpdatePayload(Map<String, dynamic> params) {
    final rawItems = (params['items'] as List?) ?? const [];
    final normalizedItems = rawItems.map((item) {
      final map = item as Map<String, dynamic>;
      return <String, dynamic>{
        'materialCode':
            (map['materialCode'] ?? map['material_code'] ?? '').toString(),
        'poNumber': (map['poNumber'] ?? map['po_number'] ?? '').toString(),
        'challanQty': map['challanQty'] ?? map['challan_qty'] ?? 0,
        'uom': (map['uom'] ?? 'Nos').toString(),
      };
    }).toList();

    // These keys MUST match updateBodySchema on the server. validate()
    // replaces req.body with the Zod-parsed object, so any key the schema does
    // not declare is deleted before the controller sees it. This map used to
    // be snake_case, so challanNo / vendorCode / vendorName never arrived and
    // the service fell back to the stored row — an admin could edit the
    // invoice number, vendor code or vendor name and nothing changed.
    final payload = <String, dynamic>{
      'gateMovement': params['gate_movement'],
      'vendorName': params['vendor_name'],
      'vendorCode': params['vendor_code'],
      'lrNumber': params['lr_number'],
      'driverContactNo': params['driver_contact_no'],
      'vehicleNo': params['vehicle_no'],
      'transporterName': params['transporter_name'],
      // items is min(1) server-side, so an empty list would fail validation
      // outright. Omitting it leaves the stored items untouched, which is the
      // correct PATCH behaviour anyway.
      if (normalizedItems.isNotEmpty) 'items': normalizedItems,
    };

    // challanNo is min(1) server-side — sending '' would fail validation
    // outright, so only include it when there is one.
    final challanNo = (params['challan_no'] ?? '').toString().trim();
    if (challanNo.isNotEmpty) {
      payload['challanNo'] = challanNo;
    }

    // The invoice date lives on the first invoice row and was never sent on
    // an edit at all, so changing it did nothing either. The server wants a
    // plain YYYY-MM-DD date.
    final entries = params['invoice_entries'] as List<dynamic>? ?? const [];
    if (entries.isNotEmpty) {
      final first = entries.first;
      final documentDate = first is Map
          ? (first['documentDate'] ?? '').toString().trim()
          : '';
      // Plain YYYY-MM-DD shape check. Anything else is skipped rather than
      // sent, because the server validates this as a strict date and would
      // reject the whole edit over a half-typed one.
      final looksIsoDate = documentDate.length == 10 &&
          documentDate[4] == '-' &&
          documentDate[7] == '-' &&
          int.tryParse(documentDate.replaceAll('-', '')) != null;
      if (looksIsoDate) {
        payload['documentDate'] = documentDate;
      }
    }

    // noOfLineItems is deliberately NOT sent: no_of_line_items is neither
    // written nor read anywhere in the gate backend, so the server discards
    // it. Wire it up end to end (schema + service write + toPublic) before
    // sending it again, or the field silently does nothing.
    //
    // Omitting a field on PATCH preserves its existing server-side value.
    // The server field is 'remarks'; the singular 'remark' was discarded.
    final remark = _normalizeOptionalString(params['remark']);
    if (remark != null) {
      payload['remarks'] = remark;
    }

    return payload;
  }

  static int? _parseOptionalInt(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }

  static String? _normalizeOptionalString(Object? raw) {
    if (raw == null) return null;
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    return text;
  }
}

final gateEntryFormControllerProvider =
    AsyncNotifierProvider<GateEntryFormController, void>(
  GateEntryFormController.new,
);

/// There was no answer: the entry is on the device and goes to the server from
/// there (waiting_entries_controller.dart).
class EntryKeptOnDevice implements Exception {
  const EntryKeptOnDevice();
}
