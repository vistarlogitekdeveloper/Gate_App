// Vehicle tracking dashboard (server: GET /vehicle-tracking/dashboard,
// migration 294). Trips per vehicle and period, steps against their targets,
// occupancy and utilization.
//
// Utilization = (hours available / actual trip time) / (hours available /
// target trip time) = target trip time / average actual trip time.
// Occupancy = engaged hours (completed trips) / hours available.

double? _d(Object? v) => v is num ? v.toDouble() : (v == null ? null : double.tryParse(v.toString()));
int? _i(Object? v) => v is num ? v.round() : (v == null ? null : int.tryParse(v.toString()));
int _n(Object? v) => _i(v) ?? 0;
String _s(Object? v) => v?.toString() ?? '';
List<Map<String, dynamic>> _list(Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

enum VttGroupBy { day, week, month, year }

extension VttGroupByX on VttGroupBy {
  String get label => switch (this) {
        VttGroupBy.day => 'Day',
        VttGroupBy.week => 'Week',
        VttGroupBy.month => 'Month',
        VttGroupBy.year => 'Year',
      };
}

VttGroupBy vttGroupByOf(String? s) => VttGroupBy.values.firstWhere((g) => g.name == s, orElse: () => VttGroupBy.day);

/// The figures of a vehicle or the fleet over a period.
class VttFigures {
  const VttFigures({
    required this.trips,
    required this.completed,
    required this.open,
    this.tripsPerDay,
    this.avgTripMinutes,
    this.minTripMinutes,
    this.maxTripMinutes,
    this.engagedHours,
    this.hoursAvailable,
    this.idleHours,
    this.occupancyPercent,
    this.targetTripMinutes,
    this.utilizationPercent,
    this.onTimePercent,
  });
  final int trips;
  final int completed;
  final int open;
  final double? tripsPerDay;
  final int? avgTripMinutes;
  final int? minTripMinutes;
  final int? maxTripMinutes;
  final double? engagedHours;
  final double? hoursAvailable;
  final double? idleHours;
  final double? occupancyPercent;
  final int? targetTripMinutes;
  final double? utilizationPercent;
  final double? onTimePercent;

  factory VttFigures.fromJson(Map<String, dynamic> j) => VttFigures(
        trips: _n(j['trips']),
        completed: _n(j['completed']),
        open: _n(j['open']),
        tripsPerDay: _d(j['tripsPerDay']),
        avgTripMinutes: _i(j['avgTripMinutes']),
        minTripMinutes: _i(j['minTripMinutes']),
        maxTripMinutes: _i(j['maxTripMinutes']),
        engagedHours: _d(j['engagedHours']),
        hoursAvailable: _d(j['hoursAvailable']),
        idleHours: _d(j['idleHours']),
        occupancyPercent: _d(j['occupancyPercent']),
        targetTripMinutes: _i(j['targetTripMinutes']),
        utilizationPercent: _d(j['utilizationPercent']),
        onTimePercent: _d(j['onTimePercent']),
      );
}

class VttPeriod {
  const VttPeriod({required this.key, required this.label, required this.days});
  final String key;
  final String label;
  final int days;
}

class VttTrendPoint {
  const VttTrendPoint({required this.key, required this.label, required this.figures});
  final String key;
  final String label;
  final VttFigures figures;
}

/// One vehicle in one period (the per-vehicle trend cells).
class VttVehiclePeriod {
  const VttVehiclePeriod({required this.key, required this.trips, this.avgTripMinutes, this.occupancyPercent, this.utilizationPercent});
  final String key;
  final int trips;
  final int? avgTripMinutes;
  final double? occupancyPercent;
  final double? utilizationPercent;
}

class VttDashVehicle {
  const VttDashVehicle({
    required this.vehicleId,
    required this.vehicleNo,
    this.category,
    required this.isActive,
    required this.hoursPerDay,
    required this.hoursPerDayIsDefault,
    this.categoryTargetTripMinutes,
    required this.figures,
    required this.periods,
  });
  final String vehicleId;
  final String vehicleNo;
  final String? category;
  final bool isActive;
  final double hoursPerDay;
  final bool hoursPerDayIsDefault;
  final int? categoryTargetTripMinutes;
  final VttFigures figures;
  final List<VttVehiclePeriod> periods;
}

class VttMilestone {
  const VttMilestone({
    required this.checkpointId,
    required this.checkpoint,
    this.site,
    required this.active,
    required this.steps,
    this.avgMinutes,
    this.avgTargetMinutes,
    required this.onTime,
    required this.nearTarget,
    required this.late,
    this.onTimePercent,
    required this.periods,
  });
  final String checkpointId;
  final String checkpoint;
  final String? site;
  final bool active;
  final int steps;
  final int? avgMinutes;
  final int? avgTargetMinutes;
  final int onTime;
  final int nearTarget;
  final int late;
  final double? onTimePercent;

  /// Per period: (steps, average minutes, % on time).
  final List<(String, int, int?, double?)> periods;
}

class VttDashboard {
  const VttDashboard({
    required this.from,
    required this.to,
    required this.groupBy,
    required this.daysSoFar,
    required this.defaultHoursPerDay,
    required this.truncated,
    required this.periods,
    required this.totals,
    required this.trend,
    required this.vehicles,
    required this.milestones,
  });
  final String from;
  final String to;
  final VttGroupBy groupBy;
  final int daysSoFar;
  final double defaultHoursPerDay;
  final bool truncated;
  final List<VttPeriod> periods;
  final VttFigures totals;
  final List<VttTrendPoint> trend;
  final List<VttDashVehicle> vehicles;
  final List<VttMilestone> milestones;

  factory VttDashboard.fromJson(Map<String, dynamic> j) => VttDashboard(
        from: _s(j['from']),
        to: _s(j['to']),
        groupBy: vttGroupByOf(j['groupBy']?.toString()),
        daysSoFar: _n(j['daysSoFar']),
        defaultHoursPerDay: _d(j['defaultHoursPerDay']) ?? 20,
        truncated: j['truncated'] == true,
        periods: _list(j['periods']).map((p) => VttPeriod(key: _s(p['key']), label: _s(p['label']), days: _n(p['days']))).toList(),
        totals: VttFigures.fromJson(j['totals'] is Map<String, dynamic> ? j['totals'] as Map<String, dynamic> : const {}),
        trend: _list(j['trend'])
            .map((p) => VttTrendPoint(key: _s(p['key']), label: _s(p['label']), figures: VttFigures.fromJson(p)))
            .toList(),
        vehicles: _list(j['vehicles'])
            .map((v) => VttDashVehicle(
                  vehicleId: _s(v['vehicleId']),
                  vehicleNo: _s(v['vehicleNo']),
                  category: v['category']?.toString(),
                  isActive: v['isActive'] != false,
                  hoursPerDay: _d(v['hoursPerDay']) ?? 0,
                  hoursPerDayIsDefault: v['hoursPerDayIsDefault'] == true,
                  categoryTargetTripMinutes: _i(v['categoryTargetTripMinutes']),
                  figures: VttFigures.fromJson(v),
                  periods: _list(v['periods'])
                      .map((p) => VttVehiclePeriod(
                            key: _s(p['key']),
                            trips: _n(p['trips']),
                            avgTripMinutes: _i(p['avgTripMinutes']),
                            occupancyPercent: _d(p['occupancyPercent']),
                            utilizationPercent: _d(p['utilizationPercent']),
                          ))
                      .toList(),
                ))
            .toList(),
        milestones: _list(j['milestones'])
            .map((m) => VttMilestone(
                  checkpointId: _s(m['checkpointId']),
                  checkpoint: _s(m['checkpoint']),
                  site: m['site']?.toString(),
                  active: m['active'] != false,
                  steps: _n(m['steps']),
                  avgMinutes: _i(m['avgMinutes']),
                  avgTargetMinutes: _i(m['avgTargetMinutes']),
                  onTime: _n(m['onTime']),
                  nearTarget: _n(m['nearTarget']),
                  late: _n(m['late']),
                  onTimePercent: _d(m['onTimePercent']),
                  periods: _list(m['periods'])
                      .map((p) => (_s(p['key']), _n(p['steps']), _i(p['avgMinutes']), _d(p['onTimePercent'])))
                      .toList(),
                ))
            .toList(),
      );
}

/// "85.5%" / "—".
String vttPercent(double? p) => p == null ? '—' : '${p == p.roundToDouble() ? p.toStringAsFixed(0) : p.toStringAsFixed(1)}%';

/// "12.5 h" / "—".
String vttHours(double? h) => h == null ? '—' : '${h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1)} h';

/// Green >= 85, amber 60-85, red < 60 (the Excel tracker's bands), null = no figure.
String? vttBand(double? p) => p == null ? null : p >= 85 ? 'green' : p >= 60 ? 'amber' : 'red';

/// The usual ranges: (label, from, to) for [today].
List<(String, DateTime, DateTime)> vttRangePresets(DateTime today) {
  final d = DateTime(today.year, today.month, today.day);
  final monday = d.subtract(Duration(days: d.weekday - 1));
  return [
    ('Today', d, d),
    ('This week', monday, d),
    ('This month', DateTime(d.year, d.month, 1), d),
    ('Last month', DateTime(d.year, d.month - 1, 1), DateTime(d.year, d.month, 0)),
    ('This year', DateTime(d.year, 1, 1), d),
  ];
}
