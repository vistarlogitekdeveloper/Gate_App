import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/dashboard_chart.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../../reports/domain/services/report_export_service.dart';
import '../data/vtt_repository.dart';
import '../domain/vtt_dashboard.dart';
import '../domain/vtt_models.dart' show durationLabel;
import 'vtt_widgets.dart';
import '../../../core/ui/formatters.dart';

const _green = Color(0xFF2E7D32);
const _amber = Color(0xFFE65100);
const _red = Color(0xFFC62828);

Color? _bandColor(double? p) => switch (vttBand(p)) {
      'green' => _green,
      'amber' => _amber,
      'red' => _red,
      _ => null,
    };

/// What the per-vehicle trend table shows in each period.
enum _Cell { trips, avgTrip, utilization, occupancy }

/// Vehicle tracking dashboard (admins and warehouse managers): trips per
/// vehicle and period, each step against its target, utilization and
/// occupancy -- per day, week, month or year.
class VttDashboardView extends ConsumerStatefulWidget {
  const VttDashboardView({super.key});

  @override
  ConsumerState<VttDashboardView> createState() => _VttDashboardViewState();
}

class _VttDashboardViewState extends ConsumerState<VttDashboardView> {
  static final _day = AppDates.date;
  final _export = ReportExportService();

  late DateTime _from;
  late DateTime _to;
  String _preset = 'This month';
  VttGroupBy _groupBy = VttGroupBy.day;
  String? _vehicleId;
  _Cell _cell = _Cell.trips;
  bool _loading = true;
  bool _exporting = false;
  String? _error;
  VttDashboard? _data;
  /// Vehicle choices: those of the last dashboard for all vehicles.
  List<(String, String)> _vehicles = const [];
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _from = DateTime(now.year, now.month, 1);
    _to = DateTime(now.year, now.month, now.day);
    _load();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref
          .read(vttRepositoryProvider)
          .dashboard(from: _from, to: _to, groupBy: _groupBy, vehicleId: _vehicleId);
      if (!mounted || seq != _seq) return;
      setState(() {
        _data = data;
        if (_vehicleId == null) {
          _vehicles = [
            for (final v in data.vehicles) (v.vehicleId, '${v.vehicleNo}${v.category != null ? ' · ${v.category}' : ''}'),
          ];
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _error = vttError(e);
      });
    }
  }

  void _usePreset(String label, DateTime from, DateTime to) {
    final days = to.difference(from).inDays + 1;
    setState(() {
      _preset = label;
      _from = from;
      _to = to;
      _groupBy = days <= 1 ? VttGroupBy.day : days <= 31 ? VttGroupBy.day : VttGroupBy.month;
    });
    _load();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(start: _from, end: _to),
    );
    if (r == null) return;
    if (r.end.difference(r.start).inDays + 1 > 400) {
      if (mounted) vttSnack(context, 'Choose at most 400 days.', error: true);
      return;
    }
    setState(() {
      _preset = 'Custom';
      _from = r.start;
      _to = r.end;
    });
    _load();
  }

  String _dur(int? m) => m == null ? '—' : durationLabel(m);

  Future<void> _exportExcel() async {
    final d = _data;
    if (d == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      String fmt(DateTime x) => DateFormat('yyyyMMdd').format(x);
      await _export.exportTableToExcel(
        fileName: 'vehicle_dashboard_${fmt(_from)}_${fmt(_to)}.xlsx',
        sheetName: 'Vehicle dashboard',
        headers: [
          'Vehicle', 'Category', 'Trips', 'Completed', 'Open', 'Trips / day', 'Avg trip (min)', 'Min trip (min)',
          'Max trip (min)', 'Target trip (min)', 'Utilization %', 'Engaged hrs', 'Hours / day', 'Available hrs',
          'Occupancy %', 'On time %',
          for (final p in d.periods) 'Trips ${p.label}',
        ],
        rows: [
          for (final v in d.vehicles)
            [
              v.vehicleNo, v.category ?? '', v.figures.trips, v.figures.completed, v.figures.open, v.figures.tripsPerDay,
              v.figures.avgTripMinutes, v.figures.minTripMinutes, v.figures.maxTripMinutes, v.figures.targetTripMinutes,
              v.figures.utilizationPercent, v.figures.engagedHours, v.hoursPerDay, v.figures.hoursAvailable,
              v.figures.occupancyPercent, v.figures.onTimePercent,
              for (final p in v.periods) p.trips,
            ],
          [
            'All vehicles', '', d.totals.trips, d.totals.completed, d.totals.open, d.totals.tripsPerDay,
            d.totals.avgTripMinutes, d.totals.minTripMinutes, d.totals.maxTripMinutes, d.totals.targetTripMinutes,
            d.totals.utilizationPercent, d.totals.engagedHours, null, d.totals.hoursAvailable,
            d.totals.occupancyPercent, d.totals.onTimePercent,
            for (final p in d.trend) p.figures.trips,
          ],
        ],
      );
    } catch (e) {
      if (mounted) vttSnack(context, 'Could not export: ${vttError(e)}', error: true);
    }
    if (mounted) setState(() => _exporting = false);
  }

  @override
  Widget build(BuildContext context) {
    final mob = isMobile(context);
    final d = _data;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(mob ? 16 : 24, 16, mob ? 16 : 24, mob ? 96 : 24),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          _filters(mob),
          const SizedBox(height: 12),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            VttMessage(
              icon: Icons.error_outline,
              color: Theme.of(context).colorScheme.error,
              text: _error!,
              action: TextButton(onPressed: _load, child: const Text('Try again')),
            )
          else if (d != null) ...[
            if (d.truncated)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Too many trips: the first 20,000 are counted. Choose a shorter range.',
                    style: TextStyle(color: _amber, fontWeight: FontWeight.w700)),
              ),
            _kpis(d, mob),
            const SizedBox(height: 16),
            if (d.trend.length > 1)
              DashboardChart(
                title: 'Trips per ${d.groupBy.label.toLowerCase()}',
                height: 180,
                data: [for (final p in d.trend) ChartBarData(label: p.label, value: p.figures.trips.toDouble())],
              ),
            const SizedBox(height: 16),
            _vehicleTable(d),
            const SizedBox(height: 16),
            _trendTable(d),
            const SizedBox(height: 16),
            _milestones(d),
            const SizedBox(height: 16),
            _howCounted(d),
          ],
        ],
      ),
    );
  }

  // ── filters ──
  Widget _filters(bool mob) {
    final now = DateTime.now();
    final theme = Theme.of(context);
    return VistarCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, from, to) in vttRangePresets(now))
            ChoiceChip(label: Text(label), selected: _preset == label, onSelected: (_) => _usePreset(label, from, to)),
          ChoiceChip(
            avatar: const Icon(Icons.date_range_outlined, size: 20),
            label: Text(_preset == 'Custom' ? '${_day.format(_from)} – ${_day.format(_to)}' : 'Custom'),
            selected: _preset == 'Custom',
            onSelected: (_) => _pickRange(),
          ),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<VttGroupBy>(
            segments: [for (final g in VttGroupBy.values) ButtonSegment(value: g, label: Text(g.label))],
            selected: {_groupBy},
            showSelectedIcon: false,
            onSelectionChanged: (s) {
              setState(() => _groupBy = s.first);
              _load();
            },
          ),
          SizedBox(
            width: mob ? double.infinity : 260,
            child: DropdownButtonFormField<String?>(
              key: ValueKey('vehicle-${_vehicleId ?? 'all'}-${_vehicles.length}'),
              initialValue: _vehicleId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Vehicle', border: OutlineInputBorder(), isDense: true),
              items: [
                const DropdownMenuItem(value: null, child: Text('All vehicles')),
                for (final (id, label) in _vehicles) DropdownMenuItem(value: id, child: Text(label)),
              ],
              onChanged: (v) {
                setState(() => _vehicleId = v);
                _load();
              },
            ),
          ),
          OutlinedButton.icon(
            onPressed: _data == null || _exporting ? null : _exportExcel,
            icon: _exporting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download_outlined),
            label: const Text('Excel'),
          ),
        ]),
        const SizedBox(height: 8),
        Text('${_day.format(_from)} – ${_day.format(_to)}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ]),
    );
  }

  // ── KPI cards ──
  Widget _kpis(VttDashboard d, bool mob) {
    final t = d.totals;
    final cards = [
      _Kpi('Trips', '${t.trips}', '${t.completed} completed · ${t.open} running'),
      _Kpi('Avg trip time', _dur(t.avgTripMinutes), t.targetTripMinutes == null ? 'no target' : 'target ${_dur(t.targetTripMinutes)}'),
      _Kpi('Utilization', vttPercent(t.utilizationPercent), 'target ÷ actual trip time', color: _bandColor(t.utilizationPercent)),
      _Kpi('Occupancy', vttPercent(t.occupancyPercent), '${vttHours(t.engagedHours)} of ${vttHours(t.hoursAvailable)}',
          color: _bandColor(t.occupancyPercent)),
      _Kpi('Trips on time', vttPercent(t.onTimePercent), 'whole trip within target', color: _bandColor(t.onTimePercent)),
      _Kpi('Trips / day', t.tripsPerDay == null ? '—' : '${t.tripsPerDay}', '${d.daysSoFar} day${d.daysSoFar == 1 ? '' : 's'}'),
    ];
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 1100 ? 6 : c.maxWidth > 700 ? 3 : 2;
      final w = (c.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(spacing: 10, runSpacing: 10, children: [for (final k in cards) SizedBox(width: w, child: k)]);
    });
  }

  // ── tables ──
  Widget _card(String title, String? subtitle, Widget child) {
    final theme = Theme.of(context);
    return VistarCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        if (subtitle != null)
          Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
      ]),
    );
  }

  DataCell _pct(double? p) => DataCell(Text(vttPercent(p),
      style: TextStyle(fontWeight: FontWeight.w700, color: _bandColor(p))));

  Widget _vehicleTable(VttDashboard d) {
    if (d.vehicles.isEmpty) return _card('Vehicles', null, const Text('No vehicles in the list yet (Setup → Vehicles).'));
    return _card(
      'Vehicle performance',
      'Per vehicle for the whole range. Hours / day from Setup → Vehicles (default ${vttHours(d.defaultHoursPerDay)}).',
      DataTable(
        headingRowHeight: 40,
        dataRowMinHeight: 36,
        dataRowMaxHeight: 44,
        columnSpacing: 22,
        columns: const [
          DataColumn(label: Text('Vehicle')),
          DataColumn(label: Text('Trips'), numeric: true),
          DataColumn(label: Text('Trips/day'), numeric: true),
          DataColumn(label: Text('Avg trip'), numeric: true),
          DataColumn(label: Text('Target'), numeric: true),
          DataColumn(label: Text('Utilization'), numeric: true),
          DataColumn(label: Text('Engaged'), numeric: true),
          DataColumn(label: Text('Available'), numeric: true),
          DataColumn(label: Text('Occupancy'), numeric: true),
          DataColumn(label: Text('On time'), numeric: true),
        ],
        rows: [
          for (final v in d.vehicles)
            DataRow(cells: [
              DataCell(Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(v.vehicleNo, style: const TextStyle(fontWeight: FontWeight.w800)),
                if (v.category != null) Text(v.category!, style: const TextStyle(fontSize: 11)),
              ])),
              DataCell(Text('${v.figures.trips}${v.figures.open > 0 ? ' (${v.figures.open} running)' : ''}')),
              DataCell(Text(v.figures.tripsPerDay == null ? '—' : '${v.figures.tripsPerDay}')),
              DataCell(Text(_dur(v.figures.avgTripMinutes))),
              DataCell(Text(_dur(v.figures.targetTripMinutes))),
              _pct(v.figures.utilizationPercent),
              DataCell(Text(vttHours(v.figures.engagedHours))),
              DataCell(Text('${vttHours(v.figures.hoursAvailable)}${v.hoursPerDayIsDefault ? '*' : ''}')),
              _pct(v.figures.occupancyPercent),
              _pct(v.figures.onTimePercent),
            ]),
        ],
      ),
    );
  }

  Widget _trendTable(VttDashboard d) {
    if (d.vehicles.isEmpty || d.periods.isEmpty) return const SizedBox.shrink();
    String cell(VttVehiclePeriod p) => switch (_cell) {
          _Cell.trips => p.trips == 0 ? '·' : '${p.trips}',
          _Cell.avgTrip => p.avgTripMinutes == null ? '·' : durationLabel(p.avgTripMinutes),
          _Cell.utilization => p.utilizationPercent == null ? '·' : vttPercent(p.utilizationPercent),
          _Cell.occupancy => p.occupancyPercent == null ? '·' : vttPercent(p.occupancyPercent),
        };
    Color? colorOf(VttVehiclePeriod p) => switch (_cell) {
          _Cell.utilization => _bandColor(p.utilizationPercent),
          _Cell.occupancy => _bandColor(p.occupancyPercent),
          _ => null,
        };
    final totalsByPeriod = {for (final t in d.trend) t.key: t.figures};
    String total(String key) {
      final f = totalsByPeriod[key];
      if (f == null) return '·';
      return switch (_cell) {
        _Cell.trips => '${f.trips}',
        _Cell.avgTrip => f.avgTripMinutes == null ? '·' : durationLabel(f.avgTripMinutes),
        _Cell.utilization => vttPercent(f.utilizationPercent),
        _Cell.occupancy => vttPercent(f.occupancyPercent),
      };
    }

    return VistarCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Each vehicle per ${d.groupBy.label.toLowerCase()}',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        SegmentedButton<_Cell>(
          segments: const [
            ButtonSegment(value: _Cell.trips, label: Text('Trips')),
            ButtonSegment(value: _Cell.avgTrip, label: Text('Avg trip')),
            ButtonSegment(value: _Cell.utilization, label: Text('Utilization')),
            ButtonSegment(value: _Cell.occupancy, label: Text('Occupancy')),
          ],
          selected: {_cell},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _cell = s.first),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 40,
            dataRowMinHeight: 34,
            dataRowMaxHeight: 40,
            columnSpacing: 18,
            columns: [
              const DataColumn(label: Text('Vehicle')),
              for (final p in d.periods) DataColumn(label: Text(p.label), numeric: true),
            ],
            rows: [
              for (final v in d.vehicles)
                DataRow(cells: [
                  DataCell(Text(v.vehicleNo, style: const TextStyle(fontWeight: FontWeight.w700))),
                  for (final p in v.periods)
                    DataCell(Text(cell(p), style: TextStyle(color: colorOf(p), fontWeight: FontWeight.w600))),
                ]),
              DataRow(cells: [
                const DataCell(Text('All vehicles', style: TextStyle(fontWeight: FontWeight.w800))),
                for (final p in d.periods) DataCell(Text(total(p.key), style: const TextStyle(fontWeight: FontWeight.w800))),
              ]),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _milestones(VttDashboard d) {
    if (d.milestones.isEmpty) return const SizedBox.shrink();
    return _card(
      'Milestones against target',
      'Each step is the time from the checkpoint before to this one; target from Setup → Checkpoints.',
      DataTable(
        headingRowHeight: 40,
        dataRowMinHeight: 34,
        dataRowMaxHeight: 44,
        columnSpacing: 20,
        columns: [
          const DataColumn(label: Text('Step to')),
          const DataColumn(label: Text('Steps'), numeric: true),
          const DataColumn(label: Text('Avg actual'), numeric: true),
          const DataColumn(label: Text('Target'), numeric: true),
          const DataColumn(label: Text('On time'), numeric: true),
          const DataColumn(label: Text('Late'), numeric: true),
          for (final p in d.periods) DataColumn(label: Text(p.label), numeric: true),
        ],
        rows: [
          for (final m in d.milestones)
            DataRow(cells: [
              DataCell(Text('${m.checkpoint}${m.site != null ? ' (${m.site})' : ''}${m.active ? '' : ' · off'}',
                  style: const TextStyle(fontWeight: FontWeight.w700))),
              DataCell(Text('${m.steps}')),
              DataCell(Text(_dur(m.avgMinutes),
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: m.avgMinutes != null && m.avgTargetMinutes != null && m.avgMinutes! > m.avgTargetMinutes!
                          ? _red
                          : null))),
              DataCell(Text(_dur(m.avgTargetMinutes))),
              _pct(m.onTimePercent),
              DataCell(Text('${m.late + m.nearTarget}')),
              for (final p in m.periods)
                DataCell(Text(p.$2 == 0 ? '·' : '${durationLabel(p.$3)} · ${vttPercent(p.$4)}',
                    style: TextStyle(fontSize: 12, color: _bandColor(p.$4)))),
            ]),
        ],
      ),
    );
  }

  Widget _howCounted(VttDashboard d) {
    final theme = Theme.of(context);
    return Text(
      'How it is counted: a trip belongs to the day it started; cancelled trips are left out. '
      'Utilization = (hours available ÷ actual trip time) ÷ (hours available ÷ target trip time) = target ÷ actual. '
      'Target trip time is the vehicle category\'s (Setup → Vehicles), else the sum of the checkpoint targets. '
      'Occupancy = engaged hours (completed trips) ÷ hours available (hours per day × days so far). '
      '* = default ${vttHours(d.defaultHoursPerDay)} per day. Colours: green ≥ 85%, amber 60–85%, red below 60%.',
      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.label, this.value, this.sub, {this.color});
  final String label;
  final String value;
  final String sub;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return VistarCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 4),
        Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: color)),
        Text(sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ]),
    );
  }
}
