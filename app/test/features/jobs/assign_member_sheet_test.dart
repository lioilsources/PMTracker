import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pmtracker/features/jobs/assign_member_sheet.dart';

const _profiles = <Map<String, dynamic>>[
  {'id': 'p3', 'full_name': 'Zdeněk Malý', 'role': 'member'},
  {'id': 'p1', 'full_name': 'Alena Dvořáková', 'role': 'manager'},
  {'id': 'p2', 'full_name': 'Karel Novák', 'role': 'member'},
];

void main() {
  test('unassignedMembers leaves out people already on the job', () {
    final rest = unassignedMembers(_profiles, [
      {'job_id': 'j1', 'member_id': 'p2'},
    ]);
    expect(rest.map((p) => p['id']), ['p1', 'p3']);
  });

  testWidgets('tapping a person returns their id', (tester) async {
    String? chosen;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            child: const Text('open'),
            onPressed: () async {
              chosen = await showModalBottomSheet<String>(
                context: context,
                builder: (_) => AssignMemberSheet(
                    candidates: unassignedMembers(_profiles, const [])),
              );
            },
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Koho přiřadit'), findsOneWidget);
    expect(find.text('Vedoucí'), findsOneWidget);

    await tester.tap(find.text('Karel Novák'));
    await tester.pumpAndSettle();
    expect(chosen, 'p2');
  });

  testWidgets('nobody left to assign is said plainly', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AssignMemberSheet(candidates: [])),
    ));
    expect(find.text('Všichni z firmy už na zakázce jsou.'), findsOneWidget);
  });
}
