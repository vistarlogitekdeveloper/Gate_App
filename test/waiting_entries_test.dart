import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/session_check.dart';
import 'package:gate_reco_app/core/auth/session_controller.dart';
import 'package:gate_reco_app/core/auth/session_state.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/core/ui/widgets/logout_action.dart';
import 'package:gate_reco_app/features/approvals/data/approvals_repository.dart';
import 'package:gate_reco_app/features/auth/domain/models/organization.dart';
import 'package:gate_reco_app/features/auth/domain/models/user.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/create_gate_entry_request.dart';
import 'package:gate_reco_app/features/gate_entry/data/waiting_entries_store.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/controllers/waiting_entries_controller.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/gate_entry_form_page.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/waiting_entries_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The server at the end of a bad line. It stores a save once per id, as the real
/// one does since migration 373 ([old]: as before, a second one is a duplicate).
class _Server implements HttpClientAdapter {
  /// What happens to a save: 'down' it never arrives, 'lost' it is stored and
  /// the answer does not come back, or an HTTP status with this body.
  Object? line;
  bool old = false;
  String? refuses;
  String? refusesPhoto;
  String? sheetUsed;

  /// A save is answered only once this is done.
  Completer<void>? holds;

  final stored = <Map<String, dynamic>>[];
  final sent = <Map<String, dynamic>>[];
  final photos = <String>[];
  final givenBack = <String>[];

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
  ResponseBody _no(int status, String message, [Object? details]) =>
      _json(status, {'success': false, 'message': message, 'error': {'message': message, 'details': details}});
  ResponseBody _ok(Object? data) => _json(200, {'success': true, 'message': '', 'data': data});

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    final path = options.path;
    final down = DioException.connectionError(requestOptions: options, reason: 'XMLHttpRequest onError');
    if (path.endsWith('/give-back')) givenBack.add(path);
    if (options.method == 'POST' && path == '/gate-entries') {
      final save = jsonDecode(jsonEncode(options.data)) as Map<String, dynamic>;
      sent.add(save);
      await holds?.future;
      final line = this.line;
      if (line == 'down') throw down;
      if (line is (int, Object?)) return line.$2 is String ? ResponseBody.fromString(line.$2! as String, line.$1) : _json(line.$1, line.$2!);
      if (refuses != null) return _no(409, refuses!);
      var entry = stored.where((e) => !old && e['clientSaveId'] == save['clientSaveId']).firstOrNull;
      final no = save['invoiceEntries'][0]['challanNo'];
      if (entry == null) {
        if (stored.any((e) => e['challanNo'] == no)) return _no(409, 'Invoice/Challan $no has already been entered (gate entry GE-1).');
        stored.add(entry = {
          'id': 'e${stored.length + 1}', 'gateEntryNo': 'GE-${stored.length + 1}', 'gateMovement': 'in', 'challanNo': no, //
          'vehicleNo': save['vehicleNumber'], 'vendorName': save['vendorName'], 'transporterName': '', 'items': [],
          'status': 'inward_created', 'countSheetNo': sheetUsed ?? '00010', 'clientSaveId': save['clientSaveId'],
          'gateTimestamp': '2026-12-31T05:00:00.000Z',
        });
      }
      if (line == 'lost') throw DioException.receiveTimeout(timeout: const Duration(seconds: 15), requestOptions: options);
      return _ok([entry]);
    }
    if (line != null) throw down;
    if (path.endsWith('/attachments')) {
      if (refusesPhoto != null) return _no(400, refusesPhoto!);
      photos.add(path);
      return _ok({'id': 'p${photos.length}', 'fileName': 'x.pdf'});
    }
    if (path == '/gate-entries/count-sheets/reserve') return _ok({'id': 's10', 'countSheetNo': '00010'});
    if (path.startsWith('/gate-entries/challan-unique')) {
      return _ok({'challanNo': '', 'isUnique': true});
    }
    if (path.startsWith('/gate-entries/e')) return _ok({...stored.first, 'attachments': const []});
    return _ok(const []);
  }

  @override
  void close({bool force = false}) {}
}

Authenticated _guard(String id, {String org = 'o1'}) => Authenticated(
      user: User(id: id, employeeCode: id, fullName: 'Guard $id', email: '', role: 'gate_security', organizationId: org, isActive: true),
      organization: Organization(id: org, code: org, name: org, isActive: true),
      role: UserRole.gateSecurity,
    );

class _Session extends SessionController {
  _Session(this.first);
  final SessionState first;
  @override
  SessionState build() => first;
  void become(SessionState s) => state = s;
  @override
  Future<void> logout() async => state = const Unauthenticated();
}

class _Status extends ApprovalStatusController {
  @override
  ApprovalStatus build() => const ApprovalStatus(enabled: false, known: true);
  @override
  Future<void> refresh() async {}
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

const _request = CreateGateEntryRequest(
  gateMovement: 'in',
  vendorCode: 'V1',
  vendorName: 'Acme',
  vehicleNo: 'MH12AB1234',
  driverContactNo: '9000000000',
  transporterName: 'Local',
  lrNumber: 'LR1',
  remark: 'Fragile',
  countSheetId: 's10',
  noOfLineItems: 2,
  invoiceEntries: [
    CreateGateEntryInvoiceEntryRequest(
        challanNo: '778812', documentDate: '2026-12-30', poNumber: 'P1', partNumber: 'M1', quantity: 5, uom: 'KG'),
    CreateGateEntryInvoiceEntryRequest(
        challanNo: '9001', documentDate: '2026-12-30', poNumber: '', partNumber: 'M2', quantity: 0, uom: 'EA', vendorCode: 'V2', vendorName: 'Beta'),
  ],
);

void main() {
  late _Server server;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
  });

  List<Override> overrides(SessionState session) => [
        dioProvider.overrideWithValue(Dio(BaseOptions(baseUrl: 'https://api.test'))..httpClientAdapter = server),
        sessionControllerProvider.overrideWith(() => _Session(session)),
        approvalStatusProvider.overrideWith(_Status.new),
        permissionsProvider.overrideWithValue(const Permissions({'gate_entry.create'})),
      ];

  /// The app, opened by [session]; closing it leaves only the storage.
  Future<ProviderContainer> app(SessionState session) async {
    final container = ProviderContainer(overrides: overrides(session));
    container.listen(waitingEntriesProvider, (_, __) {});
    await pumpEventQueue();
    return container;
  }

  WaitingEntriesController of(ProviderContainer c) => c.read(waitingEntriesProvider.notifier);
  Future<List<WaitingEntry>> onDevice() => WaitingEntriesStore().all();

  group('no answer', () {
    test('the entry is kept, sent again under its id after the app was closed, and stored once', () async {
      server.line = 'lost';
      final first = await app(_guard('g1'));
      final result = await of(first).save(_request, saveId: 'id-1');
      expect(result, isA<EntryUnanswered>().having((r) => r.kept, 'kept', isTrue));
      expect(server.stored, hasLength(1), reason: 'it had arrived');
      first.dispose();

      server.line = null;
      final again = await app(_guard('g1'));
      addTearDown(again.dispose);
      expect(server.sent.map((s) => s['clientSaveId']), ['id-1', 'id-1']);
      expect(server.stored, hasLength(1));
      final entry = again.read(waitingEntriesProvider).mine.single;
      expect(entry.status, WaitingStatus.sent);
      expect(entry.entryNo, 'GE-1');
    });

    test('it says how long it waited, so that it keeps its time', () async {
      final store = WaitingEntriesStore();
      await store.keep(WaitingEntry(
          id: 'id-1', userId: 'g1', userName: '', orgId: 'o1', request: _request,
          savedAt: DateTime.now().subtract(const Duration(hours: 2))));
      final c = await app(_guard('g1'));
      addTearDown(c.dispose);
      expect(server.sent.single['waitedSeconds'], closeTo(7200, 5));
    });

    for (final (what, answer) in [
      ('a gateway page', (502, '<html>Bad gateway</html>')),
      ('the page of a Wi-Fi sign-in', (200, '<html>Welcome</html>')),
      ('a server in trouble', (500, {'success': false, 'message': 'Failed to create gate entry header.'})),
      ('a session that ran out', (401, {'success': false, 'message': 'Unauthorized'})),
      ('the first one still at work', (409, {'success': false, 'message': 'Wait', 'error': {'message': 'Wait', 'details': {'code': 'SAVE_IN_PROGRESS'}}})),
    ]) {
      test('$what is no refusal: it waits', () async {
        server.line = answer;
        final c = await app(_guard('g1'));
        addTearDown(c.dispose);
        expect(await of(c).save(_request, saveId: 'id-1'), isA<EntryUnanswered>());
        expect((await onDevice()).single.status, WaitingStatus.waiting);
        server.line = null;
        await of(c).sendNow();
        expect(c.read(waitingEntriesProvider).mine.single.status, WaitingStatus.sent);
      });
    }

    test('its photo waits with it and follows it', () async {
      server.line = 'down';
      final first = await app(_guard('g1'));
      await of(first).save(_request, saveId: 'id-1', photoName: 'invoice.pdf', photoBytes: [1, 2, 3]);
      first.dispose();
      expect(server.photos, isEmpty);
      server.line = null;
      final again = await app(_guard('g1'));
      addTearDown(again.dispose);
      await pumpEventQueue();
      expect(server.photos, ['/gate-entries/e1/attachments']);
      expect(again.read(waitingEntriesProvider).mine.single.hasWork, isFalse);
      expect(await WaitingEntriesStore().photo('id-1'), isNull, reason: 'it takes no more room');
    });
  });

  test('one that the server cannot store does not hold up the next', () async {
    final c = await app(_guard('g1'));
    addTearDown(c.dispose);
    server.line = 'down';
    await of(c).save(_request, saveId: 'id-1');
    await of(c).save(_request, saveId: 'id-2');
    server
      ..sent.clear()
      ..line = (500, {'success': false, 'message': 'Broken'});
    await of(c).sendNow();
    expect(server.sent.map((s) => s['clientSaveId']), ['id-1', 'id-2']);
    expect(c.read(waitingEntriesProvider).mine.map((e) => e.problem), ['Broken', 'Broken']);
    // A line that is down is asked once.
    server
      ..sent.clear()
      ..line = 'down';
    await of(c).sendNow();
    expect(server.sent, hasLength(1));
  });

  test('the app is closed while a corrected entry is sent: its photo still follows', () async {
    await WaitingEntriesStore().keep(WaitingEntry(
        id: 'id-1', userId: 'g1', userName: '', orgId: 'o1', savedAt: DateTime.now(),
        request: _request, status: WaitingStatus.refused, problem: 'No', photoName: 'invoice.pdf'));
    await WaitingEntriesStore().keepPhoto('id-1', [1, 2, 3]);
    final first = await app(_guard('g1'));
    server.holds = Completer(); // No answer before the app is closed.
    unawaited(of(first).save(_request, saveId: 'id-1', photoName: 'invoice.pdf', photoBytes: [1, 2, 3]));
    await pumpEventQueue();
    expect((await onDevice()).single.isWaiting, isTrue);

    server.holds = null;
    final again = await app(_guard('g1'));
    addTearDown(again.dispose);
    await pumpEventQueue();
    expect(server.stored, hasLength(1));
    expect(server.photos, hasLength(1));
  });

  test('a photo the server does not take is not sent for ever, and is told', () async {
    server
      ..line = 'down'
      ..refusesPhoto = 'Unsupported file type: image/tiff';
    final c = await app(_guard('g1'));
    addTearDown(c.dispose);
    await of(c).save(_request, saveId: 'id-1', photoName: 'a.tif', photoBytes: [1]);
    server.line = null;
    await of(c).sendNow();
    final entry = c.read(waitingEntriesProvider).mine.single;
    expect(entry.status, WaitingStatus.sent);
    expect(entry.hasWork, isFalse);
    expect(entry.photoProblem, 'Unsupported file type: image/tiff');
  });

  test('answered at once, nothing stays on the device', () async {
    final c = await app(_guard('g1'));
    addTearDown(c.dispose);
    expect(await of(c).save(_request, saveId: 'id-1'), isA<EntryStored>());
    await pumpEventQueue();
    expect(await onDevice(), isEmpty);
    expect(c.read(waitingEntriesProvider).mine, isEmpty);
  });

  test('an entry belongs to who saved it: nobody else sends it, a colleague is told of it', () async {
    server.line = 'down';
    final first = await app(_guard('g1'));
    await of(first).save(_request, saveId: 'id-1');
    first.dispose();
    server
      ..line = null
      ..sent.clear();

    final colleague = await app(_guard('g2'));
    expect(colleague.read(waitingEntriesProvider).mine, isEmpty);
    expect(colleague.read(waitingEntriesProvider).others.single.userName, 'Guard g1');
    colleague.dispose();
    final stranger = await app(_guard('g3', org: 'o2'));
    expect(stranger.read(waitingEntriesProvider).others, isEmpty);
    stranger.dispose();
    expect(server.sent, isEmpty);

    final owner = await app(_guard('g1'));
    addTearDown(owner.dispose);
    expect(server.stored, hasLength(1));
  });

  test('a server that does not know the id refuses the second one: stored once, and it says why', () async {
    server
      ..old = true
      ..line = 'lost';
    final c = await app(_guard('g1'));
    addTearDown(c.dispose);
    await of(c).save(_request, saveId: 'id-1');
    server.line = null;
    await of(c).sendNow();
    expect(server.stored, hasLength(1));
    final entry = c.read(waitingEntriesProvider).mine.single;
    expect(entry.status, WaitingStatus.refused);
    expect(entry.problem, contains('GE-1'));
  });

  test('what is kept is the whole entry', () {
    final back = CreateGateEntryRequest.fromJson(jsonDecode(jsonEncode(_request.toJson())) as Map<String, dynamic>);
    expect(back.toJson(), _request.toJson());
    expect(newSaveId(), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect({for (var i = 0; i < 100; i++) newSaveId()}, hasLength(100));
  });

  testWidgets('the app cannot open without the server: it says what it keeps', (t) async {
    await t.runAsync(() async {
      server.line = 'down';
      final c = await app(_guard('g1'));
      await of(c).save(_request, saveId: 'id-1');
      c.dispose();
    });
    await t.pumpWidget(ProviderScope(
      overrides: overrides(const SessionRestoring(unreachable: true)),
      child: const MaterialApp(home: SessionCheck(child: Text('App'))),
    ));
    await t.runAsync(pumpEventQueue);
    await t.pump();
    expect(find.text('1 gate entry is kept on this device and is sent then. Do not enter it again.'), findsOneWidget);
  });

  group('the guard', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> open(WidgetTester t, {SessionState? as}) async {
      t.view.physicalSize = const Size(900, 2800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      FilePicker.platform = _Files();
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: overrides(as ?? _guard('g1')),
        child: MaterialApp(
          home: WaitingEntriesBar(
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  appBar: AppBar(actions: const [LogoutAction()]),
                  body: TextButton(
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const GateEntryFormPage())),
                    child: const Text('Open the form'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await settle(t);
    }

    Future<void> fill(WidgetTester t, {String invoice = '778812'}) async {
      await t.tap(find.text('Open the form'));
      await settle(t);
      Future<void> type(String label, String v) => t.enterText(find.widgetWithText(TextFormField, label), v);
      await type('Invoice/Challan Number', invoice);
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

    Future<void> press(WidgetTester t, String label) async {
      final button = find.text(label).last;
      await t.ensureVisible(button);
      await t.pump();
      await t.tap(button);
      await settle(t);
    }

    testWidgets('is told that it is kept, sees it wait, and sees it arrive', (t) async {
      await open(t);
      await fill(t);
      server.line = 'down';
      await press(t, 'Confirm & Print Gate Pass');
      expect(find.textContaining('is saved on this device'), findsOneWidget);
      expect(find.textContaining('do not enter it again'), findsOneWidget);
      expect(find.text('Open the form'), findsOneWidget, reason: 'the next vehicle can be entered');
      expect(find.text('1 gate entry waiting to be sent.'), findsOneWidget);
      expect(server.givenBack, isEmpty, reason: 'its count sheet number is on paper');

      await press(t, 'View');
      expect(find.textContaining('Waiting to be sent. The server did not answer.'), findsOneWidget);
      expect(find.textContaining('Count Sheet No. 00010'), findsOneWidget);
      expect(find.text('Print gate pass'), findsNothing, reason: 'it has no number yet');

      server
        ..line = null
        ..sheetUsed = '00012';
      await press(t, 'Send now');
      expect(find.text('Saved as GE-1. Count Sheet No. 00012. 00010 was already used: write 00012 on the paper.'), findsOneWidget);
      expect(find.text('Print gate pass'), findsOneWidget);
      await press(t, 'Done');
      expect(find.text('Everything is on the server.'), findsOneWidget);
      expect(await t.runAsync(onDevice), isEmpty);
    });

    testWidgets('it is sent by itself once the line is back', (t) async {
      await open(t);
      await fill(t);
      server.line = 'down';
      await press(t, 'Confirm Gate Entry');
      server.line = null;
      await t.pump(const Duration(seconds: 10));
      await settle(t);
      expect(server.stored, hasLength(1));
      expect(find.text('1 gate entry has arrived.'), findsOneWidget);
    });

    testWidgets('the next vehicle does not get its count sheet number, nor its invoice', (t) async {
      await open(t);
      await fill(t);
      server.line = (502, '<html/>'); // Only saves fail: the number can be asked for.
      await press(t, 'Confirm Gate Entry');
      server.line = null;
      await t.tap(find.text('Open the form'));
      await settle(t);
      expect(find.text('00010'), findsNothing);
      expect(find.text('Assigned when you save'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextFormField, 'Invoice/Challan Number'), '778812');
      await t.tap(find.widgetWithText(TextFormField, 'LR Number'));
      await settle(t);
      expect(find.text('Saved already. It is waiting to be sent.'), findsOneWidget);
    });

    testWidgets('leaving the form while it is being saved: kept all the same, with its number', (t) async {
      await open(t);
      await fill(t);
      server
        ..holds = Completer()
        ..line = 'down';
      final button = find.text('Confirm Gate Entry').last;
      await t.ensureVisible(button);
      await t.pump();
      await t.tap(button);
      await settle(t);
      expect(server.sent, hasLength(1));
      Navigator.of(t.element(find.byType(GateEntryFormPage))).pop();
      await settle(t);
      server.holds!.complete();
      await settle(t);
      expect(find.text('1 gate entry waiting to be sent.'), findsOneWidget);
      expect(server.givenBack, isEmpty, reason: 'the next vehicle would get the same number');
    });

    testWidgets('refused at once: the form stays, with the server\'s reason', (t) async {
      await open(t);
      await fill(t);
      server.refuses = 'Enter the material number for invoice 778812.';
      await press(t, 'Confirm Gate Entry');
      expect(find.text('Not saved. Enter the material number for invoice 778812.'), findsOneWidget);
      expect(find.text('Open the form').hitTestable(), findsNothing);
      expect(await t.runAsync(onDevice), isEmpty);
      server.refuses = null;
      await press(t, 'Confirm Gate Entry');
      expect(server.sent.map((s) => s['clientSaveId']).toSet(), hasLength(1));
      expect(server.stored, hasLength(1));
      await press(t, 'Not now'); // Printing the count sheet, as ever.
      expect(find.text('Open the form').hitTestable(), findsOneWidget);
    });

    testWidgets('refused later: sees why, and corrects it without typing it again', (t) async {
      final store = WaitingEntriesStore();
      await t.runAsync(() async {
        await store.keep(WaitingEntry(
            id: 'id-1', userId: 'g1', userName: '', orgId: 'o1', savedAt: DateTime.now().subtract(const Duration(hours: 1)),
            request: _request, sheetNo: '00010', photoName: 'invoice.pdf'));
        await store.keepPhoto('id-1', [1, 2, 3]);
      });
      server.refuses = 'Invoice/Challan 778812 has already been entered for vendor V1 (gate entry GE-9).';
      await open(t);
      expect(find.text('1 gate entry was refused by the server: correct it.'), findsOneWidget);
      await press(t, 'View');
      expect(find.textContaining('(gate entry GE-9)'), findsOneWidget);
      await press(t, 'Correct');

      String typed(String label) => t.widget<TextFormField>(find.widgetWithText(TextFormField, label)).controller!.text;
      expect(find.text('Correct Gate Entry'), findsOneWidget);
      expect(find.text('00010'), findsOneWidget);
      expect(typed('Vehicle Number'), 'MH12AB1234');
      expect(typed('Remark (optional)'), 'Fragile');
      expect(typed('Challan Number 2'), '9001');
      expect(find.text('Beta (V2)'), findsWidgets);
      expect(find.text('invoice.pdf'), findsOneWidget);

      server.refuses = null;
      await t.enterText(find.widgetWithText(TextFormField, 'Invoice/Challan Number'), '778813');
      await press(t, 'Confirm Gate Entry');
      await press(t, 'Not now');
      final saved = server.sent.last;
      expect(saved['clientSaveId'], 'id-1');
      expect(saved['waitedSeconds'], closeTo(3600, 60), reason: 'the vehicle came when it came');
      expect([for (final i in saved['invoiceEntries'] as List) (i['challanNo'], i['quantity'], i['uom'], i['vendorCode'])],
          [('778813', 5, 'KG', null), ('9001', 0, 'EA', 'V2')]);
      expect(server.photos, hasLength(1));
      expect(await t.runAsync(onDevice), isEmpty);
    });

    testWidgets('signing out with an entry waiting asks first', (t) async {
      await open(t);
      await fill(t);
      server.line = 'down';
      await press(t, 'Confirm Gate Entry');
      await t.tap(find.byTooltip('Logout'));
      await settle(t);
      expect(find.text('1 gate entry is not sent yet'), findsOneWidget);
      await press(t, 'Stay');
      expect(find.text('1 gate entry waiting to be sent.'), findsOneWidget);
      await t.tap(find.byTooltip('Logout'));
      await settle(t);
      await press(t, 'Log out');
      expect(find.textContaining('waiting to be sent'), findsNothing);
      expect(await t.runAsync(onDevice), hasLength(1), reason: 'it is still there');
    });
  });
}
