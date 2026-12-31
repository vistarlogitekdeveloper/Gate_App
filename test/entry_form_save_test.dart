import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/session_controller.dart';
import 'package:gate_reco_app/core/auth/session_state.dart';
import 'package:gate_reco_app/core/network/api_client.dart';
import 'package:gate_reco_app/core/network/api_response.dart';
import 'package:gate_reco_app/features/approvals/data/approvals_repository.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/check_challan_uniqueness_response.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/create_gate_entry_request.dart';
import 'package:gate_reco_app/features/gate_entry/data/gate_entry_repository_impl.dart';
import 'package:gate_reco_app/features/gate_entry/domain/gate_entry_repository.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/attachment.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/count_sheet.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry_item.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry_list_response.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry_query.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/vendor.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/gate_entry_form_page.dart';

enum _Check { free, taken, fails, throws, hangs }

/// The server as the form meets it on a bad line; what it is sent is kept.
class _Gate implements GateEntryRepository {
  _Check check = _Check.free;
  bool photoFails = false;
  final photosThere = <String>[];
  int checks = 0;
  int uploads = 0;
  int lists = 0;
  final created = <CreateGateEntryRequest>[];
  final updated = <Map<String, dynamic>>[];

  @override
  Future<ReservedCountSheet?> reserveCountSheet() async => null;
  @override
  Future<void> giveBackCountSheet(String countSheetId) async {}
  @override
  Future<ApiResponse<List<Vendor>>> searchVendors(String query) async =>
      ApiResponse(success: true, message: '', data: const []);
  @override
  Future<ApiResponse<GateEntryListResponse>> getGateEntries({GateEntryQuery? query}) async {
    lists++;
    return ApiResponse(success: true, message: '', data: const GateEntryListResponse(items: []));
  }

  @override
  Future<ApiResponse<CheckChallanUniquenessResponse>> checkChallanUniqueness(String challanNo,
      {String? vendorCode, String? financialYear}) async {
    checks++;
    switch (check) {
      case _Check.hangs:
        return Completer<ApiResponse<CheckChallanUniquenessResponse>>().future;
      case _Check.throws:
        throw Exception('offline');
      case _Check.fails:
        return ApiResponse(success: false, message: 'Connection failed. Please check your internet.');
      case _Check.free || _Check.taken:
        return ApiResponse(
            success: true,
            message: '',
            data: CheckChallanUniquenessResponse.fromJson({
              'success': true,
              'data': {
                'challanNo': challanNo,
                'isUnique': check == _Check.free,
                if (check == _Check.taken) ...{'existingGateEntryId': 'old', 'existingGateEntryNo': 'GE-OLD'},
              },
            }));
    }
  }

  GateEntry _entry(String challan) => GateEntry(
        id: 'new-1', gateEntryNo: 'GE-1', gateMovement: GateMovement.inMovement, challanNo: challan, //
        transporterName: '', vehicleNo: '', vendorName: 'Acme Ltd', items: const [],
      );

  @override
  Future<ApiResponse<GateEntry>> createGateEntry(CreateGateEntryRequest request) async {
    created.add(request);
    return ApiResponse(success: true, message: '', data: _entry(request.challanNo));
  }

  @override
  Future<ApiResponse<GateEntry>> updateGateEntry(String id, Map<String, dynamic> updates) async {
    updated.add(updates);
    return ApiResponse(success: true, message: '', data: _entry('778812'));
  }

  @override
  Future<ApiResponse<AttachmentInfo>> uploadAttachment(String id,
      {required String fileName, String? filePath, List<int>? bytes}) async {
    uploads++;
    if (photoFails) return ApiResponse(success: false, message: 'Took too long');
    photosThere.add(fileName);
    return ApiResponse(success: true, message: '', data: AttachmentInfo(id: 'a1', fileName: fileName));
  }

  @override
  Future<ApiResponse<List<AttachmentInfo>>> getAttachments(String id) async => ApiResponse(
      success: true, message: '', data: [for (final n in photosThere) AttachmentInfo(id: n, fileName: n)]);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Line implements HttpClientAdapter {
  bool down = false;
  bool gateway = false;
  Duration? sendTimeout;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    sendTimeout = options.sendTimeout;
    if (down) throw DioException.connectionError(requestOptions: options, reason: 'XMLHttpRequest onError');
    if (gateway) return ResponseBody.fromString('<html>502 Bad Gateway</html>', 502);
    return ResponseBody.fromString(
        '{"success":false,"message":"Unsupported file type: image/tiff","error":{"message":"Unsupported file type: image/tiff"}}',
        400,
        headers: {'content-type': ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

class _Status extends ApprovalStatusController {
  @override
  ApprovalStatus build() => const ApprovalStatus(enabled: false, known: true);
}

class _Session extends SessionController {
  @override
  SessionState build() => const Unauthenticated();
}

class _Files extends FilePicker {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle, String? initialDirectory, FileType type = FileType.any, List<String>? allowedExtensions, //
    Function(FilePickerStatus)? onFileLoading, bool allowCompression = false, int compressionQuality = 0,
    bool allowMultiple = false, bool withData = false, bool withReadStream = false, bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([PlatformFile(name: 'invoice.pdf', size: 3, bytes: Uint8List.fromList([1, 2, 3]))]);
}

void main() {
  late _Gate gate;

  Future<void> open(WidgetTester t, {GateEntry? entry}) async {
    t.view.physicalSize = const Size(900, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    FilePicker.platform = _Files();
    await t.pumpWidget(ProviderScope(
      overrides: [
        gateEntryRepositoryProvider.overrideWithValue(gate),
        sessionControllerProvider.overrideWith(_Session.new),
        approvalStatusProvider.overrideWith(_Status.new),
        permissionsProvider.overrideWithValue(const Permissions({'gate_entry.create', 'gate_entry.edit'})),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => GateEntryFormPage(initialEntry: entry))),
            child: const Text('Open the form'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('Open the form'));
    await t.pumpAndSettle();
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> fill(WidgetTester t) async {
    Future<void> type(String label, String v) => t.enterText(find.widgetWithText(TextFormField, label), v);
    // Checked once the next field is entered.
    await type('Invoice/Challan Number', '778812');
    await t.tap(find.widgetWithText(TextFormField, 'Invoice Date'));
    await settle(t);
    await t.tap(find.text('OK'));
    await settle(t);
    await type('Vendor Name', 'Acme Ltd');
    await type('LR Number', 'LR1');
    await type('Driver Contact No *', '9876543210');
    await type('Transporter Name', 'Local');
    await type('Vehicle Number', 'MH12AB1234');
    await t.pump(const Duration(seconds: 1));
    await settle(t);
  }

  Future<void> save(WidgetTester t, {String label = 'Confirm Gate Entry', bool wait = true}) async {
    final button = find.widgetWithText(FilledButton, label).last;
    await t.ensureVisible(button);
    await t.pump();
    await t.tap(button);
    if (wait) await settle(t);
  }

  setUp(() => gate = _Gate());

  group('the duplicate check does not get through', () {
    for (final how in [_Check.fails, _Check.throws]) {
      testWidgets('Save goes ahead: the server checks again (${how.name})', (t) async {
        gate.check = how;
        await open(t);
        await fill(t);
        expect(gate.checks, greaterThan(0));
        // Said, but not as something wrong with the number.
        expect(find.textContaining('could not be checked'), findsOneWidget);
        expect(find.textContaining('Connection failed'), findsNothing);
        await save(t);
        expect(gate.created.single.challanNo, '778812');
        expect(find.text('Open the form'), findsOneWidget, reason: 'the form is done');
      });
    }

    testWidgets('one that never answers holds Save up for seconds, not minutes', (t) async {
      gate.check = _Check.hangs;
      await open(t);
      await fill(t);
      await save(t, wait: false);
      await t.pump(const Duration(seconds: 1));
      expect(gate.created, isEmpty, reason: 'it is given a moment');
      await t.pump(const Duration(seconds: 6));
      await settle(t);
      expect(gate.created, hasLength(1));
    });

    testWidgets('it is asked again on Save, and a duplicate still stops it', (t) async {
      gate.check = _Check.fails;
      await open(t);
      await fill(t);
      gate.check = _Check.taken;
      await save(t);
      expect(gate.created, isEmpty);
      expect(find.text('Duplicate invoice — not allowed'), findsOneWidget);
    });
  });

  testWidgets('Save pressed twice while the check is awaited saves once', (t) async {
    gate.check = _Check.hangs;
    await open(t);
    await fill(t);
    final button = find.widgetWithText(FilledButton, 'Confirm Gate Entry').last;
    await t.ensureVisible(button);
    await t.pump();
    final at = t.getCenter(button);
    await t.tapAt(at);
    await t.pump();
    await t.tapAt(at);
    await t.pump(const Duration(seconds: 6));
    await settle(t);
    expect(gate.created, hasLength(1));
  });

  testWidgets('a save reads the list again once', (t) async {
    await open(t);
    await fill(t);
    gate.lists = 0;
    await save(t);
    expect(gate.created, hasLength(1));
    expect(gate.lists, 1);
  });

  test('an upload the server refuses says why, one the line refuses does not', () async {
    final dio = Dio(BaseOptions(baseUrl: 'http://gate.test'));
    final line = _Line();
    dio.httpClientAdapter = line;
    final repository = GateEntryRepositoryImpl(apiClient: ApiClient(dio));
    Future<String> why() async {
      final response = await repository.uploadAttachment('e1', fileName: 'a.tif', bytes: [1]);
      expect(response.success, false);
      return response.message;
    }

    expect(await why(), 'Unsupported file type: image/tiff');
    expect(line.sendTimeout, const Duration(seconds: 60), reason: 'a photo takes longer than a form');
    line.down = true;
    expect(await why(), '', reason: 'the technical text helps no guard');
    line
      ..down = false
      ..gateway = true;
    expect(await why(), '', reason: 'nor does the page of a gateway');
  });

  testWidgets('a duplicate stops Save', (t) async {
    gate.check = _Check.taken;
    await open(t);
    await fill(t);
    await save(t);
    expect(gate.created, isEmpty);
  });

  group('the photo does not get through', () {
    Future<void> attach(WidgetTester t) async {
      await t.ensureVisible(find.text('Browse Files'));
      await t.tap(find.text('Browse Files'));
      await settle(t);
      expect(find.text('invoice.pdf'), findsOneWidget);
    }

    testWidgets('says the entry is saved and the photo is not, and sends it again', (t) async {
      gate.photoFails = true;
      await open(t);
      await fill(t);
      await attach(t);
      await save(t);
      expect(gate.created, hasLength(1));
      expect(find.text('Entry saved, photo not uploaded'), findsOneWidget);

      await t.tap(find.text('Try again'));
      await settle(t);
      expect(find.text('Entry saved, photo not uploaded'), findsOneWidget, reason: 'still not');
      expect(gate.uploads, 2);

      gate.photoFails = false;
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(gate.photosThere, ['invoice.pdf']);
      expect(gate.created, hasLength(1), reason: 'one vehicle, one entry');
      expect(find.text('Open the form'), findsOneWidget);
    });

    testWidgets('it can be left out', (t) async {
      gate.photoFails = true;
      await open(t);
      await fill(t);
      await attach(t);
      await save(t);
      await t.tap(find.text('Continue without it'));
      await settle(t);
      expect(find.text('Open the form'), findsOneWidget);
      expect(gate.uploads, 1);
    });

    testWidgets('left out, it does not turn up at the next vehicle', (t) async {
      gate.photoFails = true;
      await open(t);
      await fill(t);
      await attach(t);
      await save(t);
      await t.tap(find.text('Continue without it'));
      await settle(t);
      await t.tap(find.text('Open the form'));
      await settle(t);
      await fill(t);
      await save(t);
      expect(gate.created, hasLength(2));
      expect(find.text('Entry saved, photo not uploaded'), findsNothing);
      expect(gate.uploads, 1);
    });

    testWidgets('says why, when the server gives a reason', (t) async {
      gate.photoFails = true;
      await open(t);
      await fill(t);
      await attach(t);
      await save(t);
      expect(find.text('Took too long'), findsOneWidget);
    });

    testWidgets('it had arrived and only the answer was lost: not sent twice', (t) async {
      gate.photoFails = true;
      await open(t);
      await fill(t);
      await attach(t);
      await save(t);
      // The server stores it under a name of its own making.
      gate.photosThere.add('invoice_1_.pdf');
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(gate.uploads, 1);
      expect(find.text('Open the form'), findsOneWidget);
    });

    testWidgets('after an edit too: the change is saved', (t) async {
      gate.photoFails = true;
      await open(t,
          entry: const GateEntry(
            id: 'e1', gateMovement: GateMovement.inMovement, challanNo: '778812', lrNumber: 'LR1', //
            transporterName: 'Local', vehicleNo: 'MH12AB1234', driverContactNo: '9876543210', vendorName: 'Acme Ltd',
            items: [GateEntryItem(id: 'i1', poNumber: '', materialCode: 'M1', challanQty: 1, uom: 'EA')],
            documentDate: '2026-12-23',
          ));
      await attach(t);
      await save(t, label: 'Update Gate Entry');
      expect(gate.updated, hasLength(1));
      expect(find.text('Entry saved, photo not uploaded'), findsOneWidget);
      expect(find.textContaining('Error'), findsNothing);
      gate.photoFails = false;
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(gate.updated, hasLength(1));
      expect(find.text('Open the form'), findsOneWidget);
    });
  });
}
