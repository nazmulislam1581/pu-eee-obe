import 'package:flutter/material.dart';

import '../models.dart';
import '../services/db.dart';
import '../engine/obe_engine.dart';
import 'common.dart';
import 'offering_page.dart';
import 'semester_picker.dart';

class AdminOfferings extends StatefulWidget {
  final Session session;
  const AdminOfferings({super.key, required this.session});
  @override
  State<AdminOfferings> createState() => _AdminOfferingsState();
}

class _AdminOfferingsState extends State<AdminOfferings> {
  String filterStatus = 'all';
  String search = '';

  @override
  Widget build(BuildContext context) {
    return SemesterScope(
      activeId: widget.session.settings.activeSemesterId,
      builder: (context, sem, all, picker) {
        if (sem == null) return const Center(child: Text('Create a semester first (Settings).'));
        return StreamBuilder<List<Staff>>(
          stream: Db.I.staffList(),
          builder: (context, staffSnap) => StreamBuilder<List<Course>>(
            stream: Db.I.courses(),
            builder: (context, courseSnap) => StreamBuilder<List<Offering>>(
              stream: Db.I.offeringsForSemester(sem.id),
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
                if (!snap.hasData || !staffSnap.hasData || !courseSnap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return _body(context, sem, picker, snap.data!, staffSnap.data!.where((s) => s.active).toList(), courseSnap.data!);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, Semester sem, Widget picker, List<Offering> offs, List<Staff> staff, List<Course> courses) {
    final q = search.toLowerCase();
    final shown = offs
        .where((o) => filterStatus == 'all' || o.status == filterStatus)
        .where((o) => q.isEmpty || '${o.code} ${o.title} ${o.teacherName} ${o.section}'.toLowerCase().contains(q))
        .toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 14, runSpacing: 8, children: [
        const Text('Semester:', style: TextStyle(fontWeight: FontWeight.w600)),
        picker,
        FilledButton.icon(
          onPressed: courses.isEmpty ? null : () => _create(context, sem, courses, staff),
          icon: const Icon(Icons.add),
          label: const Text('New offering'),
        ),
        OutlinedButton.icon(
          onPressed: courses.isEmpty ? null : () => _bulk(context, sem, courses, offs),
          icon: const Icon(Icons.playlist_add),
          label: const Text('Bulk create by Level-Term'),
        ),
        DropdownButton<String>(
          value: filterStatus,
          items: const [
            DropdownMenuItem(value: 'all', child: Text('All statuses')),
            DropdownMenuItem(value: 'draft', child: Text('Draft')),
            DropdownMenuItem(value: 'submitted', child: Text('Submitted')),
            DropdownMenuItem(value: 'approved', child: Text('Approved')),
          ],
          onChanged: (v) => setState(() => filterStatus = v ?? 'all'),
        ),
        SizedBox(
          width: 220,
          child: TextField(
            decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Search'),
            onChanged: (v) => setState(() => search = v),
          ),
        ),
      ]),
      if (courses.isEmpty)
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text('No courses yet. Go to Courses and press "Import curriculum".'),
        ),
      const SizedBox(height: 12),
      Card(
        child: Column(children: [
          for (final o in shown)
            ListTile(
              dense: true,
              title: Text('${o.code}  ${o.title}  -  Section ${o.section}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${typeLabel(o.type)}  |  ${o.levelTerm}  |  ${o.students.length} students'
                  '${o.results != null ? '  |  Avg CO ${f2(o.storedAvgCo)}' : ''}'),
              leading: StatusChip(o.status),
              trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                SizedBox(
                  width: 210,
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: staff.any((t) => t.email == o.teacherEmail) ? o.teacherEmail : '',
                    items: [
                      const DropdownMenuItem(value: '', child: Text('- assign teacher -')),
                      for (final t in staff) DropdownMenuItem(value: t.email, child: Text(t.name.isEmpty ? t.email : t.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) {
                      Staff? t;
                      for (final x in staff) {
                        if (x.email == v) t = x;
                      }
                      busy(context, () => Db.I.assignTeacher(o.id, t), done: 'Teacher assigned.');
                    },
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    final me = widget.session.email;
                    if (v == 'open') {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => OfferingPage(offeringId: o.id, session: widget.session)));
                    } else if (v == 'approve') {
                      await busy(context, () => Db.I.setStatus(o.id, 'approved', me), done: 'Approved.');
                    } else if (v == 'draft') {
                      await busy(context, () => Db.I.setStatus(o.id, 'draft', me), done: 'Returned to draft.');
                    } else if (v == 'refresh') {
                      final c = courses.where((c) => c.id == o.courseId).toList();
                      if (c.isEmpty) return;
                      if (await confirm(context, 'Refresh COs and mapping?',
                          'Copies the current COs and CO-PO mapping of ${o.code} from Courses into this offering. Questions and marks stay.')) {
                        if (context.mounted) await busy(context, () => Db.I.refreshFromCourse(o, c.first), done: 'Updated.');
                      }
                    } else if (v == 'delete') {
                      if (await confirm(context, 'Delete ${o.code} section ${o.section}?', 'All students and marks of this offering will be deleted.',
                          ok: 'Delete', danger: true)) {
                        if (context.mounted) await busy(context, () => Db.I.deleteOffering(o.id), done: 'Deleted.');
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'open', child: Text('Open')),
                    if (o.status == 'submitted') const PopupMenuItem(value: 'approve', child: Text('Approve')),
                    if (o.status != 'draft') const PopupMenuItem(value: 'draft', child: Text('Return to teacher (draft)')),
                    const PopupMenuItem(value: 'refresh', child: Text('Refresh COs / mapping from course')),
                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ]),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => OfferingPage(offeringId: o.id, session: widget.session))),
            ),
          if (shown.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No offerings.')),
        ]),
      ),
    ]);
  }

  /// Batch lists that have students (kept by the admin in Admin > Batches).
  Future<List<BatchRoster>> _rosters() async {
    try {
      return (await Db.I.batchesOnce()).where((b) => b.students.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  Widget _batchPicker(List<BatchRoster> rosters, Set<String> picked, void Function(void Function()) set) {
    if (rosters.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text('No batch student lists yet (Admin > Batches). Students can be added later from the course.',
            style: TextStyle(fontSize: 12, color: Colors.black54)),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 10),
      const Text('Batch (optional) - its students are added to the offering',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final b in rosters)
          FilterChip(
            label: Text('${batchLabel(b.name)} (${b.students.length})'),
            selected: picked.contains(b.id),
            onSelected: (v) => set(() => v ? picked.add(b.id) : picked.remove(b.id)),
          ),
      ]),
    ]);
  }

  Future<void> _create(BuildContext context, Semester sem, List<Course> courses, List<Staff> staff) async {
    final rosters = await _rosters();
    if (!context.mounted) return;
    final picked = <String>{};
    Course? course;
    Staff? teacher;
    final section = TextEditingController(text: 'A');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('New offering - ${sem.name}'),
          content: SizedBox(
            width: 520,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Autocomplete<Course>(
                displayStringForOption: (x) => '${x.code}  ${x.title}',
                optionsBuilder: (v) {
                  final q = v.text.toLowerCase();
                  return courses.where((x) => '${x.code} ${x.title}'.toLowerCase().contains(q));
                },
                onSelected: (x) => set(() => course = x),
                fieldViewBuilder: (ctx, ctl, focus, onSubmit) => TextField(
                  controller: ctl,
                  focusNode: focus,
                  decoration: const InputDecoration(labelText: 'Course (type code or title)'),
                ),
              ),
              TextField(controller: section, decoration: const InputDecoration(labelText: 'Section')),
              _batchPicker(rosters, picked, set),
              const SizedBox(height: 8),
              DropdownButton<String>(
                isExpanded: true,
                value: teacher?.email ?? '',
                items: [
                  const DropdownMenuItem(value: '', child: Text('Teacher (can be assigned later)')),
                  for (final t in staff) DropdownMenuItem(value: t.email, child: Text('${t.name}  <${t.email}>')),
                ],
                onChanged: (v) => set(() {
                  teacher = null;
                  for (final t in staff) {
                    if (t.email == v) teacher = t;
                  }
                }),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: course == null ? null : () => Navigator.pop(c, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true || course == null || !context.mounted) return;
    final o = Offering.fromCourse(course!, sem, section.text.trim().isEmpty ? 'A' : section.text.trim().toUpperCase(), teacher);
    final n = o.addRosterStudents(rosters.where((b) => picked.contains(b.id)));
    await busy(context, () => Db.I.createOffering(o),
        done: n == 0 ? 'Offering created.' : 'Offering created with $n student(s) from the selected batch(es).');
  }

  Future<void> _bulk(BuildContext context, Semester sem, List<Course> courses, List<Offering> existing) async {
    final rosters = await _rosters();
    if (!context.mounted) return;
    final picked = <String>{};
    final chosen = <String>{};
    final sections = TextEditingController(text: 'A');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('Bulk create offerings - ${sem.name}'),
          content: SizedBox(
            width: 520,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Creates one offering per course and section for the chosen Level-Terms. Existing ones are skipped. '
                  'Assign teachers afterwards.'),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final lt in kLevelTerms)
                  FilterChip(
                    label: Text('$lt (${courses.where((x) => x.levelTerm == lt).length})'),
                    selected: chosen.contains(lt),
                    onSelected: (v) => set(() => v ? chosen.add(lt) : chosen.remove(lt)),
                  ),
              ]),
              TextField(controller: sections, decoration: const InputDecoration(labelText: 'Sections (comma separated, e.g. A, B)')),
              _batchPicker(rosters, picked, set),
              if (rosters.isNotEmpty)
                const Text('The students of the selected batch(es) are added to every offering created here, whatever the section. '
                    'For a class split into sections, create the sections one by one instead.',
                    style: TextStyle(fontSize: 11, color: Colors.black54)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true || chosen.isEmpty || !context.mounted) return;
    final secs = sections.text.split(',').map((s) => s.trim().toUpperCase()).where((s) => s.isNotEmpty).toList();
    final have = {for (final o in existing) '${o.courseId}|${o.section}'};
    var n = 0;
    await busy(context, () async {
      for (final c in courses.where((x) => chosen.contains(x.levelTerm))) {
        for (final s in secs) {
          if (have.contains('${c.id}|$s')) continue;
          final o = Offering.fromCourse(c, sem, s, null);
          o.addRosterStudents(rosters.where((b) => picked.contains(b.id)));
          await Db.I.createOffering(o);
          n++;
        }
      }
    });
    if (context.mounted) snack(context, '$n offering(s) created.');
  }
}
