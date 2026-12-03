import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/features/vehicle_tracking/domain/vtt_dashboard.dart';

void main() {
  test('dashboard from the server: totals, vehicles, milestones', () {
    final d = VttDashboard.fromJson({
      'from': '2026-11-10',
      'to': '2026-11-11',
      'groupBy': 'day',
      'daysSoFar': 2,
      'defaultHoursPerDay': 20,
      'periods': [
        {'key': '2026-11-10', 'label': '10 Nov', 'days': 1},
        {'key': '2026-11-11', 'label': '11 Nov', 'days': 1},
      ],
      'totals': {'trips': 4, 'completed': 3, 'open': 1, 'avgTripMinutes': 130, 'utilizationPercent': 92.3, 'occupancyPercent': 10.8},
      'trend': [
        {'key': '2026-11-10', 'label': '10 Nov', 'trips': 2, 'completed': 2, 'open': 0},
      ],
      'vehicles': [
        {
          'vehicleId': 'v1', 'vehicleNo': 'MH04CP1433', 'category': 'Trailer', 'hoursPerDay': 10, 'hoursPerDayIsDefault': false,
          'trips': 2, 'completed': 2, 'open': 0, 'targetTripMinutes': 120, 'utilizationPercent': 80, 'occupancyPercent': 25,
          'periods': [
            {'key': '2026-11-10', 'trips': 2, 'avgTripMinutes': 150},
            {'key': '2026-11-11', 'trips': 0},
          ],
        },
      ],
      'milestones': [
        {
          'checkpointId': 'c2', 'checkpoint': 'Dock In', 'active': true, 'steps': 3, 'avgMinutes': 32, 'avgTargetMinutes': 30,
          'onTime': 2, 'nearTarget': 0, 'late': 1, 'onTimePercent': 66.7,
          'periods': [
            {'key': '2026-11-10', 'steps': 2, 'avgMinutes': 38, 'onTimePercent': 50},
          ],
        },
      ],
    });
    expect(d.groupBy, VttGroupBy.day);
    expect([d.totals.trips, d.totals.completed, d.totals.open, d.totals.avgTripMinutes], [4, 3, 1, 130]);
    expect(d.totals.utilizationPercent, 92.3);
    final v = d.vehicles.single;
    expect([v.vehicleNo, v.hoursPerDay, v.figures.utilizationPercent, v.figures.occupancyPercent], ['MH04CP1433', 10.0, 80.0, 25.0]);
    expect(v.periods.map((p) => p.trips), [2, 0]);
    final m = d.milestones.single;
    expect([m.checkpoint, m.steps, m.avgMinutes, m.onTimePercent], ['Dock In', 3, 32, 66.7]);
    expect(m.periods.single, ('2026-11-10', 2, 38, 50.0));
  });

  test('labels and bands', () {
    expect(vttPercent(80), '80%');
    expect(vttPercent(92.34), '92.3%');
    expect(vttPercent(null), '—');
    expect(vttHours(6.5), '6.5 h');
    expect([vttBand(90), vttBand(70), vttBand(10), vttBand(null)], ['green', 'amber', 'red', null]);
    final presets = vttRangePresets(DateTime(2026, 12, 3, 15));
    expect(presets.map((p) => p.$1), ['Today', 'This week', 'This month', 'Last month', 'This year']);
    expect(presets[1].$2, DateTime(2026, 11, 30), reason: 'week starts Monday');
    expect(presets[3].$2, DateTime(2026, 11, 1));
    expect(presets[3].$3, DateTime(2026, 11, 30));
  });
}
