import 'package:intl/intl.dart';

/// How dates read on screen. Two shapes only, so the same moment looks the
/// same on every screen: [full] in details and long lists, [short] where the
/// year is obvious (this week's work). Exports, PDFs and file names keep their
/// own formats (dd-MM-yyyy), which match the paperwork.
class AppDates {
  AppDates._();

  /// 27 Nov 2026, 3:13 PM
  static final DateFormat full = DateFormat('d MMM yyyy, h:mm a');

  /// 27 Nov, 3:13 PM
  static final DateFormat short = DateFormat('d MMM, h:mm a');

  /// 27 Nov 2026
  static final DateFormat date = DateFormat('d MMM yyyy');

  /// 27 Nov
  static final DateFormat day = DateFormat('d MMM');

  /// 3:13 PM
  static final DateFormat time = DateFormat('h:mm a');
}

/// A duration in minutes as people say it: "45 min", "3 h 5 min",
/// "8 d 22 h". Seconds are dropped; under a minute reads "0 min".
String formatMinutes(num minutes) {
  final total = minutes.isFinite ? minutes.floor() : 0;
  if (total < 60) return '${total < 0 ? 0 : total} min';
  final days = total ~/ 1440;
  final hours = (total % 1440) ~/ 60;
  final mins = total % 60;
  if (days > 0) return hours > 0 ? '$days d $hours h' : '$days d';
  return mins > 0 ? '$hours h $mins min' : '$hours h';
}

/// "Updated just now", "Updated 20 s ago", "Updated 3 min ago",
/// "Updated 2 h ago" — how old the data on a live screen is.
String updatedAgo(DateTime at, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(at);
  if (diff.inSeconds < 10) return 'Updated just now';
  if (diff.inSeconds < 60) return 'Updated ${diff.inSeconds} s ago';
  if (diff.inMinutes < 60) return 'Updated ${diff.inMinutes} min ago';
  return 'Updated ${diff.inHours} h ago';
}
