/// CSV timesheet for a period: one line per time entry and, below it,
/// a member × job summary.
///
/// Pure Dart on purpose (no Flutter, no Supabase), so the whole file format
/// is covered by unit tests. Column titles come in through
/// [TimesheetCsvLabels]; this file holds no user-facing text.
library;

/// One time entry as returned by the `get_timesheet_export` RPC.
class TimesheetEntry {
  final String memberName;
  final String jobName;

  /// Wall-clock start in the export time zone, `YYYY-MM-DD HH:MM:SS`.
  final String startedLocal;

  /// Null while the entry is still running.
  final String? stoppedLocal;

  /// Null while the entry is still running.
  final int? durationSeconds;

  /// Server-side geofence result; null when the server has not decided.
  final bool? withinGeofence;
  final String? overrideReason;

  /// True when the server stopped a forgotten timer.
  final bool autoStopped;

  const TimesheetEntry({
    required this.memberName,
    required this.jobName,
    required this.startedLocal,
    this.stoppedLocal,
    this.durationSeconds,
    this.withinGeofence,
    this.overrideReason,
    this.autoStopped = false,
  });

  factory TimesheetEntry.fromJson(Map<String, dynamic> json) => TimesheetEntry(
        memberName: json['member_name'] as String? ?? '',
        jobName: json['job_name'] as String? ?? '',
        startedLocal: json['started_local'] as String,
        stoppedLocal: json['stopped_local'] as String?,
        durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
        withinGeofence: json['within_geofence'] as bool?,
        overrideReason: json['override_reason'] as String?,
        autoStopped: json['auto_stopped'] as bool? ?? false,
      );
}

/// Every piece of text the CSV contains besides the data itself.
class TimesheetCsvLabels {
  final String member;
  final String job;
  final String start;
  final String stop;
  final String duration;
  final String hours;
  final String onSite;
  final String overrideReason;
  final String autoStopped;
  final String yes;
  final String no;
  final String summary;
  final String entryCount;
  final String total;

  const TimesheetCsvLabels({
    required this.member,
    required this.job,
    required this.start,
    required this.stop,
    required this.duration,
    required this.hours,
    required this.onSite,
    required this.overrideReason,
    required this.autoStopped,
    required this.yes,
    required this.no,
    required this.summary,
    required this.entryCount,
    required this.total,
  });
}

/// Sum of the finished entries of one member on one job.
class TimesheetSummaryRow {
  final String memberName;
  final String jobName;
  final int entryCount;
  final int totalSeconds;

  const TimesheetSummaryRow({
    required this.memberName,
    required this.jobName,
    required this.entryCount,
    required this.totalSeconds,
  });
}

const _bom = '\uFEFF';
const _delimiter = ';';
const _eol = '\r\n';

/// Member × job totals over the finished entries, sorted by member, then job.
/// Running entries have no duration yet and are left out.
List<TimesheetSummaryRow> summarizeTimesheet(Iterable<TimesheetEntry> entries) {
  final counts = <(String, String), int>{};
  final seconds = <(String, String), int>{};
  for (final e in entries) {
    final duration = e.durationSeconds;
    if (duration == null) continue;
    final key = (e.memberName, e.jobName);
    counts[key] = (counts[key] ?? 0) + 1;
    seconds[key] = (seconds[key] ?? 0) + duration;
  }
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final byMember = a.$1.compareTo(b.$1);
      return byMember != 0 ? byMember : a.$2.compareTo(b.$2);
    });
  return [
    for (final k in keys)
      TimesheetSummaryRow(
        memberName: k.$1,
        jobName: k.$2,
        entryCount: counts[k]!,
        totalSeconds: seconds[k]!,
      ),
  ];
}

/// `H:MM:SS`; hours are not wrapped at 24.
String formatDurationHms(int totalSeconds) {
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// Hours with two decimals, rounded half up in integer arithmetic.
String formatDecimalHours(int totalSeconds, {String decimalSeparator = ','}) {
  final hundredths = (totalSeconds * 100 + 1800) ~/ 3600;
  final whole = hundredths ~/ 100;
  final fraction = (hundredths % 100).toString().padLeft(2, '0');
  return '$whole$decimalSeparator$fraction';
}

/// Builds the file content: UTF-8 BOM, `;` as the delimiter and CRLF line
/// ends, which is what Excel with a Czech locale opens without an import
/// dialog. Encode the result with `utf8.encode` before writing it to a file.
String buildTimesheetCsv(
  Iterable<TimesheetEntry> entries, {
  required TimesheetCsvLabels labels,
  String decimalSeparator = ',',
}) {
  final rows = entries.toList();
  final out = StringBuffer(_bom);

  void line(List<String> cells) {
    out
      ..write(cells.map(_cell).join(_delimiter))
      ..write(_eol);
  }

  String yesNo(bool? value) =>
      value == null ? '' : (value ? labels.yes : labels.no);

  line([
    labels.member,
    labels.job,
    labels.start,
    labels.stop,
    labels.duration,
    labels.hours,
    labels.onSite,
    labels.overrideReason,
    labels.autoStopped,
  ]);
  for (final e in rows) {
    final d = e.durationSeconds;
    line([
      e.memberName,
      e.jobName,
      e.startedLocal,
      e.stoppedLocal ?? '',
      d == null ? '' : formatDurationHms(d),
      d == null ? '' : formatDecimalHours(d, decimalSeparator: decimalSeparator),
      yesNo(e.withinGeofence),
      e.overrideReason ?? '',
      yesNo(e.autoStopped),
    ]);
  }

  final summary = summarizeTimesheet(rows);
  out.write(_eol);
  line([labels.summary]);
  line([
    labels.member,
    labels.job,
    labels.entryCount,
    labels.duration,
    labels.hours,
  ]);
  var totalCount = 0;
  var totalSeconds = 0;
  for (final s in summary) {
    totalCount += s.entryCount;
    totalSeconds += s.totalSeconds;
    line([
      s.memberName,
      s.jobName,
      s.entryCount.toString(),
      formatDurationHms(s.totalSeconds),
      formatDecimalHours(s.totalSeconds, decimalSeparator: decimalSeparator),
    ]);
  }
  line([
    labels.total,
    '',
    totalCount.toString(),
    formatDurationHms(totalSeconds),
    formatDecimalHours(totalSeconds, decimalSeparator: decimalSeparator),
  ]);

  return out.toString();
}

/// `<prefix>_2026-12-01_2026-12-31.csv`
String timesheetFileName(DateTime from, DateTime to,
        {String prefix = 'timesheet'}) =>
    '${prefix}_${formatIsoDate(from)}_${formatIsoDate(to)}.csv';

/// `YYYY-MM-DD` of the calendar day, as the RPC expects it.
String formatIsoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Quotes a cell when it has to be quoted. Text that a spreadsheet would run
/// as a formula (an override reason is typed by a member) gets a leading
/// apostrophe, so it is shown, not evaluated.
String _cell(String value) {
  var v = value;
  if (v.isNotEmpty && '=+-@\t\r'.contains(v[0])) {
    v = "'$v";
  }
  final needsQuotes = v.contains(_delimiter) ||
      v.contains('"') ||
      v.contains('\n') ||
      v.contains('\r') ||
      v != v.trim();
  if (!needsQuotes) return v;
  return '"${v.replaceAll('"', '""')}"';
}
