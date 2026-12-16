import 'package:flutter/material.dart';

import '../batch_po.dart';
import '../engine/obe_engine.dart';
import '../models.dart';
import '../services/db.dart';
import '../services/excel_io.dart';
import '../services/files.dart';
import '../services/pdf_reports.dart';
import 'common.dart';

/// PO attainment of one batch: semester by semester, and over all its semesters (4 years).
class AdminBatchPo extends StatefulWidget {
  final Session session;
  const AdminBatchPo({super.key, required this.session});
  @override
  State<AdminBatchPo> createState() => _AdminBatchPoState();
}

class _AdminBatchPoState extends State<AdminBatchPo> {
  String? batch;
  bool includeDrafts = false;

  ObeSettings get st => widget.session.settings;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Semester>>(
      stream: Db.I.semesters(),
      builder: (context, ss) {
        return StreamBuilder<List<Offering>>(
          stream: Db.I.allOfferings(),
          builder: (context, os) {
            if (ss.hasError) return Center(child: Text('Error: ${ss.error}'));
            if (os.hasError) return Center(child: Text('Error: ${os.error}'));
            if (!ss.hasData || !os.hasData) return const Center(child: CircularProgressIndicator());
            return _body(context, ss.data!.reversed.toList(), os.data!);
          },
        );
      },
    );
  }

  Widget _body(BuildContext context, List<Semester> semsOldestFirst, List<Offering> offerings) {
    final batches = ({for (final o in offerings) ...o.batches.where((b) => b.isNotEmpty)}.toList()..sort(compareBatch));
    if (batch != null && !batches.contains(batch)) batch = null;
    batch ??= batches.isEmpty ? null : batches.last;
    if (batch == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No batch found in any course yet. Add students with a batch to the courses (Students tab > Add from batch list), then come back.'),
        ),
      );
    }
    final r = buildBatchPoReport(st, batch!, semsOldestFirst, offerings, includeDrafts: includeDrafts);
    final name = batchLabel(batch!);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
        const Text('Batch:', style: TextStyle(fontWeight: FontWeight.w600)),
        for (final b in batches) ChoiceChip(label: Text(batchLabel(b)), selected: batch == b, onSelected: (_) => setState(() => batch = b)),
        FilterChip(label: const Text('Include drafts'), selected: includeDrafts, onSelected: (v) => setState(() => includeDrafts = v)),
        FilledButton.tonalIcon(
          onPressed: r.offerings.isEmpty
              ? null
              : () => busy(context, () async {
                    final bytes = await batchPoReportPdf(st, r, includeDrafts: includeDrafts);
                    downloadBytes(bytes, 'PO attainment $name.pdf', 'application/pdf');
                  }),
          icon: const Icon(Icons.picture_as_pdf),
          label: const Text('Print / PDF (A4)'),
        ),
        OutlinedButton.icon(
          onPressed: r.offerings.isEmpty ? null : () => downloadBytes(batchPoWorkbook(st, r), 'PO attainment $name.xlsx', kXlsxMime),
          icon: const Icon(Icons.table_chart),
          label: const Text('Export Excel'),
        ),
      ]),
      const SizedBox(height: 12),
      if (r.offerings.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(includeDrafts
                ? 'No course has students of $name yet.'
                : 'No submitted or approved course has students of $name yet. Turn on "Include drafts" to see work in progress.'),
          ),
        )
      else ...[
        Wrap(spacing: 12, runSpacing: 12, children: [
          _stat('Semesters', '${r.semesters.length}'),
          _stat('Course offerings', '${r.offerings.length}'),
          _stat('POs attained (target ${f1(st.poTarget)})', '${r.attained(st.poTarget)} of 12'),
        ]),
        const SizedBox(height: 14),
        SectionCard(
          title: 'Cumulative PO attainment of $name (all semesters)',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SimpleTable(
              headers: const ['PO', 'Program Outcome', 'Courses', 'Average', 'Credit-weighted', 'Target', 'Status'],
              rows: [
                for (var j = 0; j < 12; j++)
                  [
                    SimpleTable.cell('PO${j + 1}', bold: true),
                    SimpleTable.cell(kPoNames[j], align: TextAlign.left),
                    SimpleTable.cell('${r.cumulative[j].courses}'),
                    r.cumulative[j].courses == 0 ? SimpleTable.cell('-') : levelCell(r.cumulative[j].average),
                    r.cumulative[j].courses == 0 ? SimpleTable.cell('-') : levelCell(r.cumulative[j].creditWeighted),
                    SimpleTable.cell(f1(st.poTarget)),
                    r.cumulative[j].courses == 0
                        ? SimpleTable.cell('Not addressed')
                        : SimpleTable.cell(
                            r.cumulative[j].average >= st.poTarget ? 'Attained' : 'Not attained',
                            bold: true,
                            bg: r.cumulative[j].average >= st.poTarget ? kResultFill : Colors.red.shade50,
                          ),
                  ]
              ],
            ),
            const SizedBox(height: 12),
            Bars(labels: [for (var j = 0; j < 12; j++) 'PO${j + 1}'], values: [for (final p in r.cumulative) p.average], target: st.poTarget),
          ]),
        ),
        SectionCard(
          title: 'PO attainment semester by semester',
          child: SimpleTable(
            headers: ['Semester', 'Courses', 'Credits', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
            rows: [
              for (final s in r.semesters)
                [
                  SimpleTable.cell(s.semester.name, bold: true, align: TextAlign.left),
                  SimpleTable.cell('${s.offerings.length}'),
                  SimpleTable.cell(f1(s.credits)),
                  for (final p in s.prog) p.courses == 0 ? SimpleTable.cell('-') : levelCell(p.average),
                ],
              [
                SimpleTable.cell('All semesters', bold: true, align: TextAlign.left),
                SimpleTable.cell('${r.offerings.length}'),
                SimpleTable.cell(f1(r.offerings.fold(0.0, (a, o) => a + o.credit))),
                for (final p in r.cumulative) p.courses == 0 ? SimpleTable.cell('-') : levelCell(p.average),
              ],
            ],
          ),
        ),
        if (r.byLevelTerm.isNotEmpty)
          SectionCard(
            title: 'Average course PO attainment by Level - Term',
            child: SimpleTable(
              headers: ['Level - Term', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
              rows: [
                for (final e in r.byLevelTerm.entries)
                  [SimpleTable.cell(e.key, bold: true), for (final v in e.value) v == null ? SimpleTable.cell('-') : levelCell(v)]
              ],
            ),
          ),
        for (final s in r.semesters)
          SectionCard(
            title: '${s.semester.name} - courses (${s.offerings.length})',
            child: SimpleTable(
              headers: ['Course', 'Sec', 'Level-Term', 'Avg CO', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
              rows: [
                for (final o in s.offerings)
                  [
                    SimpleTable.cell('${o.code}  ${o.title}', align: TextAlign.left),
                    SimpleTable.cell(o.section),
                    SimpleTable.cell(o.levelTerm),
                    levelCell(o.storedAvgCo),
                    for (final v in o.storedPo) v == 0 ? SimpleTable.cell('') : levelCell(v),
                  ]
              ],
            ),
          ),
      ],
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
