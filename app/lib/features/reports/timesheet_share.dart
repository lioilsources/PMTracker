import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'timesheet_csv.dart';
import 'timesheet_export.dart';

/// Column titles and words of the exported file.
const czechTimesheetLabels = TimesheetCsvLabels(
  member: 'Pracovník',
  job: 'Zakázka',
  start: 'Začátek',
  stop: 'Konec',
  duration: 'Doba',
  hours: 'Hodiny',
  onSite: 'Na místě',
  overrideReason: 'Důvod mimo místo',
  autoStopped: 'Ukončeno automaticky',
  yes: 'ano',
  no: 'ne',
  summary: 'Souhrn',
  entryCount: 'Počet záznamů',
  total: 'Celkem',
);

typedef TimesheetLoader = Future<List<TimesheetEntry>> Function(
    DateTime from, DateTime to);

/// Hands a finished file to the system share sheet. [origin] is where the
/// sheet is anchored on an iPad.
typedef CsvSharer = Future<void> Function(String fileName, String csv,
    {Rect? origin});

/// Loads the entries of a period; replaced in tests.
final timesheetLoaderProvider = Provider<TimesheetLoader>(
  (ref) => (from, to) =>
      fetchTimesheet(Supabase.instance.client, from: from, to: to),
);

/// Opens the share sheet with the file; replaced in tests.
final csvSharerProvider = Provider<CsvSharer>(
  (ref) => (fileName, csv, {origin}) async {
    await SharePlus.instance.share(ShareParams(
      files: [
        XFile.fromData(Uint8List.fromList(utf8.encode(csv)),
            mimeType: 'text/csv', name: fileName),
      ],
      fileNameOverrides: [fileName],
      subject: fileName,
      sharePositionOrigin: origin,
    ));
  },
);
