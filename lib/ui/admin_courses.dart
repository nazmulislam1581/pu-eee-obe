import 'package:flutter/material.dart';

import '../models.dart';
import '../services/db.dart';
import 'common.dart';

class AdminCourses extends StatefulWidget {
  final Session session;
  const AdminCourses({super.key, required this.session});
  @override
  State<AdminCourses> createState() => _AdminCoursesState();
}

class _AdminCoursesState extends State<AdminCourses> {
  String search = '';

  Future<void> _import(bool overwrite) async {
    if (overwrite &&
        !await confirm(context, 'Overwrite courses?',
            'All courses will be reset to the curriculum (COs and CO-PO mapping). Your edits to courses will be lost. '
                'Existing offerings are not changed.',
            ok: 'Overwrite', danger: true)) {
      return;
    }
    if (!mounted) return;
    final n = await busy(context, () => Db.I.importCurriculum(overwrite: overwrite));
    if (mounted && n != null) snack(context, '$n course(s) imported from the curriculum.');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Course>>(
      stream: Db.I.courses(),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final q = search.toLowerCase();
        final list = snap.data!.where((c) => q.isEmpty || '${c.code} ${c.title} ${c.levelTerm}'.toLowerCase().contains(q)).toList();
        return ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
            FilledButton.icon(onPressed: () => _import(false), icon: const Icon(Icons.download), label: const Text('Import curriculum (add missing)')),
            OutlinedButton(onPressed: () => _import(true), child: const Text('Reset all to curriculum')),
            OutlinedButton.icon(
              onPressed: () => _edit(context, null),
              icon: const Icon(Icons.add),
              label: const Text('New course'),
            ),
            SizedBox(
              width: 240,
              child: TextField(
                decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Search courses'),
                onChanged: (v) => setState(() => search = v),
              ),
            ),
            Text('${snap.data!.length} courses'),
          ]),
          const SizedBox(height: 6),
          const Text('Source: PU EEE B.Sc. Bi-semester OBE Curriculum (Jan 2024). Curriculum ticks are imported as mapping level 3.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 10),
          Card(
            child: Column(children: [
              for (final c in list)
                ListTile(
                  dense: true,
                  title: Text('${c.code}  ${c.title}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${typeLabel(c.type)}  |  ${fnum(c.credit)} credit  |  ${c.levelTerm}  |  ${c.category}  |  ${c.cos.length} COs'
                      '${c.note.isNotEmpty ? '  |  Note: ${c.note}' : ''}'),
                  trailing: const Icon(Icons.edit),
                  onTap: () => _edit(context, c),
                ),
              if (list.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No courses. Press "Import curriculum".')),
            ]),
          ),
        ]);
      },
    );
  }

  Future<void> _edit(BuildContext context, Course? c) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CourseEditor(course: c)));
  }
}

class CourseEditor extends StatefulWidget {
  final Course? course;
  const CourseEditor({super.key, this.course});
  @override
  State<CourseEditor> createState() => _CourseEditorState();
}

class _CourseEditorState extends State<CourseEditor> {
  late final TextEditingController code = TextEditingController(text: widget.course?.code ?? '');
  late final TextEditingController title = TextEditingController(text: widget.course?.title ?? '');
  late final TextEditingController credit = TextEditingController(text: widget.course == null ? '3' : fnum(widget.course!.credit));
  late final TextEditingController category = TextEditingController(text: widget.course?.category ?? '');
  late String type = widget.course?.type ?? 'theory';
  late String lt = widget.course?.levelTerm ?? kLevelTerms.first;
  late final List<TextEditingController> cos = [for (final t in widget.course?.cos ?? <String>['']) TextEditingController(text: t)];
  late final List<List<int>> mapping = [
    for (var k = 0; k < cos.length; k++)
      [for (var j = 0; j < 12; j++) (widget.course != null && k < widget.course!.mapping.length) ? widget.course!.mapping[k][j] : 0]
  ];

  Future<void> _save() async {
    final cd = code.text.trim().toUpperCase();
    if (cd.isEmpty || title.text.trim().isEmpty) {
      snack(context, 'Code and title are required.', error: true);
      return;
    }
    final c = Course(
      id: widget.course?.id ?? courseIdFromCode(cd),
      code: cd,
      title: title.text.trim(),
      credit: double.tryParse(credit.text.trim()) ?? 0,
      type: type,
      levelTerm: lt,
      category: category.text.trim(),
      cos: [for (final t in cos) t.text.trim()],
      mapping: mapping,
      note: widget.course?.note ?? '',
    );
    final ok = await busy(context, () async {
      await Db.I.saveCourse(c);
      return true;
    }, done: 'Course saved. New offerings will use it; use "Refresh COs / mapping" for existing ones.');
    if (ok == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.course == null ? 'New course' : 'Edit ${widget.course!.code}'),
        actions: [
          if (widget.course != null)
            TextButton(
              onPressed: () async {
                if (await confirm(context, 'Delete course?', 'Existing offerings are not deleted.', ok: 'Delete', danger: true)) {
                  await Db.I.deleteCourse(widget.course!.id);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: const Text('Delete'),
            ),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save')),
          const SizedBox(width: 10),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SectionCard(
          title: 'Course',
          child: Wrap(spacing: 14, runSpacing: 10, children: [
            SizedBox(width: 140, child: TextField(controller: code, enabled: widget.course == null, decoration: const InputDecoration(labelText: 'Code'))),
            SizedBox(width: 380, child: TextField(controller: title, decoration: const InputDecoration(labelText: 'Title'))),
            SizedBox(width: 90, child: TextField(controller: credit, decoration: const InputDecoration(labelText: 'Credit'))),
            DropdownButton<String>(
              value: type,
              items: const [
                DropdownMenuItem(value: 'theory', child: Text('Theory')),
                DropdownMenuItem(value: 'lab', child: Text('Laboratory')),
                DropdownMenuItem(value: 'project', child: Text('Project / Attachment')),
              ],
              onChanged: (v) => setState(() => type = v ?? type),
            ),
            DropdownButton<String>(
              value: kLevelTerms.contains(lt) ? lt : kLevelTerms.first,
              items: [for (final x in kLevelTerms) DropdownMenuItem(value: x, child: Text(x))],
              onChanged: (v) => setState(() => lt = v ?? lt),
            ),
            SizedBox(width: 220, child: TextField(controller: category, decoration: const InputDecoration(labelText: 'Category'))),
          ]),
        ),
        SectionCard(
          title: 'Course Outcomes',
          actions: [
            TextButton.icon(
              onPressed: () => setState(() {
                cos.add(TextEditingController());
                mapping.add(List<int>.filled(12, 0));
              }),
              icon: const Icon(Icons.add),
              label: const Text('Add CO'),
            ),
          ],
          child: Column(children: [
            for (var k = 0; k < cos.length; k++)
              Row(children: [
                SizedBox(width: 50, child: Text('CO${k + 1}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Expanded(child: TextField(controller: cos[k], maxLines: null)),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: cos.length <= 1
                      ? null
                      : () => setState(() {
                            cos.removeAt(k);
                            mapping.removeAt(k);
                          }),
                ),
              ]),
          ]),
        ),
        SectionCard(
          title: 'CO - PO mapping (0 = none, 1 weak, 2 medium, 3 strong)',
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const FixedColumnWidth(62),
              border: TableBorder.all(color: Colors.blueGrey.shade200),
              children: [
                TableRow(
                  decoration: const BoxDecoration(color: Color(0xFFDDEBF7)),
                  children: [SimpleTable.cell('CO', bold: true), for (var j = 0; j < 12; j++) SimpleTable.cell('PO${j + 1}', bold: true)],
                ),
                for (var k = 0; k < cos.length; k++)
                  TableRow(children: [
                    SimpleTable.cell('CO${k + 1}', bold: true),
                    for (var j = 0; j < 12; j++)
                      Center(
                        child: DropdownButton<int>(
                          value: mapping[k][j],
                          isDense: true,
                          underline: const SizedBox(),
                          items: [for (var v = 0; v <= 3; v++) DropdownMenuItem(value: v, child: Text(v == 0 ? '-' : '$v'))],
                          onChanged: (v) => setState(() => mapping[k][j] = v ?? 0),
                        ),
                      ),
                  ]),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}
