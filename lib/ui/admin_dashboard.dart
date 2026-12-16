import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
import '../services/db.dart';
import '../services/excel_io.dart';
import '../services/files.dart';
import '../services/pdf_reports.dart';
import 'common.dart';
import 'offering_page.dart';
import 'semester_picker.dart';

class AdminDashboard extends StatefulWidget {
  final Session session;
  const AdminDashboard({super.key, required this.session});
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  bool includeDrafts = false;
  String? batch; // program results for one batch only (null = all students)

  ObeSettings get st => widget.session.settings;

  @override
  Widget build(BuildContext context) {
    return SemesterScope(
      activeId: st.activeSemesterId,
      builder: (context, sem, all, picker) {
        if (sem == null) {
          return const Center(child: Text('Create a semester in Settings, then create course offerings.'));
        }
        return StreamBuilder<List<Offering>>(
          stream: Db.I.offeringsForSemester(sem.id),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            return _body(context, sem, picker, snap.data!);
          },
        );
      },
    );
  }

  Widget _body(BuildContext context, Semester sem, Widget picker, List<Offering> all) {
    // Recompute every offering with the current settings so the dashboard is always consistent.
    final allBatches = ({for (final o in all) ...o.batches.where((b) => b.isNotEmpty)}.toList()..sort(compareBatch));
    if (batch != null && !allBatches.contains(batch)) batch = null;
    for (final o in all) {
      o.results = o.compute(st, batch: batch).toSummaryMap();
    }
    final counts = {'draft': 0, 'submitted': 0, 'approved': 0};
    for (final o in all) {
      counts[o.status] = (counts[o.status] ?? 0) + 1;
    }
    final included = all.where((o) => o.status != 'draft' || includeDrafts).where((o) => o.studentsOf(batch).isNotEmpty).toList();
    final prog = computeProgram([for (final o in included) (o.credit, o.storedPo)]);
    final byLt = <String, List<double?>>{};
    for (final lt in kLevelTerms) {
      final rows = included.where((o) => o.levelTerm == lt).toList();
      if (rows.isEmpty) continue;
      byLt[lt] = [
        for (var j = 0; j < 12; j++)
          () {
            final v = rows.map((o) => o.storedPo[j]).where((x) => x > 0).toList();
            return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
          }()
      ];
    }
    final repName = batch == null ? sem.name : '${sem.name} - ${batchLabel(batch!)}';
    final attained = [for (var j = 0; j < 12; j++) prog[j].courses > 0 && prog[j].average >= st.poTarget].where((x) => x).length;

    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 16, runSpacing: 8, children: [
        const Text('Semester:', style: TextStyle(fontWeight: FontWeight.w600)),
        picker,
        FilterChip(
          label: const Text('Include drafts'),
          selected: includeDrafts,
          onSelected: (v) => setState(() => includeDrafts = v),
        ),
        if (allBatches.isNotEmpty) ...[
          const Text('Batch:', style: TextStyle(fontWeight: FontWeight.w600)),
          ChoiceChip(label: const Text('All batches'), selected: batch == null, onSelected: (_) => setState(() => batch = null)),
          for (final b in allBatches)
            ChoiceChip(label: Text(batchLabel(b)), selected: batch == b, onSelected: (_) => setState(() => batch = b)),
        ],
        FilledButton.tonalIcon(
          onPressed: included.isEmpty
              ? null
              : () => busy(context, () async {
                    final bytes = await programReportPdf(st, repName, included, prog, byLt);
                    downloadBytes(bytes, 'Program PO attainment $repName.pdf', 'application/pdf');
                  }),
          icon: const Icon(Icons.picture_as_pdf),
          label: const Text('Program report (PDF)'),
        ),
        OutlinedButton.icon(
          onPressed: included.isEmpty
              ? null
              : () => downloadBytes(programWorkbook(st, repName, included, prog), 'Program PO attainment $repName.xlsx', kXlsxMime),
          icon: const Icon(Icons.table_chart),
          label: const Text('Export Excel'),
        ),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 12, children: [
        _stat('Course offerings', '${all.length}'),
        _stat('Draft', '${counts['draft']}'),
        _stat('Submitted', '${counts['submitted']}'),
        _stat('Approved', '${counts['approved']}'),
        _stat('Included in PO results', '${included.length}'),
        _stat('POs attained (target ${f1(st.poTarget)})', '$attained of 12'),
      ]),
      const SizedBox(height: 14),
      SectionCard(
        title: 'Program PO attainment',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            '${batch == null ? '' : '${batchLabel(batch!)} only: each course is calculated with the students of this batch. '}'
            '${includeDrafts
                ? 'Average of all offerings with students (drafts included).'
                : 'Average of submitted and approved offerings. Turn on "Include drafts" to see work in progress.'}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 8),
          SimpleTable(
            headers: const ['PO', 'Program Outcome', 'Courses', 'Average', 'Credit-weighted', 'Target', 'Status'],
            rows: [
              for (var j = 0; j < 12; j++)
                [
                  SimpleTable.cell('PO${j + 1}', bold: true),
                  SimpleTable.cell(kPoNames[j], align: TextAlign.left),
                  SimpleTable.cell('${prog[j].courses}'),
                  prog[j].courses == 0 ? SimpleTable.cell('-') : levelCell(prog[j].average),
                  prog[j].courses == 0 ? SimpleTable.cell('-') : levelCell(prog[j].creditWeighted),
                  SimpleTable.cell(f1(st.poTarget)),
                  prog[j].courses == 0
                      ? SimpleTable.cell('Not addressed')
                      : SimpleTable.cell(
                          prog[j].average >= st.poTarget ? 'Attained' : 'Not attained',
                          bold: true,
                          bg: prog[j].average >= st.poTarget ? kResultFill : Colors.red.shade50,
                        ),
                ]
            ],
          ),
          const SizedBox(height: 12),
          Bars(labels: [for (var j = 0; j < 12; j++) 'PO${j + 1}'], values: [for (final p in prog) p.average], target: st.poTarget),
        ]),
      ),
      if (byLt.isNotEmpty)
        SectionCard(
          title: 'Average course PO attainment by Level - Term',
          child: SimpleTable(
            headers: ['Level - Term', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
            rows: [
              for (final e in byLt.entries)
                [
                  SimpleTable.cell(e.key, bold: true),
                  for (final v in e.value) v == null ? SimpleTable.cell('-') : levelCell(v),
                ]
            ],
          ),
        ),
      SectionCard(
        title: 'Course PO attainment (${included.length} offerings)',
        child: SimpleTable(
          headers: ['Course', 'Sec', 'Teacher', 'Status', 'Avg CO', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
          rows: [
            for (final o in included)
              [
                InkWell(
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => OfferingPage(offeringId: o.id, session: widget.session))),
                  child: SimpleTable.cell('${o.code}  ${o.title}', align: TextAlign.left),
                ),
                SimpleTable.cell(o.section),
                SimpleTable.cell(o.teacherName),
                Padding(padding: const EdgeInsets.all(3), child: StatusChip(o.status)),
                levelCell(o.storedAvgCo),
                for (final v in o.storedPo) v == 0 ? SimpleTable.cell('') : levelCell(v),
              ]
          ],
        ),
      ),
    ]);
  }

  Widget _stat(String label, String value) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kBrand)),
          ]),
        ),
      );
}
