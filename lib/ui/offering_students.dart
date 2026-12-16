import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
import '../services/db.dart';
import '../services/excel_io.dart';
import '../services/files.dart';
import 'common.dart';

class StudentsTab extends StatefulWidget {
  final Offering o;
  final bool canEdit;
  final VoidCallback onChanged;
  const StudentsTab({super.key, required this.o, required this.canEdit, required this.onChanged});

  @override
  State<StudentsTab> createState() => _StudentsTabState();
}

class _StudentsTabState extends State<StudentsTab> {
  Offering get o => widget.o;
  int _version = 0;
  String? _filter; // batch shown (null = all)
  final _newBatch = TextEditingController(); // batch given to students that are pasted / imported / added

  @override
  void dispose() {
    _newBatch.dispose();
    super.dispose();
  }

  List<Student> get _shown {
    if (_filter != null && !o.batches.contains(_filter)) _filter = null;
    return o.studentsOf(_filter);
  }

  void _changed() {
    setState(() => _version++);
    widget.onChanged();
  }

  int _merge(List<Student> incoming) {
    var added = 0;
    for (final s in incoming) {
      final i = o.students.indexWhere((x) => x.id == s.id);
      if (i >= 0) {
        if (s.name.isNotEmpty) o.students[i].name = s.name;
        if (s.batch.isNotEmpty) o.students[i].batch = s.batch;
      } else {
        o.students.add(s);
        added++;
      }
    }
    return added;
  }

  Future<void> _paste() async {
    final text = await askText(context, 'Paste student list',
        label: 'Student ID, Name and (optional) Batch - copy the columns from Excel and paste here',
        hint: '2026751001\tRafiul Hasan\t62\n2026751002\tNusrat Jahan\t62',
        lines: 14);
    if (text == null || text.trim().isEmpty) return;
    final list = studentsFromTable(parseDelimited(text), defaultBatch: _newBatch.text);
    final added = _merge(list);
    _changed();
    if (mounted) snack(context, '$added student(s) added, ${list.length - added} updated.');
  }

  Future<void> _import() async {
    try {
      final f = await pickFile(accept: '.xlsx,.csv,.txt');
      if (f == null) return;
      final list = studentsFromTable(readTable(f.name, f.bytes), defaultBatch: _newBatch.text);
      if (list.isEmpty) {
        if (mounted) snack(context, 'No students found. Use columns: Student ID, Name.', error: true);
        return;
      }
      final added = _merge(list);
      _changed();
      if (mounted) snack(context, '$added student(s) added, ${list.length - added} updated.');
    } catch (e) {
      if (mounted) snack(context, 'Could not read the file: $e', error: true);
    }
  }

  Future<void> _fromBatches() async {
    final List<BatchRoster> all;
    try {
      all = (await Db.I.batchesOnce()).where((b) => b.students.isNotEmpty).toList();
    } catch (e) {
      if (mounted) snack(context, 'Could not load the batch lists: $e', error: true);
      return;
    }
    if (!mounted) return;
    if (all.isEmpty) {
      snack(context, 'No batch student lists yet. The OBE admin can create them in Admin > Batches.', error: true);
      return;
    }
    final picked = <String>{};
    final chosen = await showDialog<List<BatchRoster>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Add students from batch lists'),
          content: SizedBox(
            width: 420,
            child: ListView(shrinkWrap: true, children: [
              const Text('Tick the batch(es) whose students are in this course. Students already in the list keep their marks.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              for (final b in all)
                CheckboxListTile(
                  value: picked.contains(b.id),
                  title: Text(batchLabel(b.name)),
                  subtitle: Text('${b.students.length} student(s)'),
                  onChanged: (v) => set(() => v == true ? picked.add(b.id) : picked.remove(b.id)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(
              onPressed: picked.isEmpty ? null : () => Navigator.pop(c, [for (final b in all) if (picked.contains(b.id)) b]),
              child: const Text('Add students'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || chosen.isEmpty) return;
    final incoming = [for (final b in chosen) for (final x in b.students) Student(x.id, x.name, b.name)];
    final added = _merge(incoming);
    _changed();
    if (mounted) snack(context, '$added student(s) added, ${incoming.length - added} already in the list (batch updated).');
  }

  Future<void> _add() async {
    final id = TextEditingController();
    final name = TextEditingController();
    final batchC = TextEditingController(text: _newBatch.text.isNotEmpty ? _newBatch.text : (_filter ?? ''));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add student'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: id, autofocus: true, decoration: const InputDecoration(labelText: 'Student ID')),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: batchC, decoration: const InputDecoration(labelText: 'Batch (optional, e.g. 62)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true) return;
    final list = studentsFromTable([
      [id.text.trim(), name.text.trim(), batchC.text.trim()]
    ]);
    if (list.isEmpty) return;
    if (o.students.any((s) => s.id == list.first.id)) {
      if (mounted) snack(context, 'ID ${list.first.id} is already in the list.', error: true);
      return;
    }
    o.students.add(list.first);
    _changed();
  }

  void _remove(Student s) {
    o.students.removeWhere((x) => x.id == s.id);
    for (final a in o.assessments) {
      a.marks.remove(s.id);
    }
    _changed();
  }

  Future<void> _setBatch() async {
    final shown = _shown;
    final v = await askText(context, 'Set batch',
        label: 'Batch for the ${shown.length} student(s) shown (leave empty to clear)', hint: '62');
    if (v == null) return;
    for (final st in shown) {
      st.batch = v.trim();
    }
    _changed();
  }

  Future<void> _removeAll() async {
    if (!await confirm(context, 'Remove all students?', 'This also deletes all marks entered for them.', ok: 'Remove all', danger: true)) {
      return;
    }
    o.students.clear();
    for (final a in o.assessments) {
      a.marks.clear();
    }
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final ed = widget.canEdit;
    final shown = _shown;
    final batches = o.batches;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SectionCard(
        title: 'Students (${o.students.length})',
        actions: [
          if (ed) FilledButton.icon(onPressed: _fromBatches, icon: const Icon(Icons.groups), label: const Text('Add from batch list')),
          if (ed) FilledButton.tonalIcon(onPressed: _paste, icon: const Icon(Icons.content_paste), label: const Text('Paste from Excel')),
          if (ed) OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.upload_file), label: const Text('Import .xlsx / .csv')),
          if (ed) OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.person_add), label: const Text('Add one')),
          OutlinedButton.icon(
            onPressed: () => downloadBytes(studentTemplate(), 'Student list template.xlsx', kXlsxMime),
            icon: const Icon(Icons.download),
            label: const Text('Template'),
          ),
          if (ed && o.students.length > 1)
            TextButton(
              onPressed: () {
                o.students.sort((a, b) {
                  final c = compareBatch(a.batch, b.batch);
                  return c != 0 ? c : a.id.compareTo(b.id);
                });
                _changed();
              },
              child: const Text('Sort by batch, ID'),
            ),
          if (ed && o.students.isNotEmpty)
            TextButton(onPressed: _removeAll, child: Text('Remove all', style: TextStyle(color: Colors.red.shade700))),
        ],
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(
                  width: 250,
                  child: TextField(
                    controller: _newBatch,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      labelText: 'Batch for pasted / imported students',
                      hintText: 'e.g. 62',
                    ),
                  ),
                ),
                const Text(
                    'Used for rows that have no Batch column. You can also put a Batch column (3rd column) in the list, '
                    'so one list can contain several batches.',
                    style: TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ),
          if (o.students.isNotEmpty && (batches.length > 1 || o.hasBatches))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const Text('Show:', style: TextStyle(fontWeight: FontWeight.w600)),
                ChoiceChip(label: Text('All (${o.students.length})'), selected: _filter == null, onSelected: (_) => setState(() => _filter = null)),
                for (final b in batches)
                  ChoiceChip(
                    label: Text('${batchLabel(b)} (${o.studentsOf(b).length})'),
                    selected: _filter == b,
                    onSelected: (_) => setState(() => _filter = b),
                  ),
                if (ed && shown.isNotEmpty)
                  TextButton.icon(onPressed: _setBatch, icon: const Icon(Icons.edit, size: 16), label: Text('Set batch of ${shown.length} shown')),
              ]),
            )
          else if (ed && o.students.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: TextButton.icon(onPressed: _setBatch, icon: const Icon(Icons.edit, size: 16), label: const Text('Set batch for all students')),
            ),
          if (o.students.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('No students yet. Use "Add from batch list" (lists kept by the OBE admin), or copy the ID, Name (and Batch) columns from your class list in Excel and use "Paste from Excel".'),
            )
          else
            Column(children: [
              Container(
                color: const Color(0xFFDDEBF7),
                child: Row(children: [
                  const SizedBox(width: 44, child: Text('Sl', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600))),
                  const SizedBox(width: 140, child: Text('Student ID', style: TextStyle(fontWeight: FontWeight.w600))),
                  const Expanded(child: Text('Name', style: TextStyle(fontWeight: FontWeight.w600))),
                  const SizedBox(width: 90, child: Text('Batch', style: TextStyle(fontWeight: FontWeight.w600))),
                  if (ed) const SizedBox(width: 48),
                ]),
              ),
              for (var i = 0; i < shown.length; i++)
                Container(
                  key: ValueKey('$_version-${shown[i].id}'),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
                  child: Row(children: [
                    SizedBox(width: 44, child: Text('${i + 1}', textAlign: TextAlign.center)),
                    SizedBox(width: 140, child: Text(shown[i].id, style: const TextStyle(fontWeight: FontWeight.w600))),
                    Expanded(
                      child: ed
                          ? TextFormField(
                              initialValue: shown[i].name,
                              decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Name'),
                              onChanged: (v) {
                                shown[i].name = v;
                                widget.onChanged();
                              },
                            )
                          : Padding(padding: const EdgeInsets.all(8), child: Text(shown[i].name)),
                    ),
                    SizedBox(
                      width: 90,
                      child: ed
                          ? TextFormField(
                              initialValue: shown[i].batch,
                              decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: '-'),
                              onChanged: (v) {
                                shown[i].batch = v.trim();
                                widget.onChanged();
                              },
                              onFieldSubmitted: (_) => _changed(),
                            )
                          : Text(shown[i].batch.isEmpty ? '-' : shown[i].batch),
                    ),
                    if (ed)
                      IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () => _remove(shown[i]),
                      ),
                  ]),
                ),
            ]),
        ]),
      ),
    ]);
  }
}
