import 'package:excel/excel.dart';
import 'package:intl/intl.dart';

import '../models/count_sheet.dart';
import '../models/count_sheet_locations.dart';
import '../models/gate_entry.dart';
import 'count_sheet_pdf_service.dart';

/// The count sheet (Receipt and Put Away Sheet) as an Excel file, in the
/// warehouse's own layout: the header band, one row per item, and under each
/// item its Location / Qty rows -- the actual put-away locations once
/// recorded. The Put Away user's sheet has one more column, right after the
/// Gate Entry No.: the suggested LX02 bins (names only), one per row under the
/// item, with the actual location + qty written alongside.
/// Yellow cells are for the warehouse to fill; blue cells are calculated.
class CountSheetExcelService {
  CountSheetExcelService._();

  static final _date = DateFormat('dd MMM yyyy');
  static final _time = DateFormat('hh:mm a');
  static final _printed = DateFormat('dd MMM yyyy, hh:mm a');

  static final _yellow = ExcelColor.fromHexString('FFFFF2CC');
  static final _blue = ExcelColor.fromHexString('FFDDEBF7');
  static final _head = ExcelColor.fromHexString('FFF1E6F8');
  static final _brand = ExcelColor.fromHexString('FF7A1FB0');
  static final _muted = ExcelColor.fromHexString('FF6B6474');
  static final _green = ExcelColor.fromHexString('FFE2EFDA');

  static String _safe(String? v) => (v ?? '').trim();

  static List<int> build({
    required String countSheetNo,
    required List<GateEntry> entries,
    required String orgCode,
    required String orgName,
    required String printedBy,
    DateTime? printedAt,
    CountSheetLocations? locations,
    // The Put Away user's own sheet: also the suggested bins and blank rows.
    bool withSuggestions = false,
  }) {
    final excel = Excel.createExcel();
    final sheetName = 'Count Sheet $countSheetNo';
    excel.rename(excel.getDefaultSheet()!, sheetName);
    final sh = excel[sheetName];
    final at = (printedAt ?? DateTime.now()).toLocal();
    final client = CountSheetPdfService.isKnorrBremse(orgCode, orgName) ? 'Knorr-Bremse' : orgName.trim();

    final thin = Border(borderStyle: BorderStyle.Thin, borderColorHex: ExcelColor.fromHexString('FFBDB6C4'));
    CellStyle style({
      bool bold = false,
      int? size,
      ExcelColor? fill,
      ExcelColor? color,
      HorizontalAlign align = HorizontalAlign.Left,
      bool border = false,
      bool wrap = false,
    }) =>
        CellStyle(
          bold: bold,
          fontSize: size,
          backgroundColorHex: fill ?? ExcelColor.none,
          fontColorHex: color ?? ExcelColor.black,
          horizontalAlign: align,
          verticalAlign: VerticalAlign.Center,
          textWrapping: wrap ? TextWrapping.WrapText : null,
          leftBorder: border ? thin : null,
          rightBorder: border ? thin : null,
          topBorder: border ? thin : null,
          bottomBorder: border ? thin : null,
        );
    CellIndex at_(String ref) => CellIndex.indexByString(ref);
    // The Put Away user's sheet inserts the Suggested Put Away Location column
    // at C: every column from C on (and the formulas pointing at them) moves
    // one to the right. The layout below is written in the usual columns.
    final shift = withSuggestions ? 1 : 0;
    final colRef = RegExp(r'\b([A-Z])(\d+)\b');
    String moved(String ref) => shift == 0
        ? ref
        : ref.replaceAllMapped(colRef, (m) {
            final c = m[1]!.codeUnitAt(0);
            return '${c >= 0x43 ? String.fromCharCode(c + shift) : m[1]}${m[2]}';
          });
    void write(String ref, Object? value, {CellStyle? s}) {
      final cell = sh.cell(at_(ref));
      cell.value = switch (value) {
        null => null,
        int v => IntCellValue(v),
        double v => v == v.roundToDouble() && v.abs() < 1e15 ? IntCellValue(v.round()) : DoubleCellValue(v),
        String v when v.startsWith('=') => FormulaCellValue(moved(v.substring(1))),
        _ => TextCellValue(value.toString()),
      };
      if (s != null) cell.cellStyle = s;
    }

    void put(String ref, Object? value, {CellStyle? s}) => write(moved(ref), value, s: s);
    void merge(String a, String b) => sh.merge(at_(moved(a)), at_(moved(b)));
    // The extra column itself (only on the Put Away user's sheet).
    void putSuggested(int row, String? value, CellStyle s) {
      if (withSuggestions) write('C$row', value, s: s);
    }

    final sorted = [...entries]..sort((a, b) => (a.gateEntryNo ?? '').compareTo(b.gateEntryNo ?? ''));
    String distinct(Iterable<String?> values) {
      final seen = <String>{};
      return values.map(_safe).where((v) => v.isNotEmpty && seen.add(v.toUpperCase())).join(', ');
    }

    final first = sorted.isNotEmpty ? sorted.first : null;
    final gateIn = first?.gateTimestamp?.toLocal();
    final gateOut = sorted
        .map((e) => e.gateOutTimestamp)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a)
        ?.toLocal();

    // ── title ──
    put('A1', 'RECEIPT AND PUT AWAY SHEET', s: style(bold: true, size: 16, color: _brand));
    merge('A1', 'Q1');
    put('A2', 'Vistar Logitek Pvt. Ltd. x $client | Gate Count Sheet', s: style(size: 11, color: _muted));
    merge('A2', 'Q2');

    // ── header band ──
    final band = style(bold: true, size: 9, color: _brand);
    put('A4', 'COUNT SHEET NO.', s: band);
    put('C4', 'VEHICLE & VENDOR', s: band);
    put('F4', 'GATE', s: band);
    put('I4', 'RECEIVING, PUT AWAY & GRN (to be filled by warehouse)', s: band);
    merge('I4', 'O4');
    put('A5', countSheetNo, s: style(bold: true, size: 22, fill: _head, align: HorizontalAlign.Center, border: true));
    merge('A5', 'B10');

    final label = style(size: 9, color: _muted);
    final value = style(bold: true);
    const dash = '-';
    final vehicleRows = <(String, String)>[
      ('Vehicle No.', distinct(sorted.map((e) => e.vehicleNo))),
      ('Vendor Code', distinct(sorted.map((e) => e.vendorCode))),
      ('Vendor Name', distinct(sorted.map((e) => e.vendorName))),
      ('Transporter', distinct(sorted.map((e) => e.transporterName))),
      ('LR No.', distinct(sorted.map((e) => e.lrNumber))),
      ('Driver Contact', distinct(sorted.map((e) => e.driverContactNo))),
    ];
    final gateRows = <(String, String)>[
      ('Direction', first?.gateMovement == GateMovement.outMovement ? 'Gate Out' : 'Gate In'),
      ('Gate In Date', gateIn == null ? dash : _date.format(gateIn)),
      ('Gate In Time', gateIn == null ? dash : _time.format(gateIn)),
      ('Gate Out Date', gateOut == null ? 'Inside' : _date.format(gateOut)),
      ('Gate Out Time', gateOut == null ? dash : _time.format(gateOut)),
      ('Invoices', '${sorted.length}'),
    ];
    for (var i = 0; i < 6; i++) {
      final r = 5 + i;
      put('C$r', vehicleRows[i].$1, s: label);
      put('D$r', vehicleRows[i].$2.isEmpty ? dash : vehicleRows[i].$2, s: value);
      merge('D$r', 'E$r');
      put('F$r', gateRows[i].$1, s: label);
      put('G$r', gateRows[i].$2, s: value);
      merge('G$r', 'H$r');
    }

    // Receiving / put away / GRN: yellow to fill; put away filled once recorded.
    final fill = style(fill: _yellow, border: true);
    final filled = style(bold: true, fill: _green, border: true);
    final putBy = (locations?.putAwayBy ?? const []).join(', ');
    final putAt = locations?.putAwayAt?.toLocal();
    void fillRow(int r, String who, String dateLabel, {String name = '', DateTime? when}) {
      put('I$r', who, s: label);
      put('J$r', name.isEmpty ? null : name, s: name.isEmpty ? fill : filled);
      merge('J$r', 'K$r');
      put('L$r', dateLabel, s: label);
      put('M$r', when == null ? null : _date.format(when), s: when == null ? fill : filled);
      put('N$r', 'Time', s: label);
      put('O$r', when == null ? null : _time.format(when), s: when == null ? fill : filled);
    }

    fillRow(5, 'Received By', 'Check Date');
    fillRow(6, 'Put Away By', 'Put Away Date', name: putBy, when: putAt);
    fillRow(7, 'GRN By', 'GRN Date');
    put('I8', 'Put Away Supervisor Name', s: label);
    put('J8', null, s: fill);
    merge('J8', 'O8');

    // ── lines ──
    const headers = [
      ('A', 'Sr.'), ('B', 'Gate Entry No.'), ('C', 'Put Away Location'), ('D', 'GRN No.'), ('E', 'Invoice No.'),
      ('F', 'Item Code'), ('H', 'PO No.'), ('I', 'No. of Boxes'), ('J', 'Qty per Box'),
      ('K', 'Box / Bin / Bag / Petty / Jali'), ('L', 'No. of Pallet'), ('M', 'Inv Qty'), ('N', 'UOM'),
      ('O', 'Physical Qty'), ('P', 'Storage Type (P1 / P2 / P3)'), ('Q', 'Variance (Physical − Inv)'),
    ];
    final head = style(bold: true, size: 9, fill: _head, align: HorizontalAlign.Center, border: true, wrap: true);
    for (final (col, title) in headers) {
      put('${col}12', title, s: head);
    }
    put('G12', null, s: head);
    merge('F12', 'G12');
    putSuggested(12, 'Suggested Put Away Location', head);
    sh.setRowHeight(11, 30);

    final plain = style(border: true);
    final bold = style(bold: true, border: true);
    final num_ = style(bold: true, border: true, align: HorizontalAlign.Right);
    final calc = style(fill: _blue, border: true, align: HorizontalAlign.Right);
    final small = style(size: 8, color: _muted, border: true);
    var r = 13;
    var sr = 0;
    final firstRow = r;
    for (final e in sorted) {
      final items = e.items.isEmpty ? [null] : e.items;
      for (final item in items) {
        sr += 1;
        final locs = item == null ? null : locations?.lineFor(e.id, item.poNumber, item.materialCode);
        final placed = locs?.places ?? const <CountSheetPlace>[];
        put('A$r', sr, s: plain);
        put('B$r', _safe(e.gateEntryNo), s: bold);
        putSuggested(r, null, plain);
        put('C$r', placed.isEmpty ? null : placed.length == 1 ? placed.first.location : '${placed.length} locations',
            s: placed.isEmpty ? fill : filled);
        put('D$r', null, s: fill);
        put('E$r', _safe(e.challanNo), s: bold);
        put('F$r', _safe(item?.materialCode), s: bold);
        put('G$r', null, s: plain);
        put('H$r', _safe(item?.poNumber), s: plain);
        for (final c in ['I', 'J', 'K', 'L']) {
          put('$c$r', null, s: fill);
        }
        put('M$r', item?.challanQty, s: num_);
        put('N$r', _safe(item?.uom), s: plain);
        put('O$r', placed.isEmpty ? null : locs!.putAway, s: placed.isEmpty ? fill : filled);
        put('P$r', null, s: fill);
        put('Q$r', '=IF(OR(M$r="",O$r=""),"",O$r-M$r)', s: calc);
        r += 1;

        // Rows under the item: the actual put-away Location / Qty (yellow to
        // write while not all of it is put away); on the Put Away user's
        // sheet the suggested bin names alongside, in their own column.
        final writeIn = style(color: _muted, fill: _yellow, border: true);
        void locRow({CountSheetPlace? place, bool blank = false, String suggested = ''}) {
          for (final c in ['A', 'B', 'C', 'D', 'E', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q']) {
            put('$c$r', null, s: plain);
          }
          putSuggested(r, suggested.isEmpty ? null : suggested, suggested.isEmpty ? plain : bold);
          if (place != null) {
            put('E$r', ['put away', if (_safe(place.by).isNotEmpty) 'by ${place.by}'].join(' '), s: small);
            put('F$r', place.location, s: filled);
            put('G$r', place.qty, s: filled);
          } else if (blank) {
            put('F$r', 'Location', s: writeIn);
            put('G$r', 'Qty', s: writeIn);
          } else {
            put('F$r', null, s: plain);
            put('G$r', null, s: plain);
          }
          r += 1;
        }

        if (!withSuggestions) {
          for (final p in placed) {
            locRow(place: p);
          }
        } else {
          final suggestions = locs?.suggestions ?? const <CountSheetSuggestion>[];
          final open = !(locs?.fullyPutAway ?? false);
          var rows = placed.length + (open ? 1 : 0);
          if (suggestions.length > rows) rows = suggestions.length;
          if (open && placed.isEmpty && suggestions.isEmpty) rows = 2;
          for (var i = 0; i < rows; i++) {
            locRow(
              place: i < placed.length ? placed[i] : null,
              blank: i >= placed.length && open,
              suggested: i < suggestions.length ? suggestions[i].location : '',
            );
          }
        }
      }
    }
    final lastRow = r - 1;

    // ── totals ──
    r += 1;
    final tl = style(bold: true, fill: _head, border: true);
    final tv = style(bold: true, fill: _blue, border: true, align: HorizontalAlign.Right);
    put('A$r', 'Total Invoices:', s: tl);
    put('B$r', '=COUNTA(E$firstRow:E$lastRow)-COUNTIF(E$firstRow:E$lastRow,"put away*")-COUNTIF(E$firstRow:E$lastRow,"suggested*")',
        s: tv);
    put('C$r', 'Total Lines:', s: tl);
    put('D$r', '=COUNTA(B$firstRow:B$lastRow)', s: tv);
    put('E$r', 'Total Boxes:', s: tl);
    put('G$r', '=IF(COUNT(I$firstRow:I$lastRow)=0,"",SUM(I$firstRow:I$lastRow))', s: tv);
    put('H$r', 'Total Pallets:', s: tl);
    put('I$r', '=IF(COUNT(L$firstRow:L$lastRow)=0,"",SUM(L$firstRow:L$lastRow))', s: tv);
    put('J$r', 'Total Inv Qty:', s: tl);
    put('L$r', '=SUM(M$firstRow:M$lastRow)', s: tv);
    put('M$r', 'Total Physical Qty:', s: tl);
    put('N$r', '=IF(COUNT(O$firstRow:O$lastRow)=0,"",SUM(O$firstRow:O$lastRow))', s: tv);
    put('P$r', '=IF(COUNT(Q$firstRow:Q$lastRow)=0,"",SUM(Q$firstRow:Q$lastRow))', s: tv);

    // ── signatures ──
    r += 2;
    final sign = style(bold: true, size: 9, color: _brand, border: true);
    final gateSecurity = distinct(sorted.map((e) => e.createdBy));
    for (final (a, b, title) in [('A', 'C', 'GATE SECURITY'), ('D', 'F', 'RECEIVED BY'), ('G', 'I', 'PUT AWAY BY'),
      ('J', 'L', 'GRN BY'), ('M', 'O', 'PUT AWAY SUPERVISOR')]) {
      put('$a$r', title, s: sign);
      merge('$a$r', '$b$r');
      final name = title == 'GATE SECURITY' ? gateSecurity : title == 'PUT AWAY BY' ? putBy : '';
      put('$a${r + 1}', name.isEmpty ? 'Name & Signature' : '$name — Name & Signature',
          s: style(size: 8, color: _muted, border: true));
      merge('$a${r + 1}', '$b${r + 2}');
    }
    r += 4;
    put('A$r',
        'Count Sheet $countSheetNo | Printed ${_printed.format(at)}${printedBy.isEmpty ? '' : ' by $printedBy'} | Vistar Gate Reco',
        s: style(size: 8, color: _muted));
    put('A${r + 1}',
        'Yellow cells = to be filled by warehouse. Green = recorded in the app (put away). Blue cells = calculated.'
        '${withSuggestions ? ' Suggested Put Away Location = bins holding this part in the latest LX02.' : ''}',
        s: style(size: 8, color: _muted));

    const widths = {
      0: 6.0, 1: 21.0, 2: 14.0, 3: 10.0, 4: 22.0, 5: 13.0, 6: 10.0, 7: 13.0, 8: 9.0, 9: 10.0,
      10: 13.0, 11: 9.0, 12: 10.0, 13: 7.0, 14: 11.0, 15: 13.0, 16: 13.0,
    };
    widths.forEach((c, w) => sh.setColumnWidth(c >= 2 ? c + shift : c, w));
    if (withSuggestions) sh.setColumnWidth(2, 22.0);
    return excel.save(fileName: countSheetFileName(countSheetNo, 'xlsx')) ?? const [];
  }
}
