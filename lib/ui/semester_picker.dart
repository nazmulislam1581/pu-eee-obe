import 'package:flutter/material.dart';

import '../models.dart';
import '../services/db.dart';

/// Dropdown of semesters; starts at the active semester from settings.
class SemesterPicker extends StatelessWidget {
  final String? value;
  final ValueChanged<Semester> onChanged;
  final List<Semester> semesters;
  const SemesterPicker({super.key, required this.value, required this.onChanged, required this.semesters});

  @override
  Widget build(BuildContext context) {
    if (semesters.isEmpty) return const Text('No semester yet - add one in Settings.');
    final v = semesters.any((s) => s.id == value) ? value : semesters.first.id;
    return DropdownButton<String>(
      value: v,
      items: [for (final s in semesters) DropdownMenuItem(value: s.id, child: Text(s.name))],
      onChanged: (id) => onChanged(semesters.firstWhere((s) => s.id == id)),
    );
  }
}

/// Loads semesters and hands the chosen one to [builder].
class SemesterScope extends StatefulWidget {
  final String activeId;
  final Widget Function(BuildContext context, Semester? sem, List<Semester> all, Widget picker) builder;
  const SemesterScope({super.key, required this.activeId, required this.builder});
  @override
  State<SemesterScope> createState() => _SemesterScopeState();
}

class _SemesterScopeState extends State<SemesterScope> {
  String? chosen;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Semester>>(
      stream: Db.I.semesters(),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final all = snap.data!;
        final id = chosen ?? widget.activeId;
        Semester? sem;
        for (final s in all) {
          if (s.id == id) sem = s;
        }
        sem ??= all.isEmpty ? null : all.first;
        final picker = SemesterPicker(value: sem?.id, semesters: all, onChanged: (s) => setState(() => chosen = s.id));
        return widget.builder(context, sem, all, picker);
      },
    );
  }
}
