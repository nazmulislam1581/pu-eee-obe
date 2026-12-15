import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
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
      } else {
        o.students.add(s);
        added++;
      }
    }
    return added;
  }

  Future<void> _paste() async {
    final text = await askText(context, 'Paste student list',
        label: 'Student ID and Name (copy two columns from Excel and paste here)',
        hint: '2026751001\tRafiul Hasan\n2026751002\tNusrat Jahan',
        lines: 14);
    if (text == null || text.trim().isEmpty) return;
    final list = studentsFromTable(parseDelimited(text));
    final added = _merge(list);
    _changed();
    if (mounted) snack(context, '$added student(s) added, ${list.length - added} updated.');
  }

  Future<void> _import() async {
    try {
      final f = await pickFile(accept: '.xlsx,.csv,.txt');
      if (f == null) return;
      final list = studentsFromTable(readTable(f.name, f.bytes));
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

  Future<void> _add() async {
    final id = TextEditingController();
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add student'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: id, autofocus: true, decoration: const InputDecoration(labelText: 'Student ID')),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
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
      [id.text.trim(), name.text.trim()]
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
    return ListView(padding: const EdgeInsets.all(16), children: [
      SectionCard(
        title: 'Students (${o.students.length})',
        actions: [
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
                o.students.sort((a, b) => a.id.compareTo(b.id));
                _changed();
              },
              child: const Text('Sort by ID'),
            ),
          if (ed && o.students.isNotEmpty)
            TextButton(onPressed: _removeAll, child: Text('Remove all', style: TextStyle(color: Colors.red.shade700))),
        ],
        child: o.students.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: Text('No students yet. Copy the ID and Name columns from your class list in Excel and use "Paste from Excel".'),
              )
            : Column(children: [
                for (var i = 0; i < o.students.length; i++)
                  Container(
                    key: ValueKey('$_version-${o.students[i].id}'),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
                    child: Row(children: [
                      SizedBox(width: 44, child: Text('${i + 1}', textAlign: TextAlign.center)),
                      SizedBox(width: 140, child: Text(o.students[i].id, style: const TextStyle(fontWeight: FontWeight.w600))),
                      Expanded(
                        child: ed
                            ? TextFormField(
                                initialValue: o.students[i].name,
                                decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Name'),
                                onChanged: (v) {
                                  o.students[i].name = v;
                                  widget.onChanged();
                                },
                              )
                            : Padding(padding: const EdgeInsets.all(8), child: Text(o.students[i].name)),
                      ),
                      if (ed)
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () => _remove(o.students[i]),
                        ),
                    ]),
                  ),
              ]),
      ),
    ]);
  }
}
