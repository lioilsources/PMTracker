import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/user_message.dart';

part 'tracking_provider.g.dart';

/// What `stop_tracking` gets. Stopping needs no location: the server checks
/// the place only on start, so the phone does not read or send it here.
Map<String, dynamic> stopTrackingParams(String entryId) =>
    {'p_entry_id': entryId};

class ActiveEntry {
  final String id;
  final String jobId;
  final String jobName;
  final DateTime startedAt;
  final bool? withinGeofence;

  ActiveEntry({
    required this.id,
    required this.jobId,
    required this.jobName,
    required this.startedAt,
    this.withinGeofence,
  });

  factory ActiveEntry.fromMap(Map<String, dynamic> m) => ActiveEntry(
        id: m['id'] as String,
        jobId: m['job_id'] as String,
        jobName: m['job_name'] as String,
        startedAt: DateTime.parse(m['started_at'] as String),
        withinGeofence: m['within_geofence'] as bool?,
      );
}

@riverpod
class TrackingNotifier extends _$TrackingNotifier {
  @override
  Future<ActiveEntry?> build() async {
    final rows = await Supabase.instance.client.rpc('get_active_entry');
    if (rows == null || (rows as List).isEmpty) return null;
    return ActiveEntry.fromMap(rows.first as Map<String, dynamic>);
  }

  Future<void> startTracking(String jobId, {String? overrideReason}) async {
    final pos = await _getPosition();
    await Supabase.instance.client.rpc('start_tracking', params: {
      'p_job_id': jobId,
      'p_lat': pos.latitude,
      'p_lon': pos.longitude,
      if (overrideReason != null) 'p_override_reason': overrideReason,
    });
    ref.invalidateSelf();
  }

  Future<void> stopTracking() async {
    final entry = await future;
    if (entry == null) return;
    await Supabase.instance.client
        .rpc('stop_tracking', params: stopTrackingParams(entry.id));
    ref.invalidateSelf();
    ref.invalidate(todaySecondsProvider);
  }

  Future<Position> _getPosition() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const UserFacingException(
          'Poloha je v telefonu vypnutá. Zapněte ji a zkuste to znovu.');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw const UserFacingException(
            'Bez přístupu k poloze nejde měření zahájit.');
      }
    }
    if (permission == LocationPermission.deniedForever) {
      throw const UserFacingException(
          'Přístup k poloze je zakázaný. Povolte ho v nastavení telefonu.');
    }

    // Indoors a fix may never come; without a limit the button looks dead.
    try {
      return await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.best,
              timeLimit: Duration(seconds: 20)));
    } on TimeoutException {
      throw const UserFacingException(locationTimeoutMessage);
    }
  }
}

@riverpod
Future<int> todaySeconds(Ref ref) async {
  final result = await Supabase.instance.client.rpc('get_today_seconds');
  return (result as int?) ?? 0;
}

@riverpod
Future<List<Map<String, dynamic>>> myAssignedJobs(
    Ref ref) async {
  final result = await Supabase.instance.client
      .from('job_assignments')
      .select('job_id, jobs(id, name, status, address, geofence_radius_m)')
      .eq('jobs.status', 'active');
  return (result as List)
      .map((e) => e['jobs'] as Map<String, dynamic>)
      .where((e) => e.isNotEmpty)
      .toList();
}
