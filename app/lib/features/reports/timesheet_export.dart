import 'package:supabase_flutter/supabase_flutter.dart';

import 'timesheet_csv.dart';

/// Loads the time entries of a period through the `get_timesheet_export` RPC.
///
/// [from] and [to] are calendar days in [timeZone], both inclusive. Which
/// entries come back is decided by row level security on the server: a member
/// gets their own, a manager their jobs and roster, an admin the company.
Future<List<TimesheetEntry>> fetchTimesheet(
  SupabaseClient client, {
  required DateTime from,
  required DateTime to,
  String timeZone = 'Europe/Prague',
}) async {
  final result = await client.rpc('get_timesheet_export', params: {
    'p_from': formatIsoDate(from),
    'p_to': formatIsoDate(to),
    'p_tz': timeZone,
  });
  return [
    for (final row in result as List)
      TimesheetEntry.fromJson(Map<String, dynamic>.from(row as Map)),
  ];
}
