import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pmtracker/core/user_message.dart';
import 'package:pmtracker/features/auth/auth_provider.dart';
import 'package:pmtracker/features/tracking/tracking_provider.dart';
import 'package:pmtracker/features/tracking/tracking_screen.dart';

const _offline = SocketException('Failed host lookup');

class _Idle extends TrackingNotifier {
  @override
  Future<ActiveEntry?> build() async => null;
}

class _Running extends TrackingNotifier {
  @override
  Future<ActiveEntry?> build() async => ActiveEntry(
        id: 'e1',
        jobId: 'j1',
        jobName: 'Rekonstrukce bytu',
        startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        withinGeofence: true,
      );

  @override
  Future<void> stopTracking() async => throw _offline;
}

class _Unreachable extends TrackingNotifier {
  @override
  Future<ActiveEntry?> build() async => throw _offline;
}

Future<void> _pumpScreen(
    WidgetTester tester, TrackingNotifier Function() tracking) async {
  await tester.pumpWidget(ProviderScope(
    retry: (_, __) => null,
    overrides: [
      trackingProvider.overrideWith(tracking),
      todaySecondsProvider.overrideWith((ref) async => 0),
      currentProfileProvider.overrideWith((ref) async => null),
      myAssignedJobsProvider.overrideWith((ref) async => throw _offline),
    ],
    child: const MaterialApp(home: TrackingScreen()),
  ));
  await tester.pump();
  await tester.pump();
}

// The screen ticks every second; take it down so no timer outlives the test.
Future<void> _dispose(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox());

void main() {
  testWidgets('start without a connection says so', (tester) async {
    await _pumpScreen(tester, _Idle.new);

    await tester.tap(find.text('Zahájit výkaz'));
    await tester.pump();
    await tester.pump();

    expect(find.text(offlineStartMessage), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('stop without a connection says the timer keeps running',
      (tester) async {
    await _pumpScreen(tester, _Running.new);

    await tester.tap(find.text('Ukončit výkaz'));
    await tester.pump();
    await tester.pump();

    expect(find.text(offlineStopMessage), findsOneWidget);
    expect(find.text('Ukončit výkaz'), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('opening the app without a connection shows a plain text',
      (tester) async {
    await _pumpScreen(tester, _Unreachable.new);

    expect(find.text(offlineLoadMessage), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.text('Zkusit znovu'), findsOneWidget);
    await _dispose(tester);
  });
}
