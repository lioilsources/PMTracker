import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pmtracker/features/reports/timesheet_csv.dart';

const _labels = TimesheetCsvLabels(
  member: 'Člen',
  job: 'Zakázka',
  start: 'Začátek',
  stop: 'Konec',
  duration: 'Trvání',
  hours: 'Hodiny',
  onSite: 'Na místě',
  overrideReason: 'Důvod výjimky',
  autoStopped: 'Ukončeno automaticky',
  yes: 'ano',
  no: 'ne',
  summary: 'Souhrn',
  entryCount: 'Počet záznamů',
  total: 'Celkem',
);

/// The same shape get_timesheet_export() returns; the key set is pinned by
/// supabase/tests/database/timesheet_export.test.sql.
const _rpcJson = '''
[
  {"entry_id": "e1000000-0000-0000-0000-000000000006",
   "member_id": "10000000-0000-0000-0000-0000000000a2", "member_name": "Alena Druhá",
   "job_id": "a0000000-0000-0000-0000-000000000001", "job_name": "Praha",
   "started_at": "2026-11-30T23:30:00+00:00", "stopped_at": "2026-12-01T01:30:00+00:00",
   "started_local": "2026-12-01 00:30:00", "stopped_local": "2026-12-01 02:30:00",
   "duration_seconds": 7200, "within_geofence": true, "override_reason": null, "auto_stopped": false},
  {"entry_id": "e1000000-0000-0000-0000-000000000009",
   "member_id": "10000000-0000-0000-0000-0000000000a2", "member_name": "Alena Druhá",
   "job_id": "a0000000-0000-0000-0000-000000000001", "job_name": "Praha",
   "started_at": "2026-12-05T05:00:00+00:00", "stopped_at": "2026-12-05T17:00:00+00:00",
   "started_local": "2026-12-05 06:00:00", "stopped_local": "2026-12-05 18:00:00",
   "duration_seconds": 43200, "within_geofence": true, "override_reason": null, "auto_stopped": true},
  {"entry_id": "e1000000-0000-0000-0000-000000000001",
   "member_id": "10000000-0000-0000-0000-0000000000a1", "member_name": "Alois První",
   "job_id": "a0000000-0000-0000-0000-000000000001", "job_name": "Praha",
   "started_at": "2026-12-01T06:00:00+00:00", "stopped_at": "2026-12-01T14:30:00+00:00",
   "started_local": "2026-12-01 07:00:00", "stopped_local": "2026-12-01 15:30:00",
   "duration_seconds": 30600, "within_geofence": true, "override_reason": null, "auto_stopped": false},
  {"entry_id": "e1000000-0000-0000-0000-000000000002",
   "member_id": "10000000-0000-0000-0000-0000000000a1", "member_name": "Alois První",
   "job_id": "b0000000-0000-0000-0000-000000000001", "job_name": "Brno",
   "started_at": "2026-12-02T07:00:00+00:00", "stopped_at": "2026-12-02T11:00:00+00:00",
   "started_local": "2026-12-02 08:00:00", "stopped_local": "2026-12-02 12:00:00",
   "duration_seconds": 14400, "within_geofence": false, "override_reason": "Sklad; převoz \\"materiálu\\"", "auto_stopped": false},
  {"entry_id": "e1000000-0000-0000-0000-000000000005",
   "member_id": "10000000-0000-0000-0000-0000000000a1", "member_name": "Alois První",
   "job_id": "a0000000-0000-0000-0000-000000000001", "job_name": "Praha",
   "started_at": "2026-12-03T22:30:00+00:00", "stopped_at": "2026-12-04T04:30:00+00:00",
   "started_local": "2026-12-03 23:30:00", "stopped_local": "2026-12-04 05:30:00",
   "duration_seconds": 21600, "within_geofence": true, "override_reason": null, "auto_stopped": false},
  {"entry_id": "e1000000-0000-0000-0000-000000000007",
   "member_id": "10000000-0000-0000-0000-0000000000a1", "member_name": "Alois První",
   "job_id": "a0000000-0000-0000-0000-000000000001", "job_name": "Praha",
   "started_at": "2026-12-04T06:00:00+00:00", "stopped_at": null,
   "started_local": "2026-12-04 07:00:00", "stopped_local": null,
   "duration_seconds": null, "within_geofence": true, "override_reason": null, "auto_stopped": false}
]
''';

List<TimesheetEntry> _entries() => [
      for (final row in jsonDecode(_rpcJson) as List)
        TimesheetEntry.fromJson(row as Map<String, dynamic>),
    ];

/// Lines of the file without the BOM and the final line end.
List<String> _lines(String csv) {
  expect(csv.endsWith('\r\n'), isTrue);
  return csv.substring(1, csv.length - 2).split('\r\n');
}

int _hmsToSeconds(String hms) {
  final p = hms.split(':').map(int.parse).toList();
  return p[0] * 3600 + p[1] * 60 + p[2];
}

void main() {
  group('buildTimesheetCsv', () {
    late String csv;
    late List<String> lines;

    setUp(() {
      csv = buildTimesheetCsv(_entries(), labels: _labels);
      lines = _lines(csv);
    });

    test('is UTF-8 with a BOM, semicolons and CRLF line ends', () {
      expect(utf8.encode(csv).take(3), [0xEF, 0xBB, 0xBF]);
      expect(csv.replaceAll('\r\n', '').contains('\n'), isFalse);
      expect(
        lines.first,
        'Člen;Zakázka;Začátek;Konec;Trvání;Hodiny;Na místě;Důvod výjimky;Ukončeno automaticky',
      );
    });

    test('writes one line per entry in the order it was given', () {
      expect(lines.sublist(1, 7), [
        'Alena Druhá;Praha;2026-12-01 00:30:00;2026-12-01 02:30:00;2:00:00;2,00;ano;;ne',
        'Alena Druhá;Praha;2026-12-05 06:00:00;2026-12-05 18:00:00;12:00:00;12,00;ano;;ano',
        'Alois První;Praha;2026-12-01 07:00:00;2026-12-01 15:30:00;8:30:00;8,50;ano;;ne',
        'Alois První;Brno;2026-12-02 08:00:00;2026-12-02 12:00:00;4:00:00;4,00;ne;"Sklad; převoz ""materiálu""";ne',
        'Alois První;Praha;2026-12-03 23:30:00;2026-12-04 05:30:00;6:00:00;6,00;ano;;ne',
        'Alois První;Praha;2026-12-04 07:00:00;;;;ano;;ne',
      ]);
    });

    test('puts a member × job summary with a grand total below the entries',
        () {
      expect(lines.sublist(7), [
        '',
        'Souhrn',
        'Člen;Zakázka;Počet záznamů;Trvání;Hodiny',
        'Alena Druhá;Praha;2;14:00:00;14,00',
        'Alois První;Brno;1;4:00:00;4,00',
        'Alois První;Praha;2;14:30:00;14,50',
        'Celkem;;5;32:30:00;32,50',
      ]);
    });

    test('summary adds up to the durations of the entry lines', () {
      final entrySeconds = lines
          .sublist(1, 7)
          .map((l) => l.split(';')[4])
          .where((d) => d.isNotEmpty)
          .map(_hmsToSeconds)
          .fold<int>(0, (a, b) => a + b);
      final summarySeconds = lines
          .sublist(10, 13)
          .map((l) => _hmsToSeconds(l.split(';')[3]))
          .fold<int>(0, (a, b) => a + b);
      final totalSeconds = _hmsToSeconds(lines.last.split(';')[3]);

      expect(entrySeconds, 117000);
      expect(summarySeconds, entrySeconds);
      expect(totalSeconds, entrySeconds);
    });

    test('an empty period still gives a readable file', () {
      final empty = _lines(buildTimesheetCsv(const [], labels: _labels));
      expect(empty, [
        'Člen;Zakázka;Začátek;Konec;Trvání;Hodiny;Na místě;Důvod výjimky;Ukončeno automaticky',
        '',
        'Souhrn',
        'Člen;Zakázka;Počet záznamů;Trvání;Hodiny',
        'Celkem;;0;0:00:00;0,00',
      ]);
    });

    test('uses the decimal separator it is given', () {
      final dotted = _lines(buildTimesheetCsv(_entries(),
          labels: _labels, decimalSeparator: '.'));
      expect(dotted.last, 'Celkem;;5;32:30:00;32.50');
    });
  });

  group('cells', () {
    String onlyReason(String reason) {
      final csv = buildTimesheetCsv([
        TimesheetEntry(
          memberName: 'A',
          jobName: 'J',
          startedLocal: '2026-12-01 07:00:00',
          stoppedLocal: '2026-12-01 08:00:00',
          durationSeconds: 3600,
          withinGeofence: false,
          overrideReason: reason,
        ),
      ], labels: _labels);
      final line = _lines(csv)[1];
      const before = 'A;J;2026-12-01 07:00:00;2026-12-01 08:00:00;1:00:00;1,00;ne;';
      expect(line.startsWith(before), isTrue);
      expect(line.endsWith(';ne'), isTrue);
      return line.substring(before.length, line.length - ';ne'.length);
    }

    test('text a spreadsheet would run as a formula is neutralised', () {
      expect(onlyReason('=HYPERLINK("http://x")'), '"\'=HYPERLINK(""http://x"")"');
      expect(onlyReason('+420 600 000 000'), "'+420 600 000 000");
      expect(onlyReason('-5 stupňů'), "'-5 stupňů");
      expect(onlyReason('@vedoucí'), "'@vedoucí");
    });

    test('line breaks and surrounding spaces stay inside one quoted cell', () {
      expect(onlyReason('první\ndruhý'), '"první\ndruhý"');
      expect(onlyReason(' mezera '), '" mezera "');
    });

    test('an unknown geofence result is an empty cell, not "ne"', () {
      final csv = buildTimesheetCsv(const [
        TimesheetEntry(
          memberName: 'A',
          jobName: 'J',
          startedLocal: '2026-12-01 07:00:00',
        ),
      ], labels: _labels);
      expect(_lines(csv)[1], 'A;J;2026-12-01 07:00:00;;;;;;ne');
    });
  });

  group('formatting', () {
    test('durations do not wrap at 24 hours', () {
      expect(formatDurationHms(0), '0:00:00');
      expect(formatDurationHms(59), '0:00:59');
      expect(formatDurationHms(3661), '1:01:01');
      expect(formatDurationHms(135 * 3600 + 30 * 60), '135:30:00');
    });

    test('decimal hours round half up', () {
      expect(formatDecimalHours(0), '0,00');
      expect(formatDecimalHours(17), '0,00');
      expect(formatDecimalHours(18), '0,01');
      expect(formatDecimalHours(5400), '1,50');
      expect(formatDecimalHours(30600), '8,50');
      expect(formatDecimalHours(3599), '1,00');
    });

    test('file name carries the period', () {
      expect(
        timesheetFileName(DateTime(2026, 12, 1), DateTime(2026, 12, 31)),
        'timesheet_2026-12-01_2026-12-31.csv',
      );
      expect(
        timesheetFileName(DateTime(2026, 1, 5), DateTime(2026, 1, 9),
            prefix: 'vykaz'),
        'vykaz_2026-01-05_2026-01-09.csv',
      );
    });
  });

  test('TimesheetEntry.fromJson tolerates missing names', () {
    final e = TimesheetEntry.fromJson({
      'member_name': null,
      'job_name': null,
      'started_local': '2026-12-01 07:00:00',
      'stopped_local': null,
      'duration_seconds': null,
      'within_geofence': null,
      'override_reason': null,
      'auto_stopped': null,
    });
    expect(e.memberName, '');
    expect(e.jobName, '');
    expect(e.autoStopped, isFalse);
    expect(e.withinGeofence, isNull);
  });
}
