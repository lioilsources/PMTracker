import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pmtracker/features/reports/reports_screen.dart';
import 'package:pmtracker/features/reports/timesheet_csv.dart';
import 'package:pmtracker/features/reports/timesheet_share.dart';

TimesheetEntry _entry() => TimesheetEntry.fromJson({
      'entry_id': 'e1',
      'member_id': 'm1',
      'member_name': 'Jana Nováková',
      'job_id': 'j1',
      'job_name': 'Rekonstrukce bytu',
      'started_at': '2026-12-01T07:00:00Z',
      'stopped_at': '2026-12-01T15:30:00Z',
      'started_local': '2026-12-01 08:00:00',
      'stopped_local': '2026-12-01 16:30:00',
      'duration_seconds': 30600,
      'within_geofence': true,
      'override_reason': null,
      'auto_stopped': false,
    });

class _Shared {
  String? fileName;
  String? csv;
}

// The report list itself is not under test: without a backend it shows its
// error view, and the export button in the app bar works on its own.
Future<void> _pumpReports(
  WidgetTester tester, {
  required TimesheetLoader loader,
  required _Shared shared,
}) async {
  await tester.pumpWidget(ProviderScope(
    retry: (_, __) => null,
    overrides: [
      timesheetLoaderProvider.overrideWithValue(loader),
      csvSharerProvider.overrideWithValue((fileName, csv, {origin}) async {
        shared.fileName = fileName;
        shared.csv = csv;
      }),
    ],
    child: const MaterialApp(home: ReportsScreen()),
  ));
  await tester.pump();
}

void main() {
  testWidgets('export shares a CSV of the shown period', (tester) async {
    final shared = _Shared();
    DateTime? askedFrom;
    DateTime? askedTo;
    await _pumpReports(tester, shared: shared, loader: (from, to) async {
      askedFrom = from;
      askedTo = to;
      return [_entry()];
    });

    await tester.tap(find.byTooltip('Exportovat CSV'));
    await tester.pump();
    await tester.pump();

    expect(askedFrom, isNotNull);
    expect(askedTo!.difference(askedFrom!).inDays, 30);
    expect(shared.fileName, startsWith('vykaz_'));
    expect(shared.fileName, endsWith('.csv'));
    expect(shared.csv, contains('Pracovník;Zakázka'));
    expect(shared.csv, contains('Jana Nováková;Rekonstrukce bytu'));
  });

  testWidgets('an empty period says so and shares nothing', (tester) async {
    final shared = _Shared();
    await _pumpReports(tester, shared: shared, loader: (_, __) async => []);

    await tester.tap(find.byTooltip('Exportovat CSV'));
    await tester.pump();
    await tester.pump();

    expect(find.text('V tomto období nejsou žádné záznamy.'), findsOneWidget);
    expect(shared.csv, isNull);
  });

  testWidgets('export without a connection shows a plain text',
      (tester) async {
    final shared = _Shared();
    await _pumpReports(tester,
        shared: shared,
        loader: (_, __) async =>
            throw const SocketException('Failed host lookup'));

    await tester.tap(find.byTooltip('Exportovat CSV'));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Export se nepovedl'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(shared.csv, isNull);
  });
}
