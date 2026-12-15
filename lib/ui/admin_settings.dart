import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
import '../services/db.dart';
import 'common.dart';

class AdminSettings extends StatefulWidget {
  final Session session;
  const AdminSettings({super.key, required this.session});
  @override
  State<AdminSettings> createState() => _AdminSettingsState();
}

class _AdminSettingsState extends State<AdminSettings> {
  late ObeSettings s = widget.session.settings;
  late final inst = TextEditingController(text: s.institution);
  late final dept = TextEditingController(text: s.department);
  late final thr = TextEditingController(text: fnum(s.threshold));
  late final target = TextEditingController(text: fnum(s.poTarget));
  late final List<List<TextEditingController>> bm = [
    for (final b in s.benchmarks) [TextEditingController(text: fnum(b.pct)), TextEditingController(text: '${b.level}'), TextEditingController(text: b.remark)]
  ];

  Future<void> _save() async {
    final t = double.tryParse(thr.text.trim());
    final pt = double.tryParse(target.text.trim());
    final bms = <Benchmark>[];
    for (final r in bm) {
      final p = double.tryParse(r[0].text.trim());
      final l = int.tryParse(r[1].text.trim());
      if (p == null || l == null) {
        snack(context, 'Benchmark rows need a number for % and level.', error: true);
        return;
      }
      bms.add(Benchmark(p, l, r[2].text.trim()));
    }
    if (t == null || t <= 0 || t > 100 || pt == null) {
      snack(context, 'Check the threshold (1-100) and PO target.', error: true);
      return;
    }
    s = s.copyWith(institution: inst.text.trim(), department: dept.text.trim(), threshold: t, poTarget: pt, benchmarks: bms);
    await busy(context, () => Db.I.saveSettings(s), done: 'Settings saved. Results everywhere use the new values.');
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      SectionCard(
        title: 'Institution',
        child: Column(children: [
          TextField(controller: inst, decoration: const InputDecoration(labelText: 'Institution')),
          TextField(controller: dept, decoration: const InputDecoration(labelText: 'Department')),
        ]),
      ),
      SectionCard(
        title: 'Attainment rules',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 380,
            child: TextField(controller: thr, decoration: const InputDecoration(labelText: "Competence threshold (% of a CO's marks a student must get)")),
          ),
          const SizedBox(height: 14),
          const Text('Attainment level from the % of students who reach the threshold:'),
          for (final r in bm)
            Row(children: [
              SizedBox(width: 120, child: TextField(controller: r[0], decoration: const InputDecoration(labelText: '% of students'))),
              const SizedBox(width: 12),
              SizedBox(width: 80, child: TextField(controller: r[1], decoration: const InputDecoration(labelText: 'Level'))),
              const SizedBox(width: 12),
              SizedBox(width: 140, child: TextField(controller: r[2], decoration: const InputDecoration(labelText: 'Remark'))),
            ]),
          const SizedBox(height: 14),
          SizedBox(width: 260, child: TextField(controller: target, decoration: const InputDecoration(labelText: 'Target attainment level for POs / COs'))),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save settings')),
        ]),
      ),
      SectionCard(
        title: 'Semesters',
        actions: [
          FilledButton.tonalIcon(
            onPressed: () async {
              final name = await askText(context, 'New semester', label: 'Name, e.g. Spring 2027');
              if (name == null || name.trim().isEmpty || !context.mounted) return;
              await busy(context, () async {
                final id = await Db.I.addSemester(name.trim());
                if (widget.session.settings.activeSemesterId.isEmpty) {
                  await Db.I.saveSettings(widget.session.settings.copyWith(activeSemesterId: id));
                }
              }, done: 'Semester added.');
            },
            icon: const Icon(Icons.add),
            label: const Text('Add semester'),
          ),
        ],
        child: StreamBuilder<List<Semester>>(
          stream: Db.I.semesters(),
          builder: (context, snap) {
            if (!snap.hasData) return const LinearProgressIndicator();
            final active = widget.session.settings.activeSemesterId;
            return Column(children: [
              for (final sem in snap.data!)
                ListTile(
                  dense: true,
                  title: Text(sem.name),
                  leading: Icon(sem.id == active ? Icons.radio_button_checked : Icons.radio_button_off, color: kBrand),
                  subtitle: sem.id == active ? const Text('Active semester (shown first everywhere)') : null,
                  onTap: () => busy(context, () => Db.I.saveSettings(widget.session.settings.copyWith(activeSemesterId: sem.id)),
                      done: '${sem.name} is now active.'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirm(context, 'Delete ${sem.name}?',
                          'Only the semester name is deleted; delete its offerings first in Offerings.', ok: 'Delete', danger: true)) {
                        if (context.mounted) await busy(context, () => Db.I.deleteSemester(sem.id));
                      }
                    },
                  ),
                ),
              if (snap.data!.isEmpty) const Text('No semesters yet.'),
            ]);
          },
        ),
      ),
    ]);
  }
}
