import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/session_controller.dart';
import 'package:gate_reco_app/core/auth/session_state.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';
import 'package:gate_reco_app/core/network/api_response.dart';
import 'package:gate_reco_app/features/auth/domain/models/organization.dart';
import 'package:gate_reco_app/features/auth/domain/models/user.dart';
import 'package:gate_reco_app/features/gate_entry/data/gate_entry_repository_impl.dart';
import 'package:gate_reco_app/features/gate_entry/domain/gate_entry_repository.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/attachment.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/gate_entry_detail_page.dart';
import 'package:gate_reco_app/features/warehouse/domain/models/warehouse_gate_entry.dart';
import 'package:gate_reco_app/features/warehouse/presentation/controllers/warehouse_providers.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

const _photoUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAIAAAA7ljmRAAAAEElEQVR4nGNocFCAIwacHADRZwqBZaYHGAAAAABJRU5ErkJggg==';

class _Gate implements GateEntryRepository {
  var photos = <AttachmentInfo>[];
  Completer<void>? listing;
  String? url = _photoUrl;
  final asked = <String>[];

  @override
  Future<ApiResponse<GateEntry>> getGateEntry(String id) async => ApiResponse(
      success: true,
      message: '',
      data: const GateEntry(
        id: 'e1', gateEntryNo: 'GE-1', gateMovement: GateMovement.inMovement, challanNo: '778812', //
        transporterName: 'Local', vehicleNo: 'MH12AB1234', vendorName: 'Acme Ltd', items: [],
      ));
  @override
  Future<({bool exempt, String? reason})> getGrnExemptState(String id) async => (exempt: false, reason: null);
  @override
  Future<ApiResponse<List<AttachmentInfo>>> getAttachments(String id) async {
    await listing?.future;
    return ApiResponse(success: true, message: '', data: photos);
  }

  @override
  Future<ApiResponse<String>> getAttachmentUrl(String id, String attachmentId) async {
    asked.add('$id/$attachmentId');
    final found = url;
    return ApiResponse(success: found != null, message: found == null ? 'offline' : '', data: found);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Session extends SessionController {
  _Session(this.role);
  final UserRole role;
  @override
  SessionState build() => Authenticated(
      user: User(
          id: 'u1', organizationId: 'o1', employeeCode: null, fullName: 'Trial', email: 't@t.local', role: role.name, isActive: true),
      organization: const Organization(id: 'o1', code: 'TRY', name: 'Trial', isActive: true),
      role: role);
}

class _Browser extends UrlLauncherPlatform {
  final opened = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

void main() {
  late _Gate gate;
  late _Browser browser;
  setUp(() {
    gate = _Gate();
    UrlLauncherPlatform.instance = browser = _Browser();
  });

  // Pictures are read by the real engine, outside the clock of the test.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t, {UserRole role = UserRole.gateSecurity}) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        gateEntryRepositoryProvider.overrideWithValue(gate),
        sessionControllerProvider.overrideWith(() => _Session(role)),
        permissionsProvider.overrideWithValue(const Permissions({})),
        warehouseGateEntryDetailProvider.overrideWith((ref, id) async => WarehouseGateEntryDetail.fromJson({
              'id': id,
              'challanNo': '778812',
              'attachments': [
                for (final p in gate.photos) {'id': p.id, 'fileName': p.fileName}
              ],
            })),
      ],
      child: const MaterialApp(home: GateEntryDetailPage(entryId: 'e1')),
    ));
    await settle(t);
  }

  Finder photo(String name) => find.byTooltip('Open $name');

  for (final role in [UserRole.gateSecurity, UserRole.admin, UserRole.warehouseExecutive]) {
    testWidgets('the entry shows its photo, and full size when tapped (${role.name})', (t) async {
      gate.photos = [AttachmentInfo(id: 'a1', fileName: 'IMG_1.jpg')];
      await open(t, role: role);
      expect(gate.asked, ['e1/a1']);
      expect(find.descendant(of: photo('IMG_1.jpg'), matching: find.byType(Image)), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'it is there');

      await t.tap(photo('IMG_1.jpg'));
      await settle(t);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('IMG_1.jpg'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await settle(t);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(gate.asked, hasLength(1), reason: 'not fetched twice');
    });
  }

  testWidgets('the photo opens outside the app too, to save or print it', (t) async {
    gate.photos = [AttachmentInfo(id: 'a1', fileName: 'IMG_1.jpg')];
    await open(t);
    await t.tap(photo('IMG_1.jpg'));
    await settle(t);
    gate.url = 'https://files.test/fresh';
    await t.tap(find.byTooltip('Open in browser'));
    await settle(t);
    expect(browser.opened, ['https://files.test/fresh'], reason: 'a link lives ten minutes: a new one');
  });

  testWidgets('a PDF is named, and opens outside the app', (t) async {
    gate
      ..photos = [AttachmentInfo(id: 'a2', fileName: 'Challan.PDF')]
      ..url = 'https://files.test/challan';
    await open(t);
    expect(find.text('Challan.PDF'), findsOneWidget);
    expect(gate.asked, isEmpty);
    await t.tap(photo('Challan.PDF'));
    await settle(t);
    expect(browser.opened, ['https://files.test/challan']);
  });

  testWidgets('a photo that cannot be loaded says so, and can be tried again', (t) async {
    gate
      ..photos = [AttachmentInfo(id: 'a1', fileName: 'IMG_1.jpg')]
      ..url = null;
    await open(t);
    expect(find.textContaining('Not loaded'), findsOneWidget);
    gate.url = _photoUrl;
    await t.tap(find.textContaining('Not loaded'));
    await settle(t);
    expect(find.textContaining('Not loaded'), findsNothing);
    expect(photo('IMG_1.jpg'), findsOneWidget);
  });

  testWidgets('so does one whose link does not work', (t) async {
    gate
      ..photos = [AttachmentInfo(id: 'a1', fileName: 'IMG_1.jpg')]
      ..url = 'https://files.test/gone'; // Every request of a widget test gets a 400.
    await open(t);
    expect(find.textContaining('Not loaded'), findsOneWidget);
  });

  testWidgets('no photos: no section', (t) async {
    await open(t);
    expect(find.text('778812'), findsWidgets);
    expect(find.text('Photos'), findsNothing);
  });

  testWidgets('the entry is there before its photos are', (t) async {
    gate
      ..photos = [AttachmentInfo(id: 'a1', fileName: 'IMG_1.jpg')]
      ..listing = Completer<void>();
    await open(t);
    expect(find.text('778812'), findsWidgets);
    expect(photo('IMG_1.jpg'), findsNothing);
    gate.listing!.complete();
    await settle(t);
    expect(photo('IMG_1.jpg'), findsOneWidget);
  });
}
