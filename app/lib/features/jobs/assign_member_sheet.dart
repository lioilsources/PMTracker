import 'package:flutter/material.dart';

const _roleNames = {
  'admin': 'Správce',
  'manager': 'Vedoucí',
  'member': 'Pracovník',
};

/// People of the company who are not on the job yet, sorted by name.
List<Map<String, dynamic>> unassignedMembers(
  List<Map<String, dynamic>> profiles,
  List<Map<String, dynamic>> assignments,
) {
  final assigned = {for (final a in assignments) a['member_id']};
  return profiles.where((p) => !assigned.contains(p['id'])).toList()
    ..sort((a, b) => ((a['full_name'] as String?) ?? '')
        .toLowerCase()
        .compareTo(((b['full_name'] as String?) ?? '').toLowerCase()));
}

/// Bottom sheet that returns the id of the chosen person.
class AssignMemberSheet extends StatelessWidget {
  final List<Map<String, dynamic>> candidates;
  const AssignMemberSheet({super.key, required this.candidates});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Koho přiřadit',
                style: Theme.of(context).textTheme.titleMedium),
          ),
          const Divider(height: 1),
          if (candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Všichni z firmy už na zakázce jsou.'),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: candidates.length,
                itemBuilder: (ctx, i) {
                  final p = candidates[i];
                  final role = p['role'] as String?;
                  return ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text((p['full_name'] as String?) ?? '-'),
                    subtitle: Text(_roleNames[role] ?? role ?? ''),
                    onTap: () => Navigator.pop(ctx, p['id'] as String),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
