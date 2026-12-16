import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../grades.dart';
import '../models.dart';
import 'common.dart';

class ResultsTab extends StatelessWidget {
  final Offering o;
  final ObeSettings settings;
  final String? batch; // null = all students
  final ValueChanged<String?>? onBatch;
  const ResultsTab({super.key, required this.o, required this.settings, this.batch, this.onBatch});

  @override
  Widget build(BuildContext context) {
    final r = o.compute(settings, batch: batch);
    final n = r.nCo;
    final batches = o.batches;
    final compare = batch == null && batches.length > 1 ? o.compareBatches(settings) : <(String, CourseResult)>[];
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (o.hasBatches)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Show results for:', style: TextStyle(fontWeight: FontWeight.w600)),
            ChoiceChip(
              label: Text('All batches (${o.students.length})'),
              selected: batch == null,
              onSelected: (_) => onBatch?.call(null),
            ),
            for (final b in batches)
              ChoiceChip(
                label: Text('${batchLabel(b)} (${o.studentsOf(b).length})'),
                selected: batch == b,
                onSelected: (_) => onBatch?.call(b),
              ),
          ]),
        ),
      if (batch != null)
        Card(
          color: Colors.blue.shade50,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
                '${batchLabel(batch!)}: only these ${r.nStudents} student(s) are counted. Questions, marks, threshold and levels are the same as for the whole class. '
                'PDF and Excel reports (Reports menu) use this batch.'),
          ),
        ),
      if (compare.isNotEmpty)
        SectionCard(
          title: 'Batch-wise comparison (each batch calculated separately)',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('CO attainment by batch', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SimpleTable(
              headers: ['Batch', 'Students', for (var k = 0; k < n; k++) 'CO${k + 1}', 'Average'],
              rows: [
                for (final e in compare)
                  [
                    SimpleTable.cell(batchLabel(e.$1), bold: true),
                    SimpleTable.cell('${e.$2.nStudents}'),
                    for (var k = 0; k < n; k++) levelCell(e.$2.coAttainment[k], assessed: e.$2.tools[k] > 0),
                    levelCell(e.$2.avgCo),
                  ],
              ],
            ),
            const SizedBox(height: 12),
            const Text('Course PO attainment by batch', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SimpleTable(
              headers: ['Batch', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
              rows: [
                for (final e in compare)
                  [
                    SimpleTable.cell(batchLabel(e.$1), bold: true),
                    for (var j = 0; j < 12; j++) e.$2.poMappedCos[j] == 0 ? SimpleTable.cell('-') : levelCell(e.$2.poAttainment[j]),
                  ],
              ],
            ),
          ]),
        ),
      Wrap(spacing: 12, runSpacing: 12, children: [
        _stat('Students', '${r.nStudents}'),
        _stat('Average CO attainment', f2(r.avgCo)),
        _stat('COs at or above target (${f1(settings.poTarget)})', '${r.coAttainment.where((x) => x >= settings.poTarget).length} of $n'),
        _stat('Threshold', '${fnum(settings.threshold)}% of CO marks'),
      ]),
      const SizedBox(height: 14),
      SectionCard(
        title: 'CO attainment (level 0-3 from each assessment)',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SimpleTable(
            headers: ['CO', for (final a in r.assessments) a.name, 'Sum', 'Tools', 'CO attainment'],
            rows: [
              for (var k = 0; k < n; k++)
                [
                  SimpleTable.cell('CO${k + 1}', bold: true),
                  for (final a in r.assessments)
                    levelCell(a.perCo[k].level.toDouble(), digits: 0, assessed: a.perCo[k].assessed),
                  SimpleTable.cell(fnum(r.levelSum[k])),
                  SimpleTable.cell('${r.tools[k]}'),
                  levelCell(r.coAttainment[k], assessed: r.tools[k] > 0),
                ],
              [
                SimpleTable.cell('Average', bold: true),
                for (final _ in r.assessments) SimpleTable.cell(''),
                SimpleTable.cell(''),
                SimpleTable.cell(''),
                levelCell(r.avgCo),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Bars(labels: [for (var k = 0; k < n; k++) 'CO${k + 1}'], values: r.coAttainment, target: settings.poTarget),
        ]),
      ),
      SectionCard(
        title: 'Course PO attainment',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('For each PO: average over the mapped COs of (mapping level / 3) x CO attainment.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 8),
          SimpleTable(
            headers: ['', for (var j = 0; j < 12; j++) 'PO${j + 1}'],
            rows: [
              for (var k = 0; k < n; k++)
                [
                  SimpleTable.cell('CO${k + 1}', bold: true),
                  for (var j = 0; j < 12; j++) SimpleTable.cell(o.mapping[k][j] == 0 ? '' : f2(r.poCalc[k][j])),
                ],
              [
                SimpleTable.cell('PO attainment', bold: true),
                for (var j = 0; j < 12; j++) r.poMappedCos[j] == 0 ? SimpleTable.cell('-') : levelCell(r.poAttainment[j]),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Bars(labels: [for (var j = 0; j < 12; j++) 'PO${j + 1}'], values: r.poAttainment, target: settings.poTarget),
        ]),
      ),
      for (final a in r.assessments)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            title: Text('${a.name} - details', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text("Total ${fnum(a.total)} marks.  Bloom's: ${[
              for (var b = 0; b < 6; b++)
                if (a.bloomMarks[b] > 0) '${kBloomNames[b]} ${fnum(a.bloomMarks[b])}'
            ].join(', ')}"),
            childrenPadding: const EdgeInsets.all(12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SimpleTable(
                headers: const ['CO', 'Allocated marks', 'Students >= threshold', '% of students', 'Attainment level'],
                rows: [
                  for (var k = 0; k < n; k++)
                    a.perCo[k].assessed
                        ? [
                            SimpleTable.cell('CO${k + 1}', bold: true),
                            SimpleTable.cell(fnum(a.perCo[k].allocated)),
                            SimpleTable.cell('${a.perCo[k].reached}'),
                            SimpleTable.cell('${(a.perCo[k].pctStudents * 100).toStringAsFixed(0)}%'),
                            levelCell(a.perCo[k].level.toDouble(), digits: 0),
                          ]
                        : [
                            SimpleTable.cell('CO${k + 1}', bold: true),
                            SimpleTable.cell('-'),
                            SimpleTable.cell('-'),
                            SimpleTable.cell('-'),
                            SimpleTable.cell('Not assessed'),
                          ],
                ],
              ),
            ],
          ),
        ),
      _marksCard(o, r),
      SectionCard(
        title: 'Student-wise CO achievement (% of the CO marks, all assessments)',
        child: SimpleTable(
          headers: ['Sl', 'Student ID', 'Name', 'Batch', for (var k = 0; k < n; k++) 'CO${k + 1} %'],
          rows: [
            for (var i = 0; i < r.students.length; i++)
              [
                SimpleTable.cell('${i + 1}'),
                SimpleTable.cell(r.students[i].student.id),
                SimpleTable.cell(r.students[i].student.name, align: TextAlign.left),
                SimpleTable.cell(r.students[i].student.batch),
                for (var k = 0; k < n; k++)
                  SimpleTable.cell(
                    r.students[i].pct[k] == null ? '-' : f1(r.students[i].pct[k]!),
                    bg: r.students[i].pct[k] == null
                        ? null
                        : (r.students[i].pct[k]! >= settings.threshold ? kResultFill : Colors.red.shade50),
                  ),
              ],
            [
              SimpleTable.cell(''),
              SimpleTable.cell(''),
              SimpleTable.cell('Class average', bold: true),
              SimpleTable.cell(''),
              for (var k = 0; k < n; k++) SimpleTable.cell(f1(r.classAvgPct[k]), bold: true),
            ],
            [
              SimpleTable.cell(''),
              SimpleTable.cell(''),
              SimpleTable.cell('% students >= threshold', bold: true),
              SimpleTable.cell(''),
              for (var k = 0; k < n; k++) SimpleTable.cell('${(r.pctReaching[k] * 100).toStringAsFixed(0)}%', bold: true),
            ],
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

Widget _marksCard(Offering o, CourseResult r) {
  final ms = buildMarksSheet(o, [for (final x in r.students) x.student]);
  final gradeCol = {
    'F': Colors.red.shade50,
  };
  return SectionCard(
    title: 'Student-wise marks and grade',
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text(
        'Grade by percentage of the total marks: A+ 80, A 75, A- 70, B+ 65, B 60, B- 55, C+ 50, C 45, D 40, F below 40. Marks not entered count as 0.',
        style: TextStyle(fontSize: 12, color: Colors.black54),
      ),
      const SizedBox(height: 8),
      SimpleTable(
        headers: [
          'Sl',
          'Student ID',
          'Name',
          if (o.hasBatches) 'Batch',
          for (var a = 0; a < ms.assessmentNames.length; a++) '${ms.assessmentNames[a]} (${fnum(ms.assessmentMax[a])})',
          'Total (${fnum(ms.maxTotal)})',
          '%',
          'Grade',
          'GP',
        ],
        rows: [
          for (var i = 0; i < ms.rows.length; i++)
            [
              SimpleTable.cell('${i + 1}'),
              SimpleTable.cell(ms.rows[i].student.id),
              SimpleTable.cell(ms.rows[i].student.name, align: TextAlign.left),
              if (o.hasBatches) SimpleTable.cell(ms.rows[i].student.batch),
              for (final m in ms.rows[i].perAssessment) SimpleTable.cell(f1(m)),
              SimpleTable.cell(f1(ms.rows[i].total), bold: true),
              SimpleTable.cell(f1(ms.rows[i].pct)),
              SimpleTable.cell(ms.rows[i].grade, bold: true, bg: gradeCol[ms.rows[i].grade]),
              SimpleTable.cell(ms.rows[i].gp.toStringAsFixed(2)),
            ],
        ],
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final g in kGradeOrder) Chip(label: Text('$g: ${ms.gradeCounts[g]}'), visualDensity: VisualDensity.compact),
        Chip(label: Text('Class average: ${f1(ms.classAvgPct)}%'), visualDensity: VisualDensity.compact),
      ]),
    ]),
  );
}
