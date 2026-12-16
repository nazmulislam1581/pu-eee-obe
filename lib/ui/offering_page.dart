import 'dart:async';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
import '../services/db.dart';
import '../services/excel_io.dart';
import '../services/files.dart';
import '../services/pdf_reports.dart';
import 'common.dart';
import 'offering_marks.dart';
import 'offering_results.dart';
import 'offering_students.dart';

class OfferingPage extends StatefulWidget {
  final String offeringId;
  final Session session;
  const OfferingPage({super.key, required this.offeringId, required this.session});

  @override
  State<OfferingPage> createState() => _OfferingPageState();
}

class _OfferingPageState extends State<OfferingPage> {
  Offering? o;
  String? loadError;
  bool dirty = false;
  String? batch; // batch shown in Results and used for reports (null = all students)
  bool saving = false;
  DateTime? savedAt;
  Timer? _autosave;

  Session get s => widget.session;
  ObeSettings get st => s.settings;

  bool get canEdit {
    final x = o;
    if (x == null) return false;
    return s.isAdmin || (x.teacherEmail == s.email && x.isDraft);
  }

  @override
  void initState() {
    super.initState();
    _load();
    _autosave = Timer.periodic(const Duration(seconds: 60), (_) {
      if (dirty && !saving && canEdit) _save(silent: true);
    });
  }

  @override
  void dispose() {
    _autosave?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final x = await Db.I.offering(widget.offeringId).first;
      setState(() {
        o = x;
        dirty = false;
        loadError = null;
      });
    } catch (e) {
      setState(() => loadError = '$e');
    }
  }

  void markDirty() {
    if (!dirty) setState(() => dirty = true);
  }

  Future<bool> _save({bool silent = false}) async {
    final x = o;
    if (x == null || !canEdit) return false;
    setState(() => saving = true);
    try {
      await Db.I.saveWork(x, st, s.email);
      setState(() {
        dirty = false;
        savedAt = DateTime.now();
      });
      if (!silent && mounted) snack(context, 'Saved.');
      return true;
    } catch (e) {
      if (mounted) snack(context, 'Could not save: $e', error: true);
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  List<String> _problems(Offering x, CourseResult r) {
    final p = <String>[];
    if (x.students.isEmpty) p.add('The student list is empty.');
    for (var k = 0; k < x.nCo; k++) {
      if (r.tools[k] == 0) p.add('CO${k + 1} is not assessed by any question.');
    }
    var blank = 0;
    for (final a in x.assessments) {
      for (final stu in x.students) {
        for (var i = 0; i < a.questions.length; i++) {
          if (a.mark(stu.id, i) == null) blank++;
        }
      }
    }
    if (blank > 0) p.add('$blank mark cell(s) are empty - they will count as 0 (absent).');
    return p;
  }

  Future<void> _submit() async {
    final x = o!;
    final r = x.compute(st);
    final probs = _problems(x, r);
    final ok = await confirm(
      context,
      'Submit ${x.code} (Section ${x.section})?',
      '${probs.isEmpty ? 'Everything looks complete.' : 'Please check:\n- ${probs.join('\n- ')}'}\n\n'
          'After submission you cannot change marks. The admin can return it to you if needed.',
      ok: 'Submit',
    );
    if (!ok || !mounted) return;
    await busy(context, () async {
      await Db.I.submit(x, st, s.email);
      await _load();
    }, done: 'Submitted. Thank you!');
  }

  Future<void> _setStatus(String status) async {
    final x = o!;
    if (dirty && !await _save()) return;
    if (!mounted) return;
    await busy(context, () async {
      await Db.I.setStatus(x.id, status, s.email);
      await _load();
    }, done: status == 'approved' ? 'Approved.' : 'Returned to the teacher as draft.');
  }

  Future<void> _pdf({bool print = false}) async {
    final x = o!;
    final b = _batchOf(x);
    final r = x.compute(st, batch: b);
    final bytes = await courseReportPdf(x, st, r, batch: b);
    final name = '${x.code} Sec ${x.section}${b == null ? '' : ' ${batchLabel(b)}'} OBE report.pdf';
    if (print) {
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
    } else {
      downloadBytes(bytes, name, 'application/pdf');
    }
  }

  /// The selected batch, or null when it no longer exists (students were changed) or is not chosen.
  String? _batchOf(Offering x) => (batch != null && x.batches.contains(batch)) ? batch : null;

  void _excel() {
    final x = o!;
    final b = _batchOf(x);
    final bytes = courseResultsWorkbook(x, st, x.compute(st, batch: b), batch: b);
    downloadBytes(bytes, '${x.code} Sec ${x.section}${b == null ? '' : ' ${batchLabel(b)}'} OBE results.xlsx', kXlsxMime);
  }

  @override
  Widget build(BuildContext context) {
    final x = o;
    if (loadError != null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text('Could not open: $loadError')));
    }
    if (x == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirm(context, 'Unsaved changes', 'Save before leaving?', ok: 'Save and leave');
        if (!leave) return;
        if (await _save() && context.mounted) Navigator.of(context).pop();
      },
      child: DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: Text('${x.code}  ${x.title}  -  Sec ${x.section}', overflow: TextOverflow.ellipsis),
            actions: [
              Center(child: StatusChip(x.status)),
              const SizedBox(width: 10),
              if (canEdit)
                Center(
                  child: Text(
                    saving ? 'Saving...' : (dirty ? 'Unsaved changes' : (savedAt == null ? '' : 'Saved')),
                    style: TextStyle(fontSize: 12, color: dirty ? Colors.orange.shade800 : Colors.black54),
                  ),
                ),
              if (canEdit)
                IconButton(tooltip: 'Save', onPressed: saving ? null : () => _save(), icon: const Icon(Icons.save)),
              PopupMenuButton<String>(
                tooltip: 'Reports',
                icon: const Icon(Icons.description),
                onSelected: (v) async {
                  try {
                    if (v == 'pdf') await _pdf();
                    if (v == 'print') await _pdf(print: true);
                    if (v == 'xlsx') _excel();
                  } catch (e) {
                    if (context.mounted) snack(context, 'Error: $e', error: true);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'pdf', child: Text('Download PDF report (A4) - batch chosen in Results tab')),
                  PopupMenuItem(value: 'print', child: Text('Print report - batch chosen in Results tab')),
                  PopupMenuItem(value: 'xlsx', child: Text('Export results to Excel - batch chosen in Results tab')),
                ],
              ),
              const SizedBox(width: 6),
            ],
            bottom: const TabBar(tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Students'),
              Tab(text: 'Questions & Marks'),
              Tab(text: 'Results'),
            ]),
          ),
          body: TabBarView(children: [
            _overview(x),
            StudentsTab(o: x, canEdit: canEdit, onChanged: markDirty),
            MarksTab(o: x, canEdit: canEdit, onChanged: markDirty),
            ResultsTab(o: x, settings: st, batch: _batchOf(x), onBatch: (v) => setState(() => batch = v)),
          ]),
        ),
      ),
    );
  }

  Widget _overview(Offering x) {
    final r = x.compute(st);
    final probs = _problems(x, r);
    final isTeacher = x.teacherEmail == s.email;
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (!canEdit)
        Card(
          color: Colors.amber.shade50,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Text('This course is submitted / approved, so it is read-only. Ask the OBE admin to return it if a change is needed.'),
          ),
        ),
      SectionCard(
        title: 'Course',
        child: Wrap(spacing: 28, runSpacing: 8, children: [
          _kv('Course', '${x.code} - ${x.title}'),
          _kv('Credit', fnum(x.credit)),
          _kv('Type', typeLabel(x.type)),
          _kv('Level - Term', x.levelTerm),
          _kv('Semester', x.semesterName),
          _kv('Section', x.section),
          _kv('Teacher', x.teacherName.isEmpty ? '-' : x.teacherName),
          _kv('Students', '${x.students.length}'),
          if (x.hasBatches) _kv('Batches', x.batches.map((b) => '${batchLabel(b)} (${x.studentsOf(b).length})').join(', ')),
          _kv('Average CO attainment', f2(r.avgCo)),
        ]),
      ),
      SectionCard(
        title: 'Steps',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('1. Students tab: paste or import the class list (Student ID, Name, Batch). Batch is optional; with batches, Results shows each batch separately.'),
          const Text('2. Questions & Marks tab: for each assessment set the questions (marks, CO, Bloom level), then enter marks '
              '(type, paste from Excel, or download the Excel template, fill it and upload it).'),
          const Text('3. Results tab: check CO and PO attainment.'),
          const Text('4. Press Submit. Download the PDF report for your course file.'),
          const SizedBox(height: 10),
          if (probs.isNotEmpty)
            ...probs.map((p) => Row(children: [
                  Icon(Icons.warning_amber, size: 18, color: Colors.orange.shade800),
                  const SizedBox(width: 6),
                  Expanded(child: Text(p)),
                ])),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 10, children: [
            if (canEdit && isTeacher && x.isDraft)
              FilledButton.icon(onPressed: _submit, icon: const Icon(Icons.send), label: const Text('Submit')),
            if (s.isAdmin && x.status == 'submitted')
              FilledButton.icon(onPressed: () => _setStatus('approved'), icon: const Icon(Icons.verified), label: const Text('Approve')),
            if (s.isAdmin && x.status != 'draft')
              OutlinedButton.icon(onPressed: () => _setStatus('draft'), icon: const Icon(Icons.undo), label: const Text('Return to teacher (draft)')),
            OutlinedButton.icon(onPressed: () => _pdf(), icon: const Icon(Icons.picture_as_pdf), label: const Text('PDF report')),
          ]),
        ]),
      ),
      SectionCard(
        title: 'Course Outcomes (COs)',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var k = 0; k < x.nCo; k++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 48, child: Text('CO${k + 1}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Expanded(child: Text(x.cos[k])),
              ]),
            ),
        ]),
      ),
      SectionCard(
        title: 'CO - PO mapping (3 strong, 2 medium, 1 weak)',
        child: SimpleTable(
          headers: ['CO', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
          rows: [
            for (var k = 0; k < x.nCo; k++)
              [
                SimpleTable.cell('CO${k + 1}', bold: true),
                for (var j = 0; j < 12; j++) SimpleTable.cell(x.mapping[k][j] == 0 ? '' : '${x.mapping[k][j]}'),
              ]
          ],
        ),
      ),
    ]);
  }

  Widget _kv(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: const TextStyle(fontSize: 11, color: Colors.black54)),
        Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
      ]);
}
