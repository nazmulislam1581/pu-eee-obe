import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
import 'common.dart';

class ResultsTab extends StatelessWidget {
  final Offering o;
  final ObeSettings settings;
  const ResultsTab({super.key, required this.o, required this.settings});

  @override
  Widget build(BuildContext context) {
    final r = o.compute(settings);
    final n = r.nCo;
    return ListView(padding: const EdgeInsets.all(16), children: [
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
      SectionCard(
        title: 'Student-wise CO achievement (% of the CO marks, all assessments)',
        child: SimpleTable(
          headers: ['Sl', 'Student ID', 'Name', for (var k = 0; k < n; k++) 'CO${k + 1} %'],
          rows: [
            for (var i = 0; i < r.students.length; i++)
              [
                SimpleTable.cell('${i + 1}'),
                SimpleTable.cell(r.students[i].student.id),
                SimpleTable.cell(r.students[i].student.name, align: TextAlign.left),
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
              for (var k = 0; k < n; k++) SimpleTable.cell(f1(r.classAvgPct[k]), bold: true),
            ],
            [
              SimpleTable.cell(''),
              SimpleTable.cell(''),
              SimpleTable.cell('% students >= threshold', bold: true),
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
