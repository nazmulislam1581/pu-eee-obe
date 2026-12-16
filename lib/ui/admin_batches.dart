import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
import '../services/db.dart';
import '../services/excel_io.dart';
import '../services/files.dart';
import 'common.dart';

/// Admin: create batches and keep the student list of every batch.
class AdminBatches extends StatelessWidget {
  final Session session;
  const AdminBatches({super.key, required this.session});

  Future<void> _create(BuildContext context) async {
    final name = await askText(context, 'Create new batch', label: 'Batch name or number', hint: 'e.g. 62');
    if (name == null || !context.mounted) return;
    final n = name.trim();
    final id = batchIdFromName(n);
    if (n.isEmpty || id.isEmpty) {
      snack(context, 'Enter a batch name, for example 62.', error: true);
      return;
    }
    final b = BatchRoster(id, n, []);
    final exists = await busy(context, () => Db.I.batchExists(id));
    if (exists != false) {
      // true = already there; null = the check failed (busy() already showed the error)
      if (exists == true && context.mounted) snack(context, 'Batch $n already exists.', error: true);
      return;
    }
    if (!context.mounted) return;
    var created = true;
    await busy(context, () async {
      try {
        await Db.I.createBatch(b);
      } catch (_) {
        created = false;
        rethrow;
      }
    });
    if (!created || !context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => BatchPage(batch: b)));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<BatchRoster>>(
      stream: Db.I.batches(),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final list = snap.data!;
        return ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            FilledButton.icon(onPressed: () => _create(context), icon: const Icon(Icons.group_add), label: const Text('Create new batch')),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Keep the student list of each batch here. Teachers (and you) can then add a whole batch to a course '
                'with "Add from batch list" in the course\'s Students tab.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          if (list.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No batches yet. Press "Create new batch" and enter, for example, 62.')))
          else
            Card(
              child: Column(children: [
                for (final b in list)
                  ListTile(
                    leading: CircleAvatar(child: Text(b.name.length > 3 ? b.name.substring(0, 3) : b.name, style: const TextStyle(fontSize: 12))),
                    title: Text(batchLabel(b.name), style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${b.students.length} student(s)'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BatchPage(batch: b))),
                    trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                      IconButton(
                        tooltip: 'Open student list',
                        icon: const Icon(Icons.edit),
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BatchPage(batch: b))),
                      ),
                      IconButton(
                        tooltip: 'Delete batch',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (await confirm(context, 'Delete ${batchLabel(b.name)}?',
                              'Only this student list is deleted. Students already added to courses stay there.',
                              ok: 'Delete', danger: true)) {
                            if (context.mounted) await busy(context, () => Db.I.deleteBatch(b.id), done: 'Deleted.');
                          }
                        },
                      ),
                    ]),
                  ),
              ]),
            ),
        ]);
      },
    );
  }
}

/// Edit the student list of one batch.
class BatchPage extends StatefulWidget {
  final BatchRoster batch;
  const BatchPage({super.key, required this.batch});
  @override
  State<BatchPage> createState() => _BatchPageState();
}

class _BatchPageState extends State<BatchPage> {
  late final List<Student> students = [for (final s in widget.batch.students) Student(s.id, s.name, widget.batch.name)];
  bool dirty = false;
  int version = 0;

  String get bname => widget.batch.name;

  void _changed({bool rebuildRows = false}) => setState(() {
        dirty = true;
        if (rebuildRows) version++;
      });

  int _merge(List<Student> incoming) {
    var added = 0;
    for (final s in incoming) {
      final i = students.indexWhere((x) => x.id == s.id);
      if (i >= 0) {
        if (s.name.isNotEmpty) students[i].name = s.name;
      } else {
        students.add(Student(s.id, s.name, bname));
        added++;
      }
    }
    return added;
  }

  Future<void> _paste() async {
    final text = await askText(context, 'Paste student list for ${batchLabel(bname)}',
        label: 'Student ID and Name (copy two columns from Excel and paste here)',
        hint: '2026751001\tRafiul Hasan\n2026751002\tNusrat Jahan',
        lines: 14);
    if (text == null || text.trim().isEmpty) return;
    final list = studentsFromTable(parseDelimited(text));
    final added = _merge(list);
    _changed(rebuildRows: true);
    if (mounted) snack(context, '$added student(s) added, ${list.length - added} updated. Press Save.');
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
      _changed(rebuildRows: true);
      if (mounted) snack(context, '$added student(s) added, ${list.length - added} updated. Press Save.');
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
    if (students.any((s) => s.id == list.first.id)) {
      if (mounted) snack(context, 'ID ${list.first.id} is already in the list.', error: true);
      return;
    }
    students.add(Student(list.first.id, list.first.name, bname));
    _changed(rebuildRows: true);
  }

  Future<bool> _save() async {
    widget.batch.students = [for (final s in students) Student(s.id, s.name, bname)];
    var ok = true;
    await busy(context, () async {
      try {
        await Db.I.saveBatch(widget.batch);
      } catch (_) {
        ok = false;
        rethrow; // busy() shows the error
      }
    }, done: 'Saved ${students.length} student(s) in ${batchLabel(bname)}.');
    if (ok && mounted) setState(() => dirty = false);
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final save = await confirm(context, 'Unsaved changes', 'Save the student list of ${batchLabel(bname)} before leaving?', ok: 'Save and leave');
        if (!save) return;
        await _save();
        if (mounted && !dirty) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('${batchLabel(bname)}  -  ${students.length} student(s)'),
          actions: [
            Center(child: Text(dirty ? 'Unsaved changes' : 'Saved', style: TextStyle(fontSize: 12, color: dirty ? Colors.orange.shade800 : Colors.black54))),
            IconButton(tooltip: 'Save', onPressed: dirty ? _save : null, icon: const Icon(Icons.save)),
            const SizedBox(width: 6),
          ],
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SectionCard(
            title: 'Students of ${batchLabel(bname)}',
            actions: [
              FilledButton.tonalIcon(onPressed: _paste, icon: const Icon(Icons.content_paste), label: const Text('Paste from Excel')),
              OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.upload_file), label: const Text('Import .xlsx / .csv')),
              OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.person_add), label: const Text('Add one')),
              OutlinedButton.icon(
                onPressed: () => downloadBytes(studentTemplate(), 'Student list template.xlsx', kXlsxMime),
                icon: const Icon(Icons.download),
                label: const Text('Template'),
              ),
              if (students.length > 1)
                TextButton(
                  onPressed: () {
                    students.sort((a, b) => a.id.compareTo(b.id));
                    _changed(rebuildRows: true);
                  },
                  child: const Text('Sort by ID'),
                ),
              if (students.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    if (await confirm(context, 'Remove all students of ${batchLabel(bname)}?', 'Press Save afterwards to keep the change.',
                        ok: 'Remove all', danger: true)) {
                      students.clear();
                      _changed(rebuildRows: true);
                    }
                  },
                  child: Text('Remove all', style: TextStyle(color: Colors.red.shade700)),
                ),
            ],
            child: students.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('No students yet. Copy the ID and Name columns from your list in Excel and use "Paste from Excel", then press Save.'),
                  )
                : Column(children: [
                    for (var i = 0; i < students.length; i++)
                      Container(
                        key: ValueKey('$version-${students[i].id}'),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
                        child: Row(children: [
                          SizedBox(width: 44, child: Text('${i + 1}', textAlign: TextAlign.center)),
                          SizedBox(width: 140, child: Text(students[i].id, style: const TextStyle(fontWeight: FontWeight.w600))),
                          Expanded(
                            child: TextFormField(
                              initialValue: students[i].name,
                              decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Name'),
                              onChanged: (v) {
                                students[i].name = v;
                                if (!dirty) setState(() => dirty = true);
                              },
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () {
                              students.removeAt(i);
                              _changed(rebuildRows: true);
                            },
                          ),
                        ]),
                      ),
                  ]),
          ),
        ]),
      ),
    );
  }
}
