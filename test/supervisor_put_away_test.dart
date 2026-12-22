import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';
import 'package:gate_reco_app/core/routing/app_router.dart';
import 'package:gate_reco_app/features/put_away/domain/put_away_models.dart';
import 'package:gate_reco_app/features/supervisor/domain/supervisor_models.dart';

void main() {
  test('the two new roles come from the server names and land on their own screen', () {
    expect(UserRole.fromApi('supervisor'), UserRole.supervisor);
    expect(UserRole.fromApi('put_away'), UserRole.putAway);
    expect(UserRole.supervisor.isAdminOrWarehouseManager, isFalse);
    Permissions of(UserRole r) => Permissions(kRoleDefaults[r]!);
    expect(homeFor(of(UserRole.supervisor)), '/app/supervisor');
    expect(homeFor(of(UserRole.putAway)), '/app/put-away');
    expect(homeFor(of(UserRole.gateSecurity)), '/app/dashboard');
    expect(homeFor(of(UserRole.admin)), '/app/dashboard');
    expect(homeFor(const Permissions({})), '/app/no-access');
    // Put Away given the main screens by an admin: the dashboard.
    expect(homeFor(Permissions({...kRoleDefaults[UserRole.putAway]!, 'screens.gate'})), '/app/dashboard');
  });

  test('supervisor sheet: dock state and invoices with their checks', () {
    final s = SupervisorSheet.fromJson({
      'countSheetNo': '00012',
      'vehicleNo': 'MH12AB1234',
      'invoices': [
        {
          'entryId': 'e1', 'gateEntryNo': 'GE-1', 'invoiceNo': 'INV1', 'status': 'accepted', 'putAway': 10,
          'items': [{'materialCode': 'K1', 'qty': 50, 'uom': 'NOS'}],
        },
        {'entryId': 'e2', 'gateEntryNo': 'GE-2', 'invoiceNo': 'INV2', 'status': 'on_hold', 'remark': 'damaged', 'items': []},
        {'entryId': 'e3', 'gateEntryNo': 'GE-3', 'status': null, 'items': []},
      ],
      'accepted': 1, 'onHold': 1, 'pending': 1,
      'gateInAt': '2026-12-01T04:00:00Z',
      'dockInAt': '2026-12-01T04:30:00Z',
    });
    expect(s.invoices, 3);
    expect([for (final i in s.lines) i.status], [InvoiceCheck.accepted, InvoiceCheck.onHold, InvoiceCheck.pending]);
    expect(s.lines.first.totalQty, 50);
    expect(s.canDockIn, isFalse);
    expect(s.canDockOut, isTrue);
    expect(s.allAccepted, isFalse);
  });

  test('put away rows: a location each, qty above 0, never above what is left', () {
    PlaceInput p(String l, double? q) => PlaceInput(location: l, qty: q);
    expect(checkPlaces([], 50), 'Add at least one location.');
    expect(checkPlaces([p('', 5)], 50), 'Every row needs a location.');
    expect(checkPlaces([p('A', 5), p('a', 5)], 50), 'Location A is listed twice.');
    expect(checkPlaces([p('A', 0)], 50), 'Qty for A must be more than 0.');
    expect(checkPlaces([p('A', 10), p('B', 41)], 50), 'These add up to 51; only 50 is left.');
    expect(checkPlaces([p('A', 10), p('B', 40)], 50), isNull);
    expect(p(' b-07 ', 40).toJson(), {'location': 'B-07', 'qty': 40.0, 'suggested': false});
  });

  test('put away line with its stickers, and LX02 suggestions', () {
    final l = PutAwayLine.fromJson({
      'entryId': 'e1', 'countSheetNo': '00012', 'materialCode': 'K204421', 'qty': 50, 'putAway': 50, 'balance': 0,
      'locations': [
        {'id': 'p1', 'location': 'A-01', 'qty': 10, 'token': 'VQD1x', 'shortCode': 'ABCDEF', 'printCount': 1, 'seq': 1, 'of': 2},
        {'id': 'p2', 'location': 'B-07', 'qty': 40, 'token': 'VQD1y', 'shortCode': 'GHIJKL', 'printCount': 0, 'seq': 2, 'of': 2,
          'usedAt': '2026-12-01T10:00:00Z', 'usedRef': 'DC-9'},
      ],
    });
    expect(l.done, isTrue);
    expect([for (final p in l.locations) '${p.location}:${p.qty}:${p.seq}/${p.of}:${p.used}'], ['A-01:10.0:1/2:false', 'B-07:40.0:2/2:true']);

    final s = PutAwaySuggestions.fromJson({
      'lx02': {'takenAt': '2026-12-01T00:30:00Z', 'filename': 'LX02.xlsx'},
      'locations': [{'location': 'B-07-01', 'storageType': 'I02', 'qty': 120, 'available': 100, 'usable': true}],
      'recent': [{'location': 'C-1', 'qty': 5}],
    });
    expect(s.lx02File, 'LX02.xlsx');
    expect(s.locations.single.available, 100);
    expect(s.recent.single, ('C-1', 5.0));
  });
}
