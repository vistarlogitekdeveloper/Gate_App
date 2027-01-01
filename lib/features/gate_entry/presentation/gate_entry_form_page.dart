import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'controllers/gate_entry_form_controller.dart';
import 'controllers/waiting_entries_controller.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/config/env.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/network/api_response.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/loading_overlay.dart';
import '../../../core/ui/widgets/logout_action.dart';
import '../data/dto/check_challan_uniqueness_response.dart';
import '../data/gate_entry_repository_impl.dart';
import '../data/waiting_entries_store.dart';
import '../domain/gate_entry_repository.dart';
import '../domain/models/count_sheet.dart';
import '../domain/models/gate_entry.dart';
import '../domain/models/vendor.dart';
import '../../vendor/domain/models/vendor_po_material.dart';
import '../domain/services/e_invoice_qr_parser.dart';
import '../domain/services/gate_pass_pdf_service.dart';
import 'gate_entry_detail_page.dart';
import '../domain/models/scanned_document.dart';
import '../domain/services/on_device_ocr.dart';
import 'widgets/e_invoice_qr_scanner_page.dart';
import 'widgets/scan_review_sheet.dart';
import 'widgets/search_picker_dialog.dart';
import 'widgets/send_photo_dialog.dart';
import 'count_sheet_print.dart';
import '../../approvals/data/approvals_repository.dart';
import '../../approvals/presentation/blocked_material_dialog.dart';
import '../../approvals/presentation/held_dialog.dart';
import '../../vehicle_reports/data/vehicle_report_repository.dart';
import '../../vehicle_reports/domain/vehicle_report.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/widgets/unsaved_changes_guard.dart';

/// Another vendor whose goods came on the same vehicle (one count sheet).
/// Its POs / materials feed the invoice rows that belong to it.
class _ExtraVendor {
  _ExtraVendor(this.code, this.name);

  final String code;
  final String name;
  List<VendorPoMaterial> pos = const [];
  bool loadingPos = true;

  String get label => name.isNotEmpty ? '$name ($code)' : code;
}

class _ChallanFieldState {
  _ChallanFieldState({
    String initialValue = '',
    String initialDocumentDate = '',
    String initialPoNumber = '',
    String initialPartNumber = '',
    String initialQuantity = '',
    String initialUom = 'EA',
  })  : controller = TextEditingController(text: initialValue),
        documentDateController =
            TextEditingController(text: initialDocumentDate),
        poNumberController = TextEditingController(text: initialPoNumber),
        partNumberController = TextEditingController(text: initialPartNumber),
        quantityController = TextEditingController(text: initialQuantity),
        uomController = TextEditingController(text: initialUom),
        focusNode = FocusNode(),
        poFocusNode = FocusNode(),
        partFocusNode = FocusNode();

  final TextEditingController controller;
  final TextEditingController documentDateController;
  final TextEditingController poNumberController;
  final TextEditingController partNumberController;
  final TextEditingController quantityController;
  final TextEditingController uomController;
  final FocusNode focusNode;
  // Losing focus with a PO typed and no vendor yet looks the PO up in the
  // vendor master and fills in its vendor and material.
  final FocusNode poFocusNode;
  final FocusNode partFocusNode;
  final materialKey = GlobalKey<FormFieldState<String>>();

  // Blocked material: what the server said about [materialSeen], and whether
  // the guard chose to send the entry to the admin. Any other text starts over.
  String materialSeen = '';
  bool materialBlocked = false;
  String? blockedDescription;
  bool approvalAsked = false;
  Timer? materialDebounce;

  /// As the server compares it.
  String get materialCode => partNumberController.text.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// The vendor of this invoice when it is not the gate entry's vendor
  /// (section 2); null = that vendor.
  _ExtraVendor? vendor;

  bool isChecking = false;
  // The check under way, for Save to wait on.
  Future<void>? check;
  // The last check did not get through: nothing is known about this number.
  bool checkFailed = false;
  bool? isUnique;
  String? localError;
  String? serverError;
  String? lastCheckedValue;
  // The vendor code the last server check was made for. The duplicate rule is
  // per vendor, so a result is only reusable for the same invoice AND vendor.
  String? lastCheckedVendor;
  String? duplicateGateEntryId;
  String? duplicateGateEntryNo;
  String? duplicateVendorCode;

  bool get hasDuplicateEntryLink =>
      (duplicateGateEntryId ?? '').trim().isNotEmpty;

  bool get hasDuplicateWarning =>
      hasDuplicateEntryLink || (duplicateGateEntryNo ?? '').trim().isNotEmpty;

  String? get duplicateWarningText {
    if (!hasDuplicateWarning) return null;
    final vendor = duplicateVendorCode?.trim() ?? '';
    return 'Invoice already exists '
        '${vendor.isNotEmpty ? 'for vendor $vendor ' : ''}in this financial year '
        '(Entry: ${duplicateGateEntryNo?.trim().isNotEmpty == true ? duplicateGateEntryNo!.trim() : '-'})';
  }

  /// A duplicate invoice is a hard stop, not a hint.
  ///
  /// This used to return null whenever a duplicate was found, so the red
  /// warning under the field was purely decorative — the guard could still
  /// save, and the server then let it through too. One invoice number may be
  /// entered once per vendor per financial year (a different vendor may reuse
  /// it), so it now blocks both the field validator and
  /// _checkAllChallansBeforeSubmit.
  ///
  /// The text stays short because the row underneath already spells out the
  /// financial year and links to the entry that owns the number.
  String? get blockingErrorText =>
      localError ??
      (hasDuplicateWarning ? 'Duplicate invoice — not allowed' : serverError);

  void clearRemoteState() {
    isUnique = null;
    checkFailed = false;
    serverError = null;
    lastCheckedValue = null;
    lastCheckedVendor = null;
    duplicateGateEntryId = null;
    duplicateGateEntryNo = null;
    duplicateVendorCode = null;
  }

  void dispose() {
    materialDebounce?.cancel();
    controller.dispose();
    documentDateController.dispose();
    poNumberController.dispose();
    partNumberController.dispose();
    quantityController.dispose();
    uomController.dispose();
    focusNode.dispose();
    poFocusNode.dispose();
    partFocusNode.dispose();
  }
}

class GateEntryFormPage extends ConsumerStatefulWidget {
  const GateEntryFormPage(
      {super.key,
      this.initialEntry,
      this.appendTo,
      this.fromReport,
      this.refused});

  final GateEntry? initialEntry;

  /// "Add Invoice" on a count sheet: the new invoices go on that count sheet
  /// (no new number), with the vehicle's details filled in.
  final CountSheetAppendTarget? appendTo;

  /// Opened from the At Gate list: the driver's details fill the form, and
  /// saving takes the vehicle off the list.
  final VehicleReport? fromReport;

  /// An entry kept on this device that the server refused: everything typed is
  /// there again, to be corrected and saved.
  final WaitingEntry? refused;

  @override
  ConsumerState<GateEntryFormPage> createState() => _GateEntryFormPageState();
}

class _GateEntryFormPageState extends ConsumerState<GateEntryFormPage> {
  final _formKey = GlobalKey<FormState>();

  /// Something was typed, picked or scanned: leaving asks first.
  bool _touched = false;

  /// This entry's own id, however often it is sent.
  late final String _saveId = widget.refused?.id ?? newSaveId();

  /// The count sheet the invoices are added to ("Add Invoice").
  String? get _appendToSheet =>
      widget.appendTo?.countSheetNo ?? widget.refused?.request.appendToCountSheet;

  final List<_ChallanFieldState> _challanFields = [];
  final _vendorCodeCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _lrNumberCtrl = TextEditingController();
  final _driverContactCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();
  final _materialCtrl = TextEditingController();
  final _poCtrl = TextEditingController();
  final _transporterCtrl = TextEditingController();
  final _quantityCtrl = TextEditingController();
  final _noOfLineItemsCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();

  GateMovement _gateDirection = GateMovement.inMovement;
  String _materialCode = 'Parts';
  PlatformFile? _attachmentFile;

  // Vendor lookup states
  bool _isVendorFound = false;
  bool _isVendorNameReadOnly = false;
  bool _isLoadingVendorSuggestions = false;
  String? _lastLookedUpVendorCode;
  bool _isSelectingVendor = false;
  final List<Vendor> _vendorSuggestions = [];
  Timer? _vendorSuggestionDebounce;
  late final FocusNode _vendorCodeFocusNode;
  late final FocusNode _vendorNameFocusNode;
  Timer? _vendorCodeDebounce;

  // The selected vendor's purchase orders and the material on each, from the
  // vendor master (migration 225). The PO and part fields offer only these;
  // choosing a PO fills its material, and a PO chosen before the vendor fills
  // the vendor too. Empty when the vendor has none in the master.
  List<VendorPoMaterial> _vendorPos = const [];
  // Normalised code (_codeKey) the list above belongs to; null = not loaded.
  String? _vendorPosFor;
  bool _loadingVendorPos = false;
  // Bumped on every load and reset, so a slow answer for a vendor that is no
  // longer selected is dropped.
  int _vendorPosSeq = 0;

  // Other vendors on the same vehicle; each invoice row picks its vendor.
  final List<_ExtraVendor> _extraVendors = [];

  // Challan uniqueness states
  /// Admin-only override for when the vehicle actually arrived. Null means
  /// "now", which is what every normal entry sends.
  DateTime? _backdatedAt;

  // The count sheet number of this save, reserved when the form opens so the
  // guard can write it on the paper sheet. Every invoice saved from this form
  // gets it. Null while loading, or if it could not be reserved -- the server
  // then numbers the save itself and the success message says which.
  ReservedCountSheet? _countSheet;
  bool _reservingCountSheet = false;
  // An entry kept on this device goes on with the number.
  late bool _sheetKept = widget.refused != null;
  // Kept from initState: ref cannot be used in dispose, where an unsaved
  // form gives its number back.
  late final GateEntryRepository _countSheetRepo;

  // The vehicle's report from outside the gate (QR form), when there is one:
  // picked from the At Gate list, or found as the vehicle number is typed.
  VehicleReport? _vehicleReport;
  Timer? _vehicleMatchDebounce;
  int _vehicleMatchSeq = 0;

  bool _allowAlphaNumericChallan = false;
  bool _isScanning = false;
  Timer? _challanOnChangedDebounce;

  List<TextInputFormatter> get _challanInputFormatters {
    if (_allowAlphaNumericChallan) {
      return [
        FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9/-]')),
      ];
    }
    return [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9/-]')),
    ];
  }

  @override
  void initState() {
    super.initState();
    _countSheetRepo = ref.read(gateEntryRepositoryProvider);
    _vendorCodeFocusNode = FocusNode()
      ..addListener(() {
        if (_vendorCodeFocusNode.hasFocus) return;
        Future.delayed(const Duration(milliseconds: 150), () {
          if (mounted &&
              !_isSelectingVendor &&
              !_vendorNameFocusNode.hasFocus &&
              _vendorSuggestions.isNotEmpty) {
            setState(() => _vendorSuggestions.clear());
          }
        });
        // A code typed by hand that matched no vendor may still have POs.
        final code = _vendorCodeCtrl.text.trim();
        if (code.isNotEmpty && !_isVendorFound) _loadVendorPos(code);
      });
    _vendorNameFocusNode = FocusNode()
      ..addListener(() {
        if (!_vendorNameFocusNode.hasFocus && _vendorSuggestions.isNotEmpty) {
          // Delay clearing suggestions to allow the onTap gesture to complete
          Future.delayed(const Duration(milliseconds: 150), () {
            if (mounted && !_isSelectingVendor) {
              setState(() => _vendorSuggestions.clear());
            }
          });
        }
      });

    if (widget.initialEntry != null) {
      final entry = widget.initialEntry!;
      _addChallanField(initialValue: entry.challanNo);
      _challanFields.first.documentDateController.text = entry.documentDate ?? '';
      _allowAlphaNumericChallan =
          !RegExp(r'^\d+$').hasMatch(entry.challanNo.trim());
      _vendorCodeCtrl.text = entry.vendorCode;
      _vendorCtrl.text = entry.vendorName;
      _lrNumberCtrl.text = entry.lrNumber;
      _driverContactCtrl.text = entry.driverContactNo;
      _vehicleCtrl.text = entry.vehicleNo;
      _transporterName();
      _gateDirection = entry.gateMovement;

      if (entry.items.isNotEmpty) {
        final first = entry.items.first;
        _poCtrl.text = first.poNumber;
        _materialCode =
            first.materialCode.isNotEmpty ? first.materialCode : 'Parts';
        _quantityCtrl.text = first.challanQty.toString();
        _challanFields.first.poNumberController.text = first.poNumber;
        _challanFields.first.partNumberController.text = first.materialCode;
        _challanFields.first.quantityController.text = _shownQty(first.challanQty);
        _challanFields.first.uomController.text =
            first.uom.isNotEmpty ? first.uom : 'EA';
        // Every further item line of this invoice, so saving keeps them (the
        // save replaces the invoice's lines with the rows shown here).
        for (final item in entry.items.skip(1)) {
          _addChallanField(
            initialPoNumber: item.poNumber,
            initialPartNumber: item.materialCode,
            initialQuantity: _shownQty(item.challanQty),
            initialUom: item.uom.isNotEmpty ? item.uom : 'EA',
          );
        }
      }
      _materialCtrl.text = _materialCode;

      if (entry.noOfLineItems != null) {
        _noOfLineItemsCtrl.text = entry.noOfLineItems.toString();
      }
      if (entry.remark != null) {
        _remarkCtrl.text = entry.remark!;
      }

      _isVendorFound = true;
      _isVendorNameReadOnly = true;
      _lastLookedUpVendorCode = entry.vendorCode;
      if (entry.vendorCode.trim().isNotEmpty) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _loadVendorPos(entry.vendorCode));
      }
    } else if (widget.refused != null) {
      _fillFromRefused(widget.refused!);
    } else {
      _materialCtrl.text = _materialCode;
      _addChallanField();
      final report = widget.fromReport;
      if (report != null) {
        _vehicleReport = report;
        _vehicleCtrl.text = report.vehicleNo.length > 10
            ? report.vehicleNo.substring(0, 10)
            : report.vehicleNo;
        _driverContactCtrl.text = report.driverContactNo;
        _fillVendorFromReport(report);
      }
      final target = widget.appendTo;
      if (target != null) {
        _vehicleCtrl.text = target.vehicleNo;
        _transporterCtrl.text = target.transporterName;
        _lrNumberCtrl.text = target.lrNumber;
        _driverContactCtrl.text = target.driverContactNo;
        _gateDirection = target.inward
            ? GateMovement.inMovement
            : GateMovement.outMovement;
        if (target.vendorCode.isNotEmpty || target.vendorName.isNotEmpty) {
          _vendorCodeCtrl.text = target.vendorCode;
          _vendorCtrl.text = target.vendorName;
          _isVendorFound = target.vendorName.isNotEmpty;
          _isVendorNameReadOnly = target.vendorName.isNotEmpty;
          _lastLookedUpVendorCode = target.vendorCode;
          if (target.vendorCode.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback(
                (_) => _loadVendorPos(target.vendorCode));
          }
        }
      }
    }

    _vendorCodeCtrl.addListener(_onVendorCodeChangedForValidation);
    // A new vehicle takes a count sheet number; adding to one does not.
    if (widget.initialEntry == null && _appendToSheet == null && _countSheet == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reserveCountSheet());
    }
  }

  void _fillFromRefused(WaitingEntry kept) {
    final r = kept.request;
    _gateDirection = r.gateMovement == 'in' ? GateMovement.inMovement : GateMovement.outMovement;
    _materialCtrl.text = _materialCode;
    _vendorCodeCtrl.text = r.vendorCode;
    _vendorCtrl.text = r.vendorName;
    _isVendorFound = r.vendorCode.isNotEmpty && r.vendorName.isNotEmpty;
    _isVendorNameReadOnly = _isVendorFound;
    _lastLookedUpVendorCode = r.vendorCode;
    _lrNumberCtrl.text = r.lrNumber;
    _driverContactCtrl.text = r.driverContactNo;
    _vehicleCtrl.text = r.vehicleNo;
    _transporterCtrl.text = r.transporterName;
    _noOfLineItemsCtrl.text = r.noOfLineItems?.toString() ?? '';
    _remarkCtrl.text = r.remark ?? '';
    _backdatedAt = DateTime.tryParse(r.gateTimestamp ?? '')?.toLocal();
    _allowAlphaNumericChallan = r.invoiceEntries.any((i) => RegExp('[a-zA-Z]').hasMatch(i.challanNo));
    for (final i in r.invoiceEntries) {
      _addChallanField(
        initialValue: i.challanNo,
        initialDocumentDate: i.documentDate,
        initialPoNumber: i.poNumber,
        initialPartNumber: i.partNumber,
        initialQuantity: _shownQty(i.quantity),
        initialUom: i.uom,
      );
      if (i.vendorCode.isEmpty) continue;
      var vendor = _extraVendors.where((v) => v.code == i.vendorCode).firstOrNull;
      if (vendor == null) {
        vendor = _ExtraVendor(i.vendorCode, i.vendorName)..loadingPos = false;
        _extraVendors.add(vendor);
      }
      _challanFields.last.vendor = vendor;
    }
    final sheetId = r.countSheetId, sheetNo = kept.sheetNo;
    if (sheetId != null && sheetNo != null) {
      _countSheet = ReservedCountSheet(id: sheetId, countSheetNo: sheetNo);
    }
    final photo = kept.photoName;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (r.vendorCode.isNotEmpty) _loadVendorPos(r.vendorCode);
      // So that the invoice the server refused is marked, with its reason.
      _revalidateAllChallans();
      if (photo == null) return;
      final bytes = await ref.read(waitingEntriesStoreProvider).photo(kept.id);
      if (bytes == null || !mounted) return;
      setState(() => _attachmentFile =
          PlatformFile(name: photo, size: bytes.length, bytes: Uint8List.fromList(bytes)));
    });
  }

  /// The driver's vendor, when he gave one: as if picked in the form.
  void _fillVendorFromReport(VehicleReport report) {
    final code = report.vendorCode ?? '';
    final name = report.vendorName ?? '';
    if (code.isEmpty && name.isEmpty) return;
    _vendorCodeCtrl.text = code;
    _vendorCtrl.text = name;
    if (code.isNotEmpty && name.isNotEmpty) {
      _isVendorFound = true;
      _isVendorNameReadOnly = true;
      _lastLookedUpVendorCode = code;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _loadVendorPos(code));
    }
  }

  /// Vehicle number typed: is that vehicle waiting outside the gate?
  void _onVehicleTyped(String value) {
    if (widget.initialEntry != null || _appendToSheet != null) return;
    _vehicleMatchDebounce?.cancel();
    final vehicle = value.trim();
    if (vehicle.length < 6) {
      if (_vehicleReport != null && widget.fromReport == null) {
        setState(() => _vehicleReport = null);
      }
      return;
    }
    _vehicleMatchDebounce = Timer(const Duration(milliseconds: 500), () async {
      final seq = ++_vehicleMatchSeq;
      final found = await ref.read(vehicleReportRepositoryProvider).match(vehicle);
      if (!mounted || seq != _vehicleMatchSeq) return;
      if (found?.id == _vehicleReport?.id) return;
      setState(() => _vehicleReport = found);
    });
  }

  /// The driver's mobile and vendor, where the form has none yet.
  void _useDriverDetails(VehicleReport r) {
    setState(() {
      if (_driverContactCtrl.text.trim().isEmpty) {
        _driverContactCtrl.text = r.driverContactNo;
      }
      if (_vendorCodeCtrl.text.trim().isEmpty && _vendorCtrl.text.trim().isEmpty) {
        _fillVendorFromReport(r);
      }
    });
  }

  /// "Reported at the gate at 10:42 AM · waiting 1h 05m".
  Widget _buildVehicleReportBanner() {
    final r = _vehicleReport;
    if (r == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    const green = Color(0xFF2E7D32);
    final at = r.reportedAt;
    final when = at == null
        ? ''
        : '${AppDates.time.format(at)}'
            '${DateUtils.isSameDay(at, DateTime.now()) ? '' : ', ${AppDates.day.format(at)}'}';
    final needsFill = _driverContactCtrl.text.trim().isEmpty ||
        (_vendorCtrl.text.trim().isEmpty && (r.vendorName ?? '').isNotEmpty);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: green.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.schedule_outlined, color: green),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.vehicleNo} reported at the gate${when.isEmpty ? '' : ' at $when'}',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700, color: green),
                ),
                Text(
                  [
                    'Waiting ${r.waitedLabel}',
                    if ((r.driverName ?? '').isNotEmpty) 'Driver ${r.driverName}',
                    r.driverContactNo,
                    if ((r.vendorName ?? '').isNotEmpty) r.vendorName!,
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 2),
                Text(
                  'Saving this entry takes it off the At Gate list.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (needsFill)
            TextButton(
              onPressed: () => _useDriverDetails(r),
              child: const Text("Use driver's details"),
            ),
        ],
      ),
    );
  }

  Future<void> _reserveCountSheet() async {
    if (!mounted || _reservingCountSheet) return;
    setState(() => _reservingCountSheet = true);
    final sheet =
        await ref.read(gateEntryRepositoryProvider).reserveCountSheet();
    if (!mounted) return;
    // The number of an entry that is not sent yet: the server does not know that
    // it is written on that vehicle's paper.
    final taken = sheet != null && ref.read(waitingEntriesProvider.notifier).holdsSheet(sheet.id);
    setState(() {
      _reservingCountSheet = false;
      _countSheet = (taken ? null : sheet) ?? _countSheet;
    });
  }

  /// The count sheet number, at the top of the form. Creating: the number
  /// reserved for this save. Editing: the number the entry was saved on.
  Widget _buildCountSheetBanner() {
    final theme = Theme.of(context);
    final isEdit = widget.initialEntry != null;
    final appending = _appendToSheet != null;
    final number = isEdit
        ? widget.initialEntry!.countSheetNo
        : _appendToSheet ?? _countSheet?.countSheetNo;
    // Going to the admin: the number shown so far is not this vehicle's.
    final onApproval = !isEdit &&
        !appending &&
        _asksApproval &&
        ref.watch(approvalStatusProvider.select((s) => s.numberOnApproval));
    if (isEdit && (number == null || number.isEmpty)) {
      return const SizedBox.shrink();
    }
    final accent = theme.colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.fact_check_outlined, color: accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'COUNT SHEET NO.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                if (onApproval)
                  Text(
                    'Given when the admin approves',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: accent),
                  )
                else if (number != null && number.isNotEmpty)
                  SelectableText(
                    number,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: accent,
                      letterSpacing: 1.5,
                    ),
                  )
                else if (_reservingCountSheet)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  Text(
                    'Assigned when you save',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                if (!isEdit)
                  Text(
                    onApproval
                        ? (number == null
                            ? 'This vehicle has no count sheet number yet.'
                            : 'Do not use $number for this vehicle.')
                        : appending
                        ? 'Adding invoices to this vehicle\'s count sheet.'
                        : 'All invoices of this vehicle are saved on this count sheet.',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (!isEdit && !appending && _countSheet == null && !_reservingCountSheet)
            TextButton.icon(
              onPressed: _reserveCountSheet,
              icon: const Icon(Icons.refresh, size: 20),
              label: const Text('Retry'),
            ),
        ],
      ),
    );
  }

  void _onVendorCodeChangedForValidation() {
    final code = _vendorCodeCtrl.text.trim();
    // Only re-validate if the code has actually changed meaningfully
    if (code != _lastValidatedVendorCode) {
      _lastValidatedVendorCode = code;
      _revalidateAllChallans();
    }
  }

  String? _lastValidatedVendorCode;

  void _revalidateAllChallans() {
    // Re-check all non-empty challans with the new vendor context
    for (int i = 0; i < _challanFields.length; i++) {
      if (_challanFields[i].controller.text.trim().isNotEmpty) {
        _checkSingleChallan(i);
      }
    }
  }

  void _addChallanField({
    String initialValue = '',
    String initialDocumentDate = '',
    String initialPoNumber = '',
    String initialPartNumber = '',
    String initialQuantity = '',
    String initialUom = 'EA',
  }) {
    final field = _ChallanFieldState(
      initialValue: initialValue,
      initialDocumentDate: initialDocumentDate,
      initialPoNumber: initialPoNumber,
      initialPartNumber: initialPartNumber,
      initialQuantity: initialQuantity,
      initialUom: initialUom,
    );
    field.focusNode.addListener(() {
      if (!field.focusNode.hasFocus) {
        final index = _challanFields.indexOf(field);
        if (index != -1) {
          _checkSingleChallan(index);
        }
      }
    });
    field.poFocusNode.addListener(() {
      if (!field.poFocusNode.hasFocus) _resolveTypedPo(field);
    });
    // Typed, picked from the list, filled in from the PO or scanned.
    field.partNumberController.addListener(() => _onMaterialText(field));
    _challanFields.add(field);
  }

  void _removeChallanField(int index) {
    if (_challanFields.length == 1) {
      _challanFields.first.controller.clear();
      _challanFields.first.documentDateController.clear();
      _challanFields.first.poNumberController.clear();
      _challanFields.first.partNumberController.clear();
      _challanFields.first.quantityController.clear();
      _challanFields.first.uomController.text = 'EA';
      _challanFields.first.clearRemoteState();
      _refreshLocalDuplicateErrors();
      setState(() {});
      return;
    }
    final field = _challanFields.removeAt(index);
    field.dispose();
    _refreshLocalDuplicateErrors();
    setState(() {});
  }

  /// Blocked materials are a hard stop on a new entry for whoever may not
  /// approve them. The server refuses one too, should this check not get through.
  bool get _stopsBlockedMaterials {
    if (widget.initialEntry != null) return false;
    final s = ref.read(approvalStatusProvider);
    return !s.canDecide && (s.enabled || !s.known);
  }

  /// Watched, so the label is right once the server has answered. Editing a
  /// saved entry does not ask for it.
  bool get _materialRequired =>
      widget.initialEntry == null && ref.watch(approvalStatusProvider.select((s) => s.materialRequired));

  /// Some row has a blocked material the guard is sending to the admin.
  bool get _asksApproval => _challanFields.any((f) => f.materialBlocked && f.approvalAsked);

  void _onMaterialText(_ChallanFieldState f) {
    final code = f.materialCode;
    if (code == f.materialSeen) return;
    f.materialSeen = code;
    // "Enter the material number" is about the text before.
    f.materialKey.currentState?.clearError();
    f.materialBlocked = false;
    f.approvalAsked = false;
    f.materialDebounce?.cancel();
    if (code.isEmpty || !_stopsBlockedMaterials) return;
    f.materialDebounce = Timer(const Duration(milliseconds: 600), () async {
      await _checkMaterials([f]);
      if (!mounted || !_challanFields.contains(f) || !f.materialBlocked || f.approvalAsked) return;
      // Something else is open on top: the field is red, and Save asks again.
      if (ModalRoute.of(context)?.isCurrent == false) return;
      await _askBlocked(f);
    });
  }

  Future<void> _checkMaterials(List<_ChallanFieldState> rows) async {
    final asked = {for (final f in rows) f: f.materialCode};
    final Map<String, String?> hits;
    try {
      hits = await ref
          .read(approvalsRepositoryProvider)
          .checkMaterials(asked.values.toSet())
          .timeout(_checkWait);
    } catch (_) {
      return; // The server checks again when the entry is saved.
    }
    if (!mounted) return;
    setState(() {
      for (final f in rows) {
        // Removed or typed on meanwhile: this answer is not about it.
        if (!_challanFields.contains(f) || f.materialCode != asked[f]) continue;
        f.materialBlocked = hits.containsKey(asked[f]);
        f.blockedDescription = hits[asked[f]];
        if (!f.materialBlocked) f.approvalAsked = false;
      }
    });
  }

  bool _blockedDialogOpen = false;

  /// Other invoices are on this entry, so it can go on without this one.
  bool _hasOtherInvoices(_ChallanFieldState f) =>
      _challanFields.any((o) => !identical(o, f) && _isInvoiceRowTouched(o));

  /// Asks what to do about the blocked material of [f], and does it.
  Future<BlockedChoice> _askBlocked(_ChallanFieldState f) async {
    if (_blockedDialogOpen) return BlockedChoice.change;
    _blockedDialogOpen = true;
    FocusManager.instance.primaryFocus?.unfocus();
    final no = f.controller.text.trim();
    final place = '${_challanFields.indexOf(f) + 1} of ${_challanFields.length}';
    final choice = await askAboutBlocked(
      context,
      code: f.materialCode,
      description: f.blockedDescription,
      invoice: !_hasOtherInvoices(f) ? null : (no.isEmpty ? 'Invoice $place' : 'Invoice $no ($place)'),
    );
    _blockedDialogOpen = false;
    if (!mounted || !_challanFields.contains(f)) return BlockedChoice.change;
    switch (choice) {
      case BlockedChoice.removeInvoice:
        _removeChallanField(_challanFields.indexOf(f));
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(no.isEmpty ? 'Invoice removed.' : 'Invoice $no removed.')));
      case BlockedChoice.approval:
        setState(() => f.approvalAsked = true);
      case BlockedChoice.change:
        setState(() => f.approvalAsked = false);
        f.partFocusNode.requestFocus();
        f.partNumberController.selection =
            TextSelection(baseOffset: 0, extentOffset: f.partNumberController.text.length);
    }
    return choice;
  }

  bool _clearingBlocked = false;

  /// Before saving: every blocked material is changed, taken off with its
  /// invoice, or goes to the admin. After taking one off the guard saves again,
  /// having seen what is left.
  Future<bool> _blockedMaterialsCleared() async {
    if (!_stopsBlockedMaterials) return true;
    if (_clearingBlocked) return false;
    final rows = _challanFields.where((f) => f.materialCode.isNotEmpty).toList();
    if (rows.isEmpty) return true;
    _clearingBlocked = true;
    try {
      for (final f in rows) {
        f.materialDebounce?.cancel();
      }
      await _checkMaterials(rows);
      if (!mounted) return false;
      var removed = false;
      for (final f in rows) {
        if (!f.materialBlocked || f.approvalAsked) continue;
        final choice = await _askBlocked(f);
        if (!mounted || choice == BlockedChoice.change) return false;
        if (choice == BlockedChoice.removeInvoice) removed = true;
      }
      return !removed;
    } finally {
      _clearingBlocked = false;
    }
  }

  List<String> _currentChallanNos() {
    return _challanFields
        .map((f) => f.controller.text.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  void _onChallanFieldChanged(int index, String value) {
    if (index < 0 || index >= _challanFields.length) return;
    final field = _challanFields[index];

    // Most edits don't change anything the form needs to repaint immediately
    // (the TextField paints its own text). Only clear the remote-check state
    // once, on the first edit since the last validation, and debounce the
    // cross-field duplicate scan so we don't rebuild the whole form per keystroke.
    final hadRemoteState = field.isUnique != null ||
        field.serverError != null ||
        field.checkFailed ||
        field.lastCheckedValue != null ||
        field.duplicateGateEntryId != null ||
        field.duplicateGateEntryNo != null;
    if (hadRemoteState) {
      field.clearRemoteState();
    }

    _challanOnChangedDebounce?.cancel();
    _challanOnChangedDebounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      _refreshLocalDuplicateErrors();
      setState(() {});
    });
  }

  bool _refreshLocalDuplicateErrors() {
    // One invoice number may appear once per vendor.
    String key(_ChallanFieldState f) =>
        '${_codeKey(_rowVendorCode(f))}|${f.controller.text.trim()}';
    final counts = <String, int>{};
    for (final f in _challanFields) {
      final text = f.controller.text.trim();
      if (text.isEmpty) continue;
      counts[key(f)] = (counts[key(f)] ?? 0) + 1;
    }

    // Saved already, only not sent yet: the server does not know of it.
    final waiting = widget.initialEntry != null
        ? const <String>{}
        : {
            for (final e in ref.read(waitingEntriesProvider).mine)
              if (e.isWaiting && e.id != _saveId)
                for (final i in e.request.invoiceEntries)
                  '${_codeKey(i.vendorCode.isEmpty ? e.request.vendorCode : i.vendorCode)}|${i.challanNo}',
          };

    var hasErrors = false;
    for (final f in _challanFields) {
      final text = f.controller.text.trim();
      if (text.isNotEmpty && waiting.contains(key(f))) {
        f.localError = 'Saved already. It is waiting to be sent.';
        hasErrors = true;
      } else if (text.isNotEmpty && (counts[key(f)] ?? 0) > 1) {
        f.localError = 'Duplicate challan in this entry';
        hasErrors = true;
      } else {
        f.localError = null;
      }
    }
    return hasErrors;
  }

  /// India-style financial year (April 1 → March 31) for [when], formatted
  /// as "YYYY-YYYY" — e.g. 2025-01-15 → "2024-2025", 2025-05-15 → "2025-2026".
  /// Passed to the backend so the challan uniqueness check is scoped to the
  /// current FY rather than a per-vendor or all-time window.
  String _currentFinancialYear(DateTime when) {
    final startYear = when.month >= 4 ? when.year : when.year - 1;
    return '$startYear-${startYear + 1}';
  }

  bool _isCurrentEntryDuplicate({
    String? duplicateGateEntryId,
    String? duplicateGateEntryNo,
  }) {
    final editingEntry = widget.initialEntry;
    if (editingEntry == null) return false;

    final currentId = editingEntry.id.trim().toLowerCase();
    final currentNo = (editingEntry.gateEntryNo ?? '').trim().toLowerCase();
    final duplicateId = (duplicateGateEntryId ?? '').trim().toLowerCase();
    final duplicateNo = (duplicateGateEntryNo ?? '').trim().toLowerCase();

    if (duplicateId.isNotEmpty &&
        currentId.isNotEmpty &&
        duplicateId == currentId) {
      return true;
    }
    if (duplicateNo.isNotEmpty &&
        currentNo.isNotEmpty &&
        duplicateNo == currentNo) {
      return true;
    }
    return false;
  }

  Future<void> _checkSingleChallan(int index) async {
    if (index < 0 || index >= _challanFields.length) return;
    final field = _challanFields[index];
    final challanNo = field.controller.text.trim();

    _refreshLocalDuplicateErrors();
    if (field.localError != null) {
      setState(() {});
      return;
    }

    if (challanNo.isEmpty) {
      field.clearRemoteState();
      setState(() {});
      return;
    }

    // The duplicate rule is per vendor, so a result for this invoice under a
    // different vendor code says nothing about this one: check again.
    final vendorCode = _rowVendorCode(field);
    if (field.isChecking) return field.check;
    if (field.lastCheckedValue == challanNo &&
        field.lastCheckedVendor == vendorCode) {
      return;
    }

    final formatOk = _allowAlphaNumericChallan
        ? RegExp(r'^[a-zA-Z0-9/-]+$').hasMatch(challanNo)
        : RegExp(r'^[0-9/-]+$').hasMatch(challanNo);
    if (!formatOk) return;

    await (field.check = _askServer(field, index, challanNo, vendorCode));
  }

  Future<void> _askServer(_ChallanFieldState field, int index, String challanNo,
      String vendorCode) async {
    setState(() {
      field.isChecking = true;
      field.checkFailed = false;
      field.serverError = null;
      field.isUnique = null;
    });

    ChallanUniquenessData? answer;
    try {
      // One invoice number per vendor per financial year (April-March): the
      // backend refuses it only for the same vendor, or when either side has
      // no vendor code. So the vendor code must be sent with every check.
      final result =
          await ref.read(gateEntryRepositoryProvider).checkChallanUniqueness(
                challanNo,
                vendorCode: vendorCode.isNotEmpty ? vendorCode : null,
                financialYear: _currentFinancialYear(DateTime.now()),
              );
      answer = result.data?.data;
    } catch (_) {
      // No answer, as below.
    }
    if (!mounted) return;

    // The vendor (or the invoice) changed while this check was in flight —
    // the re-check that change asked for was skipped as "already checking",
    // so this result is stale. Drop it and check the current values.
    if (_rowVendorCode(field) != vendorCode ||
        field.controller.text.trim() != challanNo) {
      field.isChecking = false;
      field.lastCheckedValue = null;
      // Awaited, so _checkAllChallansBeforeSubmit sees the fresh answer.
      if (index < _challanFields.length &&
          identical(_challanFields[index], field)) {
        await _checkSingleChallan(index);
      }
      return;
    }

    setState(() {
      field.isChecking = false;
      if (answer == null) {
        // The line, not the number: nothing is known, so nothing is held
        // against it. Save asks again, and the server refuses a duplicate.
        field.checkFailed = true;
        return;
      }
      field.lastCheckedValue = challanNo;
      field.lastCheckedVendor = vendorCode;
      field.duplicateVendorCode = answer.existingVendorCode;
      field.isUnique = answer.isUnique ||
          _isCurrentEntryDuplicate(
            duplicateGateEntryId: answer.existingGateEntryId,
            duplicateGateEntryNo: answer.existingGateEntryNo,
          );
      if (field.isUnique == true) {
        field.serverError = null;
        field.duplicateGateEntryId = null;
        field.duplicateGateEntryNo = null;
      } else {
        // The ids first: duplicateWarningText is built from them.
        field.duplicateGateEntryId = answer.existingGateEntryId;
        field.duplicateGateEntryNo = answer.existingGateEntryNo;
        field.serverError = field.duplicateWarningText ??
            'Invoice already exists in this financial year '
                '(Entry: ${answer.existingGateEntryNo ?? '-'})';
      }
    });
  }

  /// How long Save waits for a check on a bad line.
  static const _checkWait = Duration(seconds: 5);

  Future<bool> _checkAllChallansBeforeSubmit() async {
    final hasLocalDuplicates = _refreshLocalDuplicateErrors();
    setState(() {});
    if (hasLocalDuplicates) return false;

    await Future.wait([
      for (var i = 0; i < _challanFields.length; i++)
        if (_challanFields[i].controller.text.trim().isNotEmpty)
          _checkSingleChallan(i),
    ]).timeout(_checkWait, onTimeout: () => const []);

    return !_challanFields.any((f) {
      final hasText = f.controller.text.trim().isNotEmpty;
      return hasText && f.blockingErrorText != null;
    });
  }

  void _transporterName() {
    final entry = widget.initialEntry;
    final name = entry?.transporterName;
    if (name != null) {
      _transporterCtrl.text = name;
    }
  }

  @override
  void dispose() {
    // Leaving Create Gate Entry: an unused count sheet number goes to the
    // next form opened (the server ignores this once the number is saved).
    // Not one that a waiting or refused entry carries.
    final sheet = _countSheet;
    if (widget.initialEntry == null && sheet != null && !_sheetKept) {
      _countSheetRepo.giveBackCountSheet(sheet.id);
    }
    // The recogniser holds a native model; these phones do not have memory
    // to spare for a screen nobody is on.
    OnDeviceOcr.dispose();
    for (final field in _challanFields) {
      field.dispose();
    }
    _vendorCodeFocusNode.dispose();
    _vendorNameFocusNode.dispose();
    _vendorSuggestionDebounce?.cancel();
    _vendorCodeDebounce?.cancel();
    _challanOnChangedDebounce?.cancel();
    _vendorCtrl.dispose();
    _vendorCodeCtrl.dispose();
    _lrNumberCtrl.dispose();
    _driverContactCtrl.dispose();
    _vehicleMatchDebounce?.cancel();
    _vehicleCtrl.dispose();
    _materialCtrl.dispose();
    _poCtrl.dispose();
    _transporterCtrl.dispose();
    _quantityCtrl.dispose();
    _noOfLineItemsCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  void _resetVendorLookupState({bool clearVendorName = false}) {
    setState(() {
      _isVendorFound = false;
      _isVendorNameReadOnly = false;
      _isLoadingVendorSuggestions = false;
      _lastLookedUpVendorCode = null;
      _vendorSuggestions.clear();
      if (clearVendorName) {
        _vendorCtrl.clear();
      }
      _vendorPos = const [];
      _vendorPosFor = null;
      _loadingVendorPos = false;
      _vendorPosSeq++;
    });
  }

  /// "Change vendor": clears both the name and the code.
  void _clearVendor() {
    _vendorCodeDebounce?.cancel();
    _vendorCodeCtrl.clear();
    _resetVendorLookupState(clearVendorName: true);
    _vendorNameFocusNode.requestFocus();
  }

  /// The vendor code was typed. Once it is a vendor's full code the name is
  /// filled in; otherwise matching vendors are offered below the fields.
  void _onVendorCodeChanged(String value) {
    final code = value.trim();
    if (_isVendorFound && code == _lastLookedUpVendorCode) return;
    // The name and the PO list belong to the vendor that was found, which
    // this code no longer is.
    if (_isVendorFound || _isVendorNameReadOnly) {
      _resetVendorLookupState(clearVendorName: true);
    }
    _vendorCodeDebounce?.cancel();
    if (code.length < 2) {
      if (_vendorSuggestions.isNotEmpty) {
        setState(() => _vendorSuggestions.clear());
      }
      return;
    }
    _vendorCodeDebounce = Timer(const Duration(milliseconds: 400), () {
      _fetchVendorSuggestions(code, byCode: true);
    });
  }

  void _selectVendor(Vendor vendor) {
    setState(() {
      _vendorCtrl.text = vendor.vendorName;
      if (_vendorCodeCtrl.text != vendor.vendorCode) {
        _vendorCodeCtrl.value = TextEditingValue(
          text: vendor.vendorCode,
          selection: TextSelection.collapsed(offset: vendor.vendorCode.length),
        );
      }
      _lastLookedUpVendorCode = vendor.vendorCode;
      _isVendorFound = true;
      _isVendorNameReadOnly = true;
      _vendorSuggestions.clear();
      _isLoadingVendorSuggestions = false;
    });
    _loadVendorPos(vendor.vendorCode, clearMismatched: true);
  }

  // ── Vendor master POs / materials (migration 225) ─────────────────────────

  /// Vendor codes compare as the server does: trimmed, without leading zeros,
  /// ignoring case.
  static String _codeKey(String code) =>
      code.trim().replaceFirst(RegExp(r'^0+'), '').toUpperCase();

  static bool _same(String? a, String? b) =>
      (a ?? '').trim().toUpperCase() == (b ?? '').trim().toUpperCase();

  bool get _vendorChosen => _vendorCodeCtrl.text.trim().isNotEmpty;

  // The vendor of an invoice row: its own (another vendor on the vehicle),
  // else the gate entry's vendor from section 2.
  String _rowVendorCode(_ChallanFieldState f) =>
      f.vendor?.code ?? _vendorCodeCtrl.text.trim();
  String _rowVendorName(_ChallanFieldState f) =>
      f.vendor?.name ?? _vendorCtrl.text.trim();
  List<VendorPoMaterial> _rowPos(_ChallanFieldState f) =>
      f.vendor?.pos ?? _vendorPos;
  bool _rowLoadingPos(_ChallanFieldState f) =>
      f.vendor?.loadingPos ?? _loadingVendorPos;
  bool _rowVendorChosen(_ChallanFieldState f) =>
      _rowVendorCode(f).isNotEmpty;
  bool _rowPosLoaded(_ChallanFieldState f) =>
      f.vendor != null ? !f.vendor!.loadingPos : _vendorPosFor != null;

  VendorPoMaterial? _vendorPoOf(_ChallanFieldState f, String po) {
    if (po.trim().isEmpty) return null;
    for (final r in _rowPos(f)) {
      if (_same(r.poNumber, po)) return r;
    }
    return null;
  }

  List<String> _vendorMaterials(_ChallanFieldState f) {
    final seen = <String>{};
    final out = <String>[];
    for (final r in _rowPos(f)) {
      final m = r.materialCode;
      if (m != null && seen.add(m.toUpperCase())) out.add(m);
    }
    return out;
  }

  /// Load [vendorCode]'s POs. With [clearMismatched], rows already holding a
  /// PO of some OTHER vendor are emptied (only when this vendor has POs to
  /// choose from), so a vendor change cannot leave a wrong PO behind.
  Future<void> _loadVendorPos(String vendorCode,
      {bool clearMismatched = false}) async {
    final key = _codeKey(vendorCode);
    if (key.isEmpty || key == _vendorPosFor) return;
    final seq = ++_vendorPosSeq;
    setState(() {
      _loadingVendorPos = true;
      _vendorPos = const [];
      _vendorPosFor = null;
    });
    final rows = await ref
        .read(gateEntryRepositoryProvider)
        .getVendorPurchaseOrders(vendorCode);
    if (!mounted || seq != _vendorPosSeq) return;
    var cleared = 0;
    setState(() {
      _loadingVendorPos = false;
      _vendorPos = rows;
      _vendorPosFor = key;
      if (clearMismatched && rows.isNotEmpty) {
        // Only the rows of this vendor -- not those of another vendor.
        for (final f in _challanFields.where((f) => f.vendor == null)) {
          final po = f.poNumberController.text.trim();
          if (po.isNotEmpty && !rows.any((r) => _same(r.poNumber, po))) {
            f.poNumberController.clear();
            f.partNumberController.clear();
            cleared++;
          }
        }
      }
    });
    if (cleared > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(cleared == 1
            ? 'Cleared a PO that belongs to another vendor. Pick one of this vendor\'s POs.'
            : 'Cleared $cleared POs that belong to another vendor. Pick this vendor\'s POs.'),
      ));
    }
  }

  /// Put a PO (and its material) into a row. A PO chosen before any vendor
  /// also fills the vendor. [keepMaterial] leaves a material already typed.
  void _applyPo(_ChallanFieldState f, VendorPoMaterial r,
      {bool keepMaterial = false}) {
    final fillVendor =
        f.vendor == null && !_vendorChosen && r.vendorCode.isNotEmpty;
    setState(() {
      f.poNumberController.text = r.poNumber;
      final material = r.materialCode;
      if (material != null &&
          (!keepMaterial || f.partNumberController.text.trim().isEmpty)) {
        f.partNumberController.text = material;
      }
      if (fillVendor) {
        _vendorCodeCtrl.text = r.vendorCode;
        _lastLookedUpVendorCode = r.vendorCode;
        final name = r.vendorName ?? '';
        if (name.isNotEmpty) {
          _vendorCtrl.text = name;
          _isVendorFound = true;
          _isVendorNameReadOnly = true;
        }
        _vendorSuggestions.clear();
      }
    });
    if (fillVendor) _loadVendorPos(r.vendorCode);
  }

  /// PO typed by hand: an exact match of the vendor's PO fills an empty
  /// material at once.
  void _onPoTyped(_ChallanFieldState f, String value) {
    final match = _vendorPoOf(f, value);
    setState(() {
      if (match?.materialCode != null &&
          f.partNumberController.text.trim().isEmpty) {
        f.partNumberController.text = match!.materialCode!;
      }
    });
  }

  /// PO typed with no vendor chosen yet: if the vendor master knows exactly
  /// that PO, fill in its vendor and material.
  Future<void> _resolveTypedPo(_ChallanFieldState f) async {
    final po = f.poNumberController.text.trim();
    if (po.length < 3 || _rowVendorChosen(f)) return;
    final rows =
        await ref.read(gateEntryRepositoryProvider).searchPurchaseOrders(po);
    if (!mounted ||
        _rowVendorChosen(f) ||
        !_challanFields.contains(f) ||
        f.poNumberController.text.trim() != po) {
      return;
    }
    final exact = rows.where((r) => _same(r.poNumber, po)).toList();
    if (exact.length == 1) _applyPo(f, exact.first, keepMaterial: true);
  }

  Future<void> _pickPo(_ChallanFieldState f) async {
    final repo = ref.read(gateEntryRepositoryProvider);
    final vendorPos = _rowPos(f);
    final material = f.partNumberController.text.trim();
    final vendorName = _rowVendorName(f);
    final picked = await showSearchPicker<VendorPoMaterial>(
      context,
      title: vendorPos.isNotEmpty
          ? 'POs of ${vendorName.isNotEmpty ? vendorName : _rowVendorCode(f)}'
          : 'Find a purchase order',
      load: (q) async {
        if (vendorPos.isEmpty) return repo.searchPurchaseOrders(q);
        final ql = q.toLowerCase();
        final hits = vendorPos
            .where((r) =>
                ql.isEmpty ||
                r.poNumber.toLowerCase().contains(ql) ||
                (r.materialCode ?? '').toLowerCase().contains(ql))
            .toList();
        // The row's material first: those are the likely POs.
        return [
          ...hits.where((r) => _same(r.materialCode, material)),
          ...hits.where((r) => !_same(r.materialCode, material)),
        ];
      },
      minChars: vendorPos.isNotEmpty ? 0 : 3,
      hint: 'Type at least 3 digits of the PO number. Choosing a PO fills in its vendor.',
      titleOf: (r) => 'PO ${r.poNumber}',
      subtitleOf: (r) => [
        if (r.materialCode != null) 'Material ${r.materialCode}',
        if (vendorPos.isEmpty)
          '${r.vendorName ?? 'Vendor'} (${r.vendorCode})',
      ].join('  ·  '),
      searchHint: vendorPos.isNotEmpty ? 'Search PO or material' : 'PO number',
      emptyText: vendorPos.isNotEmpty
          ? 'No PO of this vendor matches'
          : 'No such PO in the vendor master',
    );
    if (picked == null || !mounted) return;
    _applyPo(f, picked);
  }

  Future<void> _pickMaterial(_ChallanFieldState f) async {
    final materials = _vendorMaterials(f);
    final rowPo = _vendorPoOf(f, f.poNumberController.text.trim());
    final vendorName = _rowVendorName(f);
    final rowPos = _rowPos(f);
    final picked = await showSearchPicker<String>(
      context,
      title: 'Materials of ${vendorName.isNotEmpty ? vendorName : _rowVendorCode(f)}',
      load: (q) async {
        final ql = q.toLowerCase();
        final hits =
            materials.where((m) => ql.isEmpty || m.toLowerCase().contains(ql));
        // The material of the row's PO first.
        return [
          ...hits.where((m) => _same(m, rowPo?.materialCode)),
          ...hits.where((m) => !_same(m, rowPo?.materialCode)),
        ];
      },
      titleOf: (m) => m,
      subtitleOf: (m) {
        final pos = rowPos.where((r) => _same(r.materialCode, m)).toList();
        return pos.length == 1 ? 'PO ${pos.first.poNumber}' : '${pos.length} POs';
      },
      searchHint: 'Search material',
      emptyText: 'No material of this vendor matches',
    );
    if (picked == null || !mounted) return;
    _applyMaterial(f, picked);
  }

  /// Put a material into a row. Its PO follows when the vendor has exactly
  /// one PO for it; a PO left over for another material is cleared.
  void _applyMaterial(_ChallanFieldState f, String material) {
    final pos = _rowPos(f).where((r) => _same(r.materialCode, material)).toList();
    setState(() {
      f.partNumberController.text = material;
      final current = _vendorPoOf(f, f.poNumberController.text.trim());
      final currentFits = current != null && _same(current.materialCode, material);
      if (!currentFits) {
        if (pos.length == 1) {
          f.poNumberController.text = pos.first.poNumber;
        } else if (current != null) {
          f.poNumberController.clear();
        }
      }
    });
  }

  ({String? text, bool warn}) _poHint(_ChallanFieldState f) {
    final po = f.poNumberController.text.trim();
    final rowPos = _rowPos(f);
    if (_rowLoadingPos(f)) {
      return (text: 'Loading this vendor\'s POs…', warn: false);
    }
    if (rowPos.isNotEmpty) {
      if (po.isEmpty) {
        final n = rowPos.map((r) => r.poNumber).toSet().length;
        return (text: 'Tap ▼ to pick from $n PO${n == 1 ? '' : 's'} of this vendor', warn: false);
      }
      if (_vendorPoOf(f, po) == null) {
        return (text: 'Not in vendor master for this vendor', warn: true);
      }
      return (text: null, warn: false);
    }
    if (_rowVendorChosen(f) && _rowPosLoaded(f)) {
      return po.isEmpty
          ? (text: 'No POs in vendor master for this vendor', warn: false)
          : (text: 'Not in vendor master for this vendor', warn: true);
    }
    if (!_rowVendorChosen(f)) {
      return (text: 'Tap ▼ to find a PO — it fills in the vendor', warn: false);
    }
    return (text: null, warn: false);
  }

  ({String? text, bool warn}) _materialHint(_ChallanFieldState f) {
    final rowPos = _rowPos(f);
    if (_rowLoadingPos(f) || rowPos.isEmpty) return (text: null, warn: false);
    final material = f.partNumberController.text.trim();
    if (material.isEmpty) {
      return (text: 'Tap ▼ to pick from this vendor\'s materials', warn: false);
    }
    final po = _vendorPoOf(f, f.poNumberController.text.trim());
    if (po?.materialCode != null && !_same(po!.materialCode, material)) {
      return (text: 'PO ${po.poNumber} is for material ${po.materialCode}', warn: true);
    }
    if (!rowPos.any((r) => _same(r.materialCode, material))) {
      return (text: 'Not in vendor master for this vendor', warn: true);
    }
    return (text: null, warn: false);
  }

  TextStyle? _hintStyle(bool warn) => warn
      ? TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.w600)
      : null;

  Widget _buildPoField(_ChallanFieldState f) {
    final hint = _poHint(f);
    final rowPos = _rowPos(f);
    final canPick = rowPos.isNotEmpty || !_rowVendorChosen(f);
    return TextFormField(
      controller: f.poNumberController,
      focusNode: f.poFocusNode,
      decoration: InputDecoration(
        labelText: 'PO Number (Optional)',
        prefixIcon: const Icon(Icons.request_quote),
        helperText: hint.text,
        helperMaxLines: 2,
        helperStyle: _hintStyle(hint.warn),
        suffixIcon: canPick
            ? IconButton(
                tooltip: rowPos.isNotEmpty
                    ? 'Pick a PO of this vendor'
                    : 'Find a PO in the vendor master',
                icon: const Icon(Icons.arrow_drop_down_circle_outlined),
                onPressed: _rowLoadingPos(f) ? null : () => _pickPo(f),
              )
            : null,
      ),
      onChanged: (v) => _onPoTyped(f, v),
      validator: (_) => null,
    );
  }

  Widget _buildMaterialField(_ChallanFieldState f) {
    final hint = f.approvalAsked
        ? (text: 'Blocked. Fill in the form, then tap Send for approval.', warn: true)
        : _materialHint(f);
    final required = _materialRequired;
    return TextFormField(
      key: f.materialKey,
      controller: f.partNumberController,
      focusNode: f.partFocusNode,
      decoration: InputDecoration(
        labelText: required ? 'Material / Part Number *' : 'Material / Part Number (Optional)',
        prefixIcon: const Icon(Icons.category),
        errorText: !f.materialBlocked || f.approvalAsked
            ? null
            : _hasOtherInvoices(f)
                ? 'Blocked material. Enter another one or remove this invoice.'
                : 'Blocked material. Enter another one.',
        errorMaxLines: 2,
        helperText: hint.text,
        helperMaxLines: 2,
        helperStyle: _hintStyle(hint.warn),
        suffixIcon: _rowPos(f).isNotEmpty && !_rowLoadingPos(f)
            ? IconButton(
                tooltip: 'Pick a material of this vendor',
                icon: const Icon(Icons.arrow_drop_down_circle_outlined),
                onPressed: () => _pickMaterial(f),
              )
            : null,
      ),
      onChanged: (_) => setState(() {}),
      // As the server: "-" or "0" is no material number.
      validator: (v) => required && !RegExp(r'[1-9A-Za-z]').hasMatch(v ?? '') ? 'Enter the material number' : null,
    );
  }

  void _onVendorNameChanged(String value) {
    if (_isVendorNameReadOnly) return;
    final query = value.trim();
    _vendorSuggestionDebounce?.cancel();

    if (query.length < 2) {
      if (_vendorSuggestions.isNotEmpty || _isLoadingVendorSuggestions) {
        setState(() {
          _vendorSuggestions.clear();
          _isLoadingVendorSuggestions = false;
        });
      }
      return;
    }

    _vendorSuggestionDebounce = Timer(const Duration(milliseconds: 350), () {
      _fetchVendorSuggestions(query);
    });
  }

  Future<void> _fetchVendorSuggestions(String query,
      {bool byCode = false}) async {
    if (!mounted || _isVendorNameReadOnly) return;
    setState(() {
      _isLoadingVendorSuggestions = true;
    });

    final repo = ref.read(gateEntryRepositoryProvider);
    final result = await repo.searchVendors(query);

    if (!mounted) return;
    final currentQuery =
        byCode ? _vendorCodeCtrl.text.trim() : _vendorCtrl.text.trim();
    if (currentQuery != query || _isVendorFound) {
      setState(() => _isLoadingVendorSuggestions = false);
      return;
    }

    // The full code of exactly one vendor: that is the vendor.
    if (byCode && result.success && result.data != null) {
      final key = _codeKey(query);
      final exact =
          result.data!.where((v) => _codeKey(v.vendorCode) == key).toList();
      if (exact.length == 1) {
        _selectVendor(exact.first);
        return;
      }
    }

    setState(() {
      _isLoadingVendorSuggestions = false;
      _vendorSuggestions
        ..clear()
        ..addAll(
            result.success && result.data != null ? result.data! : const []);
    });
  }

  Future<void> _pickAttachment() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result != null) {
      setState(() {
        _attachmentFile = result.files.single;
      });
    }
  }

  /// Backdating is admin-only, and only when creating. The update endpoint
  /// does not accept a gate timestamp, so showing the control while editing
  /// would offer something that silently does nothing.
  bool get _canBackdate {
    if (!Env.enableBackdatedGateEntry) return false;
    if (widget.initialEntry != null || _appendToSheet != null) return false;
    return ref.read(permissionsProvider).can('gate_entry.backdate');
  }

  /// Start of the financial year currently open (1 April - 31 March), which
  /// is as far back as the server will accept.
  DateTime _financialYearStart(DateTime now) =>
      DateTime(now.month >= 4 ? now.year : now.year - 1, 4, 1);

  Future<void> _pickBackdatedAt() async {
    final now = DateTime.now();
    final firstDate = _financialYearStart(now);
    final current = _backdatedAt ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: current.isBefore(firstDate) ? firstDate : current,
      firstDate: firstDate,
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (!mounted) return;
    final picked = DateTime(date.year, date.month, date.day,
        time?.hour ?? current.hour, time?.minute ?? current.minute);
    // Picking today plus a later clock time is the one way to land in the
    // future, which the server rejects outright.
    if (picked.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('A gate entry cannot be dated in the future.'),
      ));
      return;
    }
    setState(() => _backdatedAt = picked);
  }

  /// Mirrors the server rule in gateEntry.service.resolveGateTimestamp. The
  /// server enforces it independently — this half is only convenience.
  Widget _buildBackdateField() {
    if (!_canBackdate) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final at = _backdatedAt;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Gate Entry Date & Time',
          prefixIcon: const Icon(Icons.history),
          helperText: at == null
              ? 'Set this to record a vehicle that arrived earlier.'
              : 'Backdated entry — this is what reports and TAT will use.',
          helperMaxLines: 2,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                at == null
                    ? 'Now (current date & time)'
                    : AppDates.full.format(at),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: at == null ? FontWeight.normal : FontWeight.w600,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _pickBackdatedAt,
              icon: const Icon(Icons.edit_calendar, size: 20),
              label: const Text('Change'),
            ),
            if (at != null)
              IconButton(
                tooltip: 'Use current date & time',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => setState(() => _backdatedAt = null),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDocumentDate(_ChallanFieldState field) async {
    final now = DateTime.now();
    final parsed = DateTime.tryParse(field.documentDateController.text.trim());
    final initialDate = parsed ?? now;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null) return;
    setState(() {
      field.documentDateController.text =
          DateFormat('yyyy-MM-dd').format(pickedDate);
    });
  }

  bool _isInvoiceRowTouched(_ChallanFieldState field) {
    return field.controller.text.trim().isNotEmpty ||
        field.documentDateController.text.trim().isNotEmpty ||
        field.poNumberController.text.trim().isNotEmpty ||
        field.partNumberController.text.trim().isNotEmpty ||
        field.quantityController.text.trim().isNotEmpty;
  }

  List<Map<String, dynamic>> _collectInvoiceEntries() {
    final entries = <Map<String, dynamic>>[];
    for (final field in _challanFields) {
      if (!_isInvoiceRowTouched(field)) continue;
      final qty = int.tryParse(field.quantityController.text.trim());
      final uom = field.uomController.text.trim().isEmpty
          ? 'EA'
          : field.uomController.text.trim().toUpperCase();
      entries.add({
        'challanNo': field.controller.text.trim(),
        'documentDate': field.documentDateController.text.trim(),
        'poNumber': field.poNumberController.text.trim(),
        'partNumber': field.partNumberController.text.trim(),
        'quantity': qty ?? 0,
        'uom': uom,
        // Another vendor's invoice on the same vehicle.
        if (field.vendor != null) 'vendorCode': field.vendor!.code,
        if (field.vendor != null) 'vendorName': field.vendor!.name,
      });
    }
    return entries;
  }

  /// A quantity left empty is stored as 0: shown as empty again.
  static String _shownQty(num qty) => qty == 0 ? '' : qty.toString();

  /// The save button is at the bottom: bring the topmost red field into view.
  void _showFirst(Set<FormFieldState<Object?>> invalid) {
    double top(FormFieldState<Object?> f) => (f.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
    if (invalid.isEmpty) return;
    final first = invalid.reduce((a, b) => top(a) <= top(b) ? a : b);
    Scrollable.ensureVisible(first.context, alignment: 0.2, duration: const Duration(milliseconds: 300));
  }

  // One save at a time: a second press while the first still asks or checks
  // would save the vehicle twice.
  bool _saving = false;
  bool _awaitingChecks = false;

  Future<void> _submit({bool printAfter = false}) async {
    if (_saving) return;
    _saving = true;
    try {
      await _save(printAfter: printAfter);
    } finally {
      _saving = false;
    }
  }

  Future<void> _save({required bool printAfter}) async {
    if (!await _blockedMaterialsCleared() || !mounted) return;

    final challanNos = _currentChallanNos();
    final invalid = _formKey.currentState!.validateGranularly();
    _showFirst(invalid);
    if (invalid.isEmpty) {
      if (challanNos.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('At least one challan is required')),
        );
        return;
      }

      setState(() => _awaitingChecks = true);
      final allValid = await _checkAllChallansBeforeSubmit();
      if (!mounted) return;
      setState(() => _awaitingChecks = false);
      if (!allValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Please fix duplicate/invalid challans')),
        );
        return;
      }

      final isEdit = widget.initialEntry != null;
      final invoiceEntries = _collectInvoiceEntries();
      if (!isEdit && invoiceEntries.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('At least one invoice entry is required')),
        );
        return;
      }

      final Map<String, dynamic> params = {
        'challan_no': challanNos.first,
        'challan_nos': challanNos,
        'vendor_name': _vendorCtrl.text.trim(),
        'vendor_code': _vendorCodeCtrl.text.trim(),
        'lr_number': _lrNumberCtrl.text.trim(),
        'driver_contact_no': _driverContactCtrl.text.trim(),
        'vehicle_no': _vehicleCtrl.text.trim(),
        'transporter_name': _transporterCtrl.text.trim(),
        'gate_movement':
            _gateDirection == GateMovement.inMovement ? 'in' : 'out',
        'invoice_entries': invoiceEntries,
        'no_of_line_items': _noOfLineItemsCtrl.text.trim(),
        'remark': _remarkCtrl.text.trim(),
        // The count sheet reserved when the form opened (create only).
        if (!isEdit && _countSheet != null) 'count_sheet_id': _countSheet!.id,
        if (!isEdit && _countSheet != null) 'count_sheet_no': _countSheet!.countSheetNo,
        if (!isEdit) 'save_id': _saveId,
        // "Add Invoice" on a count sheet: saved on that sheet.
        if (!isEdit && _appendToSheet != null)
          'append_to_count_sheet': _appendToSheet,
        // The At Gate report this entry is for (it leaves the list).
        if (!isEdit && _appendToSheet == null)
          'vehicle_report_id': _vehicleReport?.id ?? widget.refused?.request.vehicleReportId,
        if (!isEdit) 'request_approval': _asksApproval,
      };

      // Omitted entirely unless an admin picked a date, so a normal entry is
      // stamped "now" by the server exactly as before.
      if (_backdatedAt != null) {
        params['gate_timestamp'] = _backdatedAt!.toUtc().toIso8601String();
      }

      if (isEdit && invoiceEntries.isNotEmpty) {
        // Built from the invoice rows — the fields the user actually edits.
        //
        // This used to read a second, edit-only "Material Details" section
        // whose Quantity and PO duplicated the invoice row above. Changing the
        // quantity in the row did nothing, because the duplicate was what got
        // submitted. That section is gone; the invoice row is the only source.
        params['items'] = invoiceEntries
            .map((entry) => <String, dynamic>{
                  'material_code': entry['partNumber'],
                  'po_number': entry['poNumber'],
                  'challan_qty': entry['quantity'],
                  'uom': entry['uom'],
                })
            .toList();
      }

      // Left while it is being saved, the entry goes on with its number.
      _sheetKept = true;
      try {
        final createdEntry =
            await ref.read(gateEntryFormControllerProvider.notifier).submit(
                  params,
                  gateEntryId: widget.initialEntry?.id,
                  attachmentFileName: _attachmentFile?.name,
                  attachmentPath: kIsWeb ? null : _attachmentFile?.path,
                  bytes: _attachmentFile?.bytes,
                );

        if (!mounted) return;
        // The number actually saved. It differs from the one shown only when
        // that one was used meanwhile (e.g. from a second device).
        final savedSheet = createdEntry?.countSheetNo;
        final shownSheet = _countSheet?.countSheetNo;
        final sheetNote = isEdit || savedSheet == null || savedSheet.isEmpty
            ? ''
            : (shownSheet != null && shownSheet != savedSheet)
                ? ' Count Sheet No. $savedSheet ($shownSheet was already used).'
                : ' Count Sheet No. $savedSheet.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEdit
                ? 'Gate Entry successfully updated!'
                : _appendToSheet != null
                    ? 'Invoice added to Count Sheet $_appendToSheet.'
                    : 'Gate Entry successfully created!$sheetNote'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.green,
            duration: Duration(seconds: sheetNote.isEmpty ? 4 : 6),
          ),
        );

        final form = ref.read(gateEntryFormControllerProvider.notifier);
        final photo = form.unsentPhoto;
        if (photo != null) {
          await showSendPhotoDialog(context,
              fileName: photo.fileName, send: form.sendPhoto);
          if (!mounted) return;
        }

        if (printAfter && !isEdit && createdEntry != null) {
          try {
            // Pull items directly from the form so every challan number is
            // captured, even if the backend response doesn't include per-item
            // challan numbers yet.
            final items = <GatePassItemInfo>[];
            for (final field in _challanFields) {
              final challan = field.controller.text.trim();
              if (challan.isEmpty) continue;
              final qty =
                  int.tryParse(field.quantityController.text.trim()) ?? 0;
              items.add(GatePassItemInfo(
                materialCode: field.partNumberController.text.trim(),
                poNumber: field.poNumberController.text.trim(),
                challanQty: qty,
                uom: field.uomController.text.trim().isEmpty
                    ? 'EA'
                    : field.uomController.text.trim(),
                challanNo: challan,
              ));
            }

            await gatePassPdfService.printGatePassFromFields(
              gatePassNo: (createdEntry.gateEntryNo ?? '').trim().isNotEmpty
                  ? createdEntry.gateEntryNo!.trim()
                  : createdEntry.id,
              isInward: createdEntry.gateMovement == GateMovement.inMovement,
              entryDate: createdEntry.gateTimestamp,
              vendorName: createdEntry.vendorName,
              challanNo: createdEntry.challanNo,
              vehicleNo: createdEntry.vehicleNo,
              lrNumber: createdEntry.lrNumber,
              countSheetNo: createdEntry.countSheetNo,
              items: items.isNotEmpty
                  ? items
                  : createdEntry.items
                      .map((it) => GatePassItemInfo(
                            materialCode: it.materialCode,
                            poNumber: it.poNumber,
                            challanQty: it.challanQty,
                            uom: it.uom,
                            challanNo: it.challanNo,
                          ))
                      .toList(),
            );
          } catch (printError) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Could not open gate pass print: $printError'),
                  behavior: SnackBarBehavior.floating,
                  backgroundColor: Colors.orangeAccent,
                ),
              );
            }
          }
        }

        // Offer the count sheet (Receipt and Put Away Sheet) for the vehicle
        // just saved; it can also be printed later from Count Sheets.
        if (!isEdit &&
            savedSheet != null &&
            savedSheet.isNotEmpty &&
            mounted) {
          await offerCountSheetPrint(context, ref, savedSheet);
        }

        if (!mounted) return;
        Navigator.of(context).pop();
      } on EntryKeptOnDevice {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No answer from the server. The entry is saved on this device '
              'and is sent by itself: do not enter it again.'
              '${printAfter ? ' The gate pass can be printed once it is sent.' : ''}'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFFB45309),
          duration: const Duration(seconds: 8),
        ));
        Navigator.of(context).pop();
      } on EntryHeldForApproval catch (held) {
        if (!mounted) return;
        _sheetKept = false; // The next vehicle gets the number.
        await showHeldDialog(context, held, formNumber: _countSheet?.countSheetNo);
        if (mounted) Navigator.of(context).pop();
      } catch (e) {
        if (!mounted) return;
        _sheetKept = widget.refused != null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e is RefusedException ? 'Not saved. ${e.message}' : 'Error: $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.redAccent,
            duration: const Duration(seconds: 8),
          ),
        );
      }
    }
  }

  Widget _buildChallanFields() {
    final isEdit = widget.initialEntry != null;
    final pattern = _allowAlphaNumericChallan
        ? RegExp(r'^[a-zA-Z0-9/-]+$')
        : RegExp(r'^[0-9/-]+$');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < _challanFields.length; i++) ...[
          if (isEdit && i > 0)
            _buildItemLineHeader(i)
          else
          TextFormField(
            controller: _challanFields[i].controller,
            focusNode: _challanFields[i].focusNode,
            inputFormatters: _challanInputFormatters,
            decoration: InputDecoration(
              labelText:
                  i == 0 ? 'Invoice/Challan Number' : 'Challan Number ${i + 1}',
              prefixIcon: const Icon(Icons.receipt_long),
              errorText: _challanFields[i].blockingErrorText,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_canScanQr)
                    IconButton(
                      tooltip: 'Scan e-Invoice QR',
                      onPressed: () => _scanEInvoiceQrInto(i),
                      icon: Icon(
                        Icons.qr_code_scanner,
                        color: Theme.of(context).colorScheme.primary,
                        size: 20,
                      ),
                    ),
                  if (i == 0)
                    IconButton(
                      tooltip: _allowAlphaNumericChallan
                          ? 'Alphanumeric enabled'
                          : 'Numeric only (tap to allow alphanumeric)',
                      onPressed: () {
                        setState(() {
                          _allowAlphaNumericChallan =
                              !_allowAlphaNumericChallan;
                          for (final field in _challanFields) {
                            field.clearRemoteState();
                          }
                        });
                      },
                      icon: Icon(
                        _allowAlphaNumericChallan
                            ? Icons.text_fields
                            : Icons.pin,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        size: 20,
                      ),
                    ),
                  if (i > 0 || (!isEdit && _challanFields.length > 1))
                    IconButton(
                      tooltip: 'Remove challan',
                      onPressed: () => _removeChallanField(i),
                      icon: const Icon(Icons.close),
                    ),
                  if (_challanFields[i].isChecking)
                    const Padding(
                      padding: EdgeInsets.all(12.0),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else if (_challanFields[i].isUnique == true &&
                      _challanFields[i].blockingErrorText == null &&
                      _challanFields[i].controller.text.trim().isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(right: 12),
                      child: Icon(Icons.check_circle, color: Colors.green),
                    ),
                ],
              ),
            ),
            onChanged: (value) {
              _onChallanFieldChanged(i, value);
            },
            onFieldSubmitted: (_) => _checkSingleChallan(i),
            validator: (value) {
              final text = (value ?? '').trim();
              if (i == 0 && _currentChallanNos().isEmpty) {
                return 'At least one challan is required';
              }
              if (!isEdit &&
                  text.isEmpty &&
                  _isInvoiceRowTouched(_challanFields[i])) {
                return 'Invoice/Challan number is required';
              }
              if (text.isEmpty) return null;
              if (!pattern.hasMatch(text)) {
                return _allowAlphaNumericChallan
                    ? 'Use only letters, numbers, / and -'
                    : 'Use only numbers, / and -';
              }
              return _challanFields[i].blockingErrorText;
            },
          ),
          if (_challanFields[i].checkFailed) ...[
            const SizedBox(height: 8),
            Text(
              'This number could not be checked for duplicates. '
              'It is checked again when you save.',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13),
            ),
          ],
          if (_challanFields[i].duplicateWarningText != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: _challanFields[i].hasDuplicateEntryLink
                    ? () => _openDuplicateEntryDetail(
                          _challanFields[i].duplicateGateEntryId!,
                        )
                    : null,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline,
                          size: 16, color: Colors.red),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _challanFields[i].duplicateWarningText!,
                          style: TextStyle(
                            color: Colors.red.shade700,
                            decoration: _challanFields[i].hasDuplicateEntryLink
                                ? TextDecoration.underline
                                : TextDecoration.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (_extraVendors.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildRowVendorField(_challanFields[i]),
          ],
          const SizedBox(height: 12),
          _buildDesktopOrMobileRow(
            // One invoice date per invoice: not repeated on its item lines.
            isEdit && i > 0
                ? const SizedBox.shrink()
                : TextFormField(
              controller: _challanFields[i].documentDateController,
              readOnly: true,
              onTap: () => _pickDocumentDate(_challanFields[i]),
              decoration: const InputDecoration(
                labelText: 'Invoice Date',
                hintText: 'YYYY-MM-DD',
                prefixIcon: Icon(Icons.calendar_today),
              ),
              validator: (value) {
                if (isEdit) return null;
                final required = _isInvoiceRowTouched(_challanFields[i]);
                if (!required) return null;
                final text = (value ?? '').trim();
                if (text.isEmpty) return 'Invoice date is required';
                if (DateTime.tryParse(text) == null) {
                  return 'Use a valid date';
                }
                return null;
              },
            ),
            _buildPoField(_challanFields[i]),
          ),
          const SizedBox(height: 12),
          _buildDesktopOrMobileRow(
            _buildMaterialField(_challanFields[i]),
            TextFormField(
              controller: _challanFields[i].quantityController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Quantity (Optional)',
                prefixIcon: Icon(Icons.production_quantity_limits),
              ),
              validator: (value) {
                final text = (value ?? '').trim();
                if (text.isEmpty) return null;
                final qty = int.tryParse(text);
                if (qty == null || qty <= 0) return 'Enter valid quantity';
                return null;
              },
            ),
          ),
          const SizedBox(height: 12),
          _buildDesktopOrMobileRow(
            DropdownButtonFormField<String>(
              // Its own per invoice: removing one must not leave its unit on the next.
              key: ValueKey('uom-${identityHashCode(_challanFields[i])}'),
              initialValue: const [
                'EA',
                'NOS',
                'PCS',
                'KG',
                'BOX',
                'LITER',
                'ML',
                'GRAM',
              ].contains(_challanFields[i].uomController.text.trim())
                  ? _challanFields[i].uomController.text.trim()
                  : 'EA',
              decoration: const InputDecoration(
                labelText: 'UOM',
                prefixIcon: Icon(Icons.straighten),
              ),
              items: const [
                DropdownMenuItem(value: 'EA', child: Text('EA')),
                DropdownMenuItem(value: 'NOS', child: Text('NOS')),
                DropdownMenuItem(value: 'PCS', child: Text('PCS')),
                DropdownMenuItem(value: 'KG', child: Text('KG')),
                DropdownMenuItem(value: 'BOX', child: Text('BOX')),
                DropdownMenuItem(value: 'LITER', child: Text('Liter')),
                DropdownMenuItem(value: 'ML', child: Text('ML')),
                DropdownMenuItem(value: 'GRAM', child: Text('Gram')),
              ],
              onChanged: (value) {
                _challanFields[i].uomController.text = value ?? 'EA';
              },
              validator: (value) {
                if (isEdit) return null;
                final required = _isInvoiceRowTouched(_challanFields[i]);
                if (!required) return null;
                if ((value ?? '').trim().isEmpty) return 'UOM is required';
                return null;
              },
            ),
            const SizedBox.shrink(),
          ),
          if (_challanFields[i].hasDuplicateEntryLink)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _openDuplicateEntryDetail(
                  _challanFields[i].duplicateGateEntryId!,
                ),
                icon: const Icon(Icons.open_in_new, size: 20),
                label: Text(
                  'View existing entry${_challanFields[i].duplicateGateEntryNo?.isNotEmpty == true ? ' (${_challanFields[i].duplicateGateEntryNo!})' : ''}',
                ),
              ),
            ),
          if (i != _challanFields.length - 1) const SizedBox(height: 12),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _addChallanField();
                });
              },
              icon: const Icon(Icons.add),
              // Editing one invoice: another line of it. A new invoice of the
              // vehicle is added from its count sheet.
              label: Text(isEdit ? 'Add item line' : 'Add Invoice/Challan'),
            ),
          ],
        ),
        if (isEdit) ...[
          const SizedBox(height: 8),
          Text(
            'To add another invoice to this vehicle, open its count sheet and '
            'use Add Invoice.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  /// Editing an invoice: a further item line of it (no invoice number or
  /// date of its own).
  Widget _buildItemLineHeader(int i) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(Icons.subdirectory_arrow_right,
            size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Item line ${i + 1} of this invoice',
            style: theme.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: 'Remove this item line',
          onPressed: () => _removeChallanField(i),
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }

  // ── Several vendors on one vehicle ────────────────────────────────────────
  //
  // The vendor in section 2 is the gate entry's vendor. Goods of other
  // vendors on the same vehicle are added here; each invoice row then says
  // whose invoice it is, and its PO / material lists follow that vendor. All
  // of them are saved on the one count sheet.

  Future<void> _addExtraVendor() async {
    final repo = ref.read(gateEntryRepositoryProvider);
    final picked = await showSearchPicker<Vendor>(
      context,
      title: 'Add another vendor',
      load: (q) async {
        final r = await repo.searchVendors(q);
        return r.success && r.data != null ? r.data! : const <Vendor>[];
      },
      minChars: 2,
      hint: 'Type at least 2 letters or digits of the vendor name or code.',
      titleOf: (v) => v.vendorName,
      subtitleOf: (v) => 'Code ${v.vendorCode}',
      searchHint: 'Vendor name or code',
      emptyText: 'No vendor in the vendor master matches',
    );
    if (picked == null || !mounted) return;
    final key = _codeKey(picked.vendorCode);
    if (key.isEmpty) return;
    if (key == _codeKey(_vendorCodeCtrl.text) ||
        _extraVendors.any((v) => _codeKey(v.code) == key)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('${picked.vendorName} is already on this gate entry.'),
      ));
      return;
    }
    final vendor = _ExtraVendor(picked.vendorCode, picked.vendorName);
    setState(() => _extraVendors.add(vendor));
    final rows = await repo.getVendorPurchaseOrders(picked.vendorCode);
    if (!mounted) return;
    setState(() {
      vendor.pos = rows;
      vendor.loadingPos = false;
    });
  }

  void _removeExtraVendor(_ExtraVendor vendor) {
    setState(() {
      _extraVendors.remove(vendor);
      // Its invoices go back to the gate entry's vendor.
      for (final f in _challanFields.where((f) => identical(f.vendor, vendor))) {
        f.vendor = null;
        f.clearRemoteState();
      }
      _refreshLocalDuplicateErrors();
    });
    _revalidateAllChallans();
  }

  void _setRowVendor(_ChallanFieldState f, _ExtraVendor? vendor) {
    if (identical(f.vendor, vendor)) return;
    setState(() {
      f.vendor = vendor;
      // A PO / material of the previous vendor does not belong here.
      final po = f.poNumberController.text.trim();
      if (po.isNotEmpty && _vendorPoOf(f, po) == null && _rowPos(f).isNotEmpty) {
        f.poNumberController.clear();
        f.partNumberController.clear();
      }
      f.clearRemoteState();
      _refreshLocalDuplicateErrors();
    });
    final index = _challanFields.indexOf(f);
    if (index != -1 && f.controller.text.trim().isNotEmpty) {
      _checkSingleChallan(index);
    }
  }

  Widget _buildRowVendorField(_ChallanFieldState f) {
    final main = _vendorCtrl.text.trim().isNotEmpty
        ? _vendorCtrl.text.trim()
        : (_vendorCodeCtrl.text.trim().isNotEmpty
            ? _vendorCodeCtrl.text.trim()
            : 'Vendor in section 2');
    final current = _extraVendors.contains(f.vendor) ? f.vendor : null;
    return DropdownButtonFormField<_ExtraVendor?>(
      key: ValueKey('row-vendor-${identityHashCode(f)}-${_extraVendors.length}'),
      initialValue: current,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Vendor of this invoice',
        prefixIcon: Icon(Icons.storefront_outlined),
      ),
      items: [
        DropdownMenuItem<_ExtraVendor?>(
          value: null,
          child: Text(main, overflow: TextOverflow.ellipsis),
        ),
        for (final v in _extraVendors)
          DropdownMenuItem<_ExtraVendor?>(
            value: v,
            child: Text(v.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => _setRowVendor(f, v),
    );
  }

  Widget _buildExtraVendors() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_extraVendors.isNotEmpty) ...[
            Text(
              'Other vendors on this vehicle',
              style: theme.textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in _extraVendors)
                  InputChip(
                    avatar: v.loadingPos
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.storefront_outlined, size: 20),
                    label: Text(v.label),
                    onDeleted: () => _removeExtraVendor(v),
                    deleteButtonTooltipMessage: 'Remove this vendor',
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Pick each invoice\'s vendor under its invoice number above.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: _addExtraVendor,
            icon: const Icon(Icons.add_business_outlined),
            label: Text(_extraVendors.isEmpty
                ? 'Add another vendor (same vehicle)'
                : 'Add another vendor'),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0, top: 32.0),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary, size: 24),
          const SizedBox(width: 8),
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                  letterSpacing: 0.5,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopOrMobileRow(Widget child1, Widget child2) {
    final compactLayout = isMobile(context) || isTablet(context);
    if (compactLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          child1,
          if (child2 is! SizedBox) const SizedBox(height: 16),
          child2,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: child1),
        const SizedBox(width: 24),
        Expanded(child: child2),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(gateEntryFormControllerProvider);
    final isLoading = state.isLoading || _awaitingChecks;
    final compactLayout = isMobile(context) || isTablet(context);
    final horizontalPadding = compactLayout ? 12.0 : 24.0;
    final cardPadding = compactLayout ? 18.0 : 32.0;

    return UnsavedChangesGuard(
      hasChanges: _touched && !isLoading,
      title: widget.initialEntry != null ? 'Discard your changes?' : 'Discard this entry?',
      child: Scaffold(
      appBar: AppBar(
        title: Text(widget.initialEntry != null
            ? 'Edit Gate Entry'
            : _appendToSheet != null
                ? 'Add Invoice · Count Sheet $_appendToSheet'
                : widget.refused != null
                    ? 'Correct Gate Entry'
                    : 'Create Gate Entry'),
        actions: [
          // Scan-to-autofill. Offered only when CREATING: a scan fills a
          // fresh form, and dropping a scanned challan over an entry being
          // edited would silently overwrite values a person has already
          // reviewed and corrected.
          if (widget.initialEntry == null)
            _isScanning
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                : IconButton(
                    tooltip: 'Scan challan or invoice',
                    icon: const Icon(Icons.document_scanner_outlined),
                    onPressed: _scanChallanPhoto,
                  ),
          const LogoutAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: LoadingOverlay(
        isLoading: isLoading,
        message: widget.initialEntry != null
            ? 'Updating gate entry...'
            : 'Saving gate entry...',
        child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding, vertical: 12.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                    color: Theme.of(context)
                        .colorScheme
                        .outlineVariant
                        .withValues(alpha: 0.5)),
              ),
              child: Padding(
                padding: EdgeInsets.all(cardPadding),
                child: Form(
                  key: _formKey,
                  onChanged: () {
                    if (!_touched) setState(() => _touched = true);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.initialEntry != null
                            ? 'Update Entry Details'
                            : 'New Entry Details',
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                      ),
                      Text(
                        'Provide accurate information for warehouse tracing and GRN matching.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 8),

                      // ── Count sheet number ───────────────────────────────
                      _buildCountSheetBanner(),

                      // ── Section 1: Gate Information ──────────────────────
                      _buildSectionHeader(
                          '1. Gate Information', Icons.info_outline),
                      DropdownButtonFormField<GateMovement>(
                        isExpanded: true,
                        initialValue: _gateDirection,
                        decoration: const InputDecoration(
                            labelText: 'Gate Status',
                            prefixIcon: Icon(Icons.swap_horiz)),
                        items: const [
                          DropdownMenuItem(
                              value: GateMovement.inMovement,
                              child: Text('Gate In')),
                          DropdownMenuItem(
                              value: GateMovement.outMovement,
                              child: Text('Gate Out')),
                        ],
                        onChanged: (val) =>
                            setState(() => _gateDirection = val!),
                      ),
                      _buildBackdateField(),
                      const SizedBox(height: 16),
                      _buildChallanFields(),

                      // ── Section 2: Vendor & Transport ────────────────────
                      _buildSectionHeader('2. Vendor & Transport',
                          Icons.local_shipping_outlined),

                      // Row 1: Vendor Name + Vendor Code
                      _buildDesktopOrMobileRow(
                        TextFormField(
                          controller: _vendorCtrl,
                          focusNode: _vendorNameFocusNode,
                          readOnly: _isVendorNameReadOnly,
                          decoration: InputDecoration(
                            labelText: 'Vendor Name',
                            prefixIcon: const Icon(Icons.storefront),
                            suffixIcon: _isVendorFound
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.check_circle,
                                          color: Colors.green),
                                      IconButton(
                                        tooltip: 'Change vendor',
                                        icon: const Icon(Icons.close),
                                        onPressed: _clearVendor,
                                      ),
                                    ],
                                  )
                                : (_isLoadingVendorSuggestions
                                    ? const Padding(
                                        padding: EdgeInsets.all(12.0),
                                        child: SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        ),
                                      )
                                    : null),
                            filled: _isVendorNameReadOnly,
                            fillColor: _isVendorNameReadOnly
                                ? Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest
                                    .withValues(alpha: 0.5)
                                : null,
                          ),
                          onChanged: _onVendorNameChanged,
                          validator: (value) => value == null || value.isEmpty
                              ? 'Vendor name is required'
                              : null,
                        ),
                        TextFormField(
                          controller: _vendorCodeCtrl,
                          focusNode: _vendorCodeFocusNode,
                          decoration: const InputDecoration(
                            labelText: 'Vendor Code (Optional)',
                            prefixIcon: Icon(Icons.badge_outlined),
                            helperText:
                                'Type the code or the name: the other fills in',
                          ),
                          onChanged: _onVendorCodeChanged,
                        ),
                      ),
                      if (!_isVendorNameReadOnly &&
                          _vendorSuggestions.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  Theme.of(context).colorScheme.outlineVariant,
                            ),
                            color: Theme.of(context).colorScheme.surface,
                          ),
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: _vendorSuggestions.length,
                            itemBuilder: (context, index) {
                              final suggestion = _vendorSuggestions[index];
                              return ListTile(
                                dense: true,
                                title: Text(
                                  suggestion.vendorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(suggestion.vendorCode),
                                trailing: const Icon(Icons.arrow_forward_ios,
                                    size: 16),
                                onTap: () async {
                                  // Mark as selecting to prevent focus loss from clearing suggestions
                                  _isSelectingVendor = true;

                                  _vendorCodeDebounce?.cancel();
                                  _selectVendor(suggestion);

                                  // Give a tiny frame gap for state to settle
                                  await Future.delayed(Duration.zero);

                                  // 4. Clear focus
                                  _vendorNameFocusNode.unfocus();
                                  _vendorCodeFocusNode.unfocus();

                                  _isSelectingVendor = false;
                                },
                              );
                            },
                          ),
                        ),
                      if (widget.initialEntry == null) _buildExtraVendors(),
                      const SizedBox(height: 16),

                      // Row 2: LR Number + Driver Contact No
                      _buildDesktopOrMobileRow(
                          TextFormField(
                            controller: _lrNumberCtrl,
                            decoration: const InputDecoration(
                                labelText: 'LR Number',
                                prefixIcon: Icon(Icons.confirmation_number)),
                          ),
                          TextFormField(
                            controller: _driverContactCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Driver Contact No *',
                              prefixIcon: Icon(Icons.phone_android),
                              counterText: '',
                              helperText: '10-digit mobile number required',
                            ),
                            keyboardType: TextInputType.phone,
                            maxLength: 10,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(10),
                            ],
                            buildCounter: (context,
                                {required currentLength,
                                required isFocused,
                                maxLength}) {
                              final max = maxLength ?? 10;
                              final remaining = max - currentLength;
                              final isComplete = remaining == 0;
                              final label = isComplete
                                  ? 'Complete ($currentLength/$max)'
                                  : '$remaining digit${remaining == 1 ? '' : 's'} remaining ($currentLength/$max)';
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isComplete
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: isComplete
                                        ? Colors.green
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                  ),
                                ),
                              );
                            },
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) {
                                return 'Driver contact number is required';
                              }
                              if (!RegExp(r'^\d{10}$').hasMatch(text)) {
                                return 'Mobile number must be exactly 10 digits';
                              }
                              return null;
                            },
                          )),
                      const SizedBox(height: 16),

                      // Row 3: Transporter Name + Vehicle Number
                      _buildDesktopOrMobileRow(
                          TextFormField(
                            controller: _transporterCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Transporter Name',
                                prefixIcon: Icon(Icons.local_shipping)),
                            validator: (value) => value == null || value.isEmpty
                                ? 'Transporter is required'
                                : null,
                          ),
                          TextFormField(
                            controller: _vehicleCtrl,
                            onChanged: _onVehicleTyped,
                            decoration: const InputDecoration(
                              labelText: 'Vehicle Number',
                              prefixIcon: Icon(Icons.numbers),
                              counterText: '',
                              helperText: 'Up to 10 characters',
                            ),
                            maxLength: 10,
                            textCapitalization: TextCapitalization.characters,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[A-Za-z0-9]')),
                              LengthLimitingTextInputFormatter(10),
                              TextInputFormatter.withFunction(
                                (oldValue, newValue) => newValue.copyWith(
                                    text: newValue.text.toUpperCase()),
                              ),
                            ],
                            buildCounter: (context,
                                {required currentLength,
                                required isFocused,
                                maxLength}) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '$currentLength / ${maxLength ?? 10}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: currentLength == (maxLength ?? 10)
                                        ? Colors.green
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                  ),
                                ),
                              );
                            },
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) {
                                return 'Vehicle number required';
                              }
                              if (text.length > 10) {
                                return 'Maximum 10 characters';
                              }
                              return null;
                            },
                          )),
                      // The vehicle reported outside the gate (QR form).
                      _buildVehicleReportBanner(),

                      const SizedBox(height: 16),
                      _buildDesktopOrMobileRow(
                        TextFormField(
                          controller: _noOfLineItemsCtrl,
                          decoration: const InputDecoration(
                            labelText: 'No. of Line Items (optional)',
                            prefixIcon: Icon(Icons.format_list_numbered),
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          validator: (value) {
                            final text = (value ?? '').trim();
                            if (text.isEmpty) return null;
                            return int.tryParse(text) == null
                                ? 'Must be a whole number'
                                : null;
                          },
                        ),
                        const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _remarkCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Remark (optional)',
                          prefixIcon: Icon(Icons.notes_outlined),
                          alignLabelWithHint: true,
                        ),
                        maxLines: 3,
                        textInputAction: TextInputAction.newline,
                      ),

                      // ── Section 3: Material Details ──────────────────────

                      // ── Attachments ──────────────────────────────────────
                      _buildSectionHeader(
                        '3. Attachments',
                        Icons.attachment,
                      ),
                      Container(
                        padding: EdgeInsets.all(compactLayout ? 16 : 24),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.3),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _pickAttachment,
                              icon: const Icon(Icons.cloud_upload),
                              label: const Text('Browse Files'),
                            ),
                            const SizedBox(height: 12),
                            if (_attachmentFile != null)
                              Row(
                                children: [
                                  const Icon(Icons.insert_drive_file,
                                      color: Colors.green),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _attachmentFile!.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Close',
                                    icon: const Icon(Icons.close,
                                        color: Colors.red),
                                    onPressed: () {
                                      setState(() {
                                        _attachmentFile = null;
                                      });
                                    },
                                  )
                                ],
                              )
                            else
                              Text(
                                'No file selected',
                                style: TextStyle(color: Colors.grey.shade600),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(height: compactLayout ? 32 : 48),
                      _buildSubmitActions(
                        isLoading: isLoading,
                        compactLayout: compactLayout,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      ),
    ),
    );
  }

  Widget _buildSubmitActions({
    required bool isLoading,
    required bool compactLayout,
  }) {
    final isEdit = widget.initialEntry != null;
    final buttonHeight = compactLayout ? 52.0 : 56.0;

    final confirmLabel = isLoading
        ? const SizedBox(
            height: 24,
            width: 24,
            child:
                CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
          )
        : Text(
            isEdit
                ? 'Update Gate Entry'
                : _asksApproval
                    ? 'Send for approval'
                    : 'Confirm Gate Entry',
            style: const TextStyle(fontSize: 16),
          );

    final confirmButton = SizedBox(
      width: double.infinity,
      height: buttonHeight,
      child: FilledButton.icon(
        onPressed: isLoading ? null : () => _submit(),
        icon: isLoading
            ? const SizedBox.shrink()
            : Icon(_asksApproval ? Icons.send : Icons.save),
        label: confirmLabel,
      ),
    );

    // Nothing is saved yet when it goes to the admin: no gate pass to print.
    if (isEdit || _asksApproval) {
      return confirmButton;
    }

    final printButton = SizedBox(
      width: double.infinity,
      height: buttonHeight,
      child: OutlinedButton.icon(
        onPressed: isLoading ? null : () => _submit(printAfter: true),
        icon: const Icon(Icons.print),
        label: const Text(
          'Confirm & Print Gate Pass',
          style: TextStyle(fontSize: 16),
        ),
      ),
    );

    return Column(
      children: [
        confirmButton,
        const SizedBox(height: 12),
        printButton,
      ],
    );
  }

  bool get _canScanQr {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> _scanEInvoiceQrInto(int rowIndex) async {
    if (rowIndex < 0 || rowIndex >= _challanFields.length) return;

    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const EInvoiceQrScannerPage(),
      ),
    );
    if (!mounted || raw == null || raw.isEmpty) return;

    final parsed = EInvoiceQrData.tryParse(raw);
    if (parsed == null || !parsed.hasAnyData) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not read QR. Try again or enter manually.'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.orangeAccent,
        ),
      );
      return;
    }

    final docNo = (parsed.docNo ?? '').trim();
    final docDateIso = parsed.docDateIso;
    final target = _challanFields[rowIndex];

    setState(() {
      if (docNo.isNotEmpty) {
        target.controller.text = docNo;
        if (!RegExp(r'^[0-9/-]+$').hasMatch(docNo)) {
          _allowAlphaNumericChallan = true;
        }
        target.clearRemoteState();
      }
      if (docDateIso != null && docDateIso.isNotEmpty) {
        target.documentDateController.text = docDateIso;
      }
      _refreshLocalDuplicateErrors();
    });

    if (docNo.isNotEmpty) {
      // ignore: unawaited_futures
      _checkSingleChallan(rowIndex);
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          docNo.isEmpty
              ? 'QR scanned. Please verify and complete the row.'
              : 'Scanned invoice $docNo into row ${rowIndex + 1}.',
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.green,
      ),
    );
  }

  /// Photograph a challan / invoice and prefill the form from it.
  ///
  /// Deliberately a THREE step flow — capture, review, apply — rather than
  /// capture-and-fill. The backend returns a confidence per field and flags
  /// what it is unsure about, and pouring that straight into the form would
  /// trade typing mistakes for something worse: a wrong value nobody looked
  /// at, saved with the same confidence as a correct one. So everything goes
  /// through [ScanReviewSheet] first.
  Future<void> _scanChallanPhoto() async {
    if (_isScanning) return;

    final picker = ImagePicker();
    XFile? shot;

    // On low-RAM Android devices (common at the gate), Android can kill this
    // process while the system camera activity is fullscreen. When it does,
    // image_picker stashes the returned photo for us — pick it up here before
    // asking the guard to shoot the same paper twice.
    if (!kIsWeb) {
      try {
        final lost = await picker.retrieveLostData();
        if (lost.file != null && lost.exception == null) {
          shot = lost.file;
        }
      } catch (_) {
        // Recovery is best-effort; a failure here just means we fall through
        // to the fresh camera launch below.
      }
    }

    if (shot == null) {
      try {
        shot = await picker.pickImage(
          // A guard at the barrier is holding the paper, so the camera is the
          // point. On web there is no camera worth using, so fall back to a
          // file chooser (the desk use-case is a PDF or a photo off email).
          source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
          // The backend normalises to a 2200px long edge before OCR, so a
          // larger upload buys nothing and costs the guard time on a gate's
          // mobile connection. 88% JPEG keeps small print crisp — going lower
          // starts eating the thin strokes OCR needs.
          maxWidth: 2400,
          imageQuality: 88,
        );
      } catch (e) {
        if (!mounted) return;
        _showScanMessage('Could not open the camera: $e', isError: true);
        return;
      }
    }
    if (shot == null || !mounted) return;

    setState(() => _isScanning = true);
    ApiResponse<ScannedDocument> result;
    try {
      final repo = ref.read(gateEntryRepositoryProvider);

      // Read the page HERE first. ML Kit is built for camera frames and beats
      // server-side Tesseract on a handheld photo — every early production
      // scan came back flagged blurred. It costs well under a second and
      // needs no network, so it happens before the upload rather than
      // instead of it: the photo still goes up, so the server can fall back
      // and so both engines can be judged on identical input.
      //
      // Null means recognition was unavailable or found nothing (web, a
      // model still downloading, a device without Play Services). That is
      // not an error — the server reads the photo exactly as it does today.
      String? recognized;
      if (!kIsWeb) {
        final payload = await OnDeviceOcr.recognise(shot.path);
        if (payload != null) recognized = OnDeviceOcr.encode(payload);
      }

      // Mobile gives us a real file path; web only gives bytes.
      result = await repo.scanDocument(
        fileName: shot.name.isEmpty ? 'challan.jpg' : shot.name,
        filePath: kIsWeb ? null : shot.path,
        bytes: kIsWeb ? await shot.readAsBytes() : null,
        recognized: recognized,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isScanning = false);
      _showScanMessage('Scan failed: $e', isError: true);
      return;
    }
    if (!mounted) return;
    setState(() => _isScanning = false);

    if (!result.success || result.data == null) {
      final reason = result.error?.message ??
          (result.message.isNotEmpty ? result.message : null);
      _showScanMessage(
        reason ?? 'Scan failed. Enter the entry manually.',
        isError: true,
      );
      return;
    }

    final scan = result.data!;
    final accepted = await ScanReviewSheet.show(
      context,
      scan: scan,
      // Retake loops straight back into the camera. On a blurred photo that
      // fixes more than correcting six fields by hand does.
      onRetake: _scanChallanPhoto,
    );
    if (accepted == null || !mounted) return;

    _applyScannedValues(accepted);
  }

  /// Write reviewed values into the form controllers.
  ///
  /// Only keys the guard kept in the sheet arrive here, so this does not
  /// second-guess them — it maps names to controllers and then re-runs the
  /// form's own validation, which is what catches a duplicate challan or a
  /// vendor code that no longer resolves.
  void _applyScannedValues(Map<String, dynamic> values) {
    _touched = true;
    String? str(String key) {
      final v = values[key];
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    setState(() {
      final challanNo = str('challanNo');
      if (challanNo != null && _challanFields.isNotEmpty) {
        _challanFields.first.controller.text = challanNo;
        // Real challan numbers are frequently alphanumeric — verified against
        // the live gate database, forms like "TI/262701655" and
        // "GSAAC6/37006" are common — so the numeric-only input formatter has
        // to be relaxed or the value we just read would be stripped as the
        // user touches the field.
        if (!RegExp(r'^[0-9/-]+$').hasMatch(challanNo)) {
          _allowAlphaNumericChallan = true;
        }
        _challanFields.first.clearRemoteState();
      }

      final documentDate = str('documentDate');
      if (documentDate != null && _challanFields.isNotEmpty) {
        _challanFields.first.documentDateController.text = documentDate;
      }

      final vendorCode = str('vendorCode');
      if (vendorCode != null) _vendorCodeCtrl.text = vendorCode;
      final vendorName = str('vendorName');
      if (vendorName != null) _vendorCtrl.text = vendorName;

      final vehicleNo = str('vehicleNo');
      if (vehicleNo != null) _vehicleCtrl.text = vehicleNo;
      final transporter = str('transporterName');
      if (transporter != null) _transporterCtrl.text = transporter;
      final lrNumber = str('lrNumber');
      if (lrNumber != null) _lrNumberCtrl.text = lrNumber;
      final driverContact = str('driverContactNo');
      if (driverContact != null) _driverContactCtrl.text = driverContact;

      // Line items. Only the first row is filled: the form starts with one
      // challan row, and silently adding rows for every invoice line would
      // hand the guard a form to prune rather than one to check.
      final items = values['items'];
      if (items is List && items.isNotEmpty && _challanFields.isNotEmpty) {
        final first = items.first;
        if (first is Map) {
          final row = _challanFields.first;
          final po = (first['poNumber'] ?? '').toString().trim();
          final part = (first['materialCode'] ?? '').toString().trim();
          final qty = first['challanQty'];
          final uom = (first['uom'] ?? '').toString().trim();
          if (po.isNotEmpty) {
            row.poNumberController.text = po;
            _poCtrl.text = po;
          }
          if (part.isNotEmpty) {
            row.partNumberController.text = part;
            _materialCtrl.text = part;
          }
          if (qty != null) {
            row.quantityController.text = qty.toString();
            _quantityCtrl.text = qty.toString();
          }
          if (uom.isNotEmpty) row.uomController.text = uom;
        }
      }

      _refreshLocalDuplicateErrors();
    });

    // The scanned vendor's POs, so the PO and part fields can be checked.
    final scannedVendorCode = str('vendorCode');
    if (scannedVendorCode != null) _loadVendorPos(scannedVendorCode);

    // Re-run the server-side challan check on what was just filled. The scan
    // already reported a duplicate, but the form owns that state and the
    // guard may have picked a different vendor in the sheet — which changes
    // the answer, since the rule is per (challan, vendor).
    if (_challanFields.isNotEmpty &&
        _challanFields.first.controller.text.trim().isNotEmpty) {
      // ignore: unawaited_futures
      _checkSingleChallan(0);
    }

    if (!mounted) return;
    _showScanMessage(
      'Filled ${values.keys.where((k) => k != 'items').length} field(s) from the document. Check the highlighted ones before saving.',
    );
  }

  void _showScanMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? Colors.redAccent : Colors.green,
        duration: Duration(seconds: isError ? 5 : 4),
      ),
    );
  }

  void _openDuplicateEntryDetail(String duplicateId) {
    if (duplicateId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GateEntryDetailPage(entryId: duplicateId),
      ),
    );
  }
}
