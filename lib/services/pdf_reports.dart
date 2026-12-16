import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../batch_po.dart';
import '../engine/obe_engine.dart';
import '../grades.dart';
import '../models.dart';

/// The built-in PDF fonts only cover basic Latin, so typographic characters are replaced.
String t(String s) {
  const rep = {
    '–': '-', '—': '-', '‘': "'", '’': "'", '“': '"', '”': '"',
    '•': '-', '≥': '>=', '≤': '<=', ' ': ' ', '…': '...', '×': 'x',
  };
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    if (rep.containsKey(ch)) {
      b.write(rep[ch]);
    } else if (r < 128) {
      b.write(ch);
    }
  }
  return b.toString();
}

String _f(double x, [int d = 2]) => x.toStringAsFixed(d);
String _today() {
  final n = DateTime.now();
  return '${n.day.toString().padLeft(2, '0')}/${n.month.toString().padLeft(2, '0')}/${n.year}';
}

const _blue = PdfColor.fromInt(0xFF1F4E79);
const _light = PdfColor.fromInt(0xFFDDEBF7);

pw.TextStyle get _small => const pw.TextStyle(fontSize: 8);
pw.TextStyle get _hdr => pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold);

/// Keeps a heading and its (short) table together on one page: moves to the next page instead of splitting.
pw.Widget _block(List<pw.Widget> children) =>
    pw.Inseparable(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: children));

pw.Widget _section(String text) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 10, bottom: 4),
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      color: _blue,
      width: double.infinity,
      child: pw.Text(t(text), style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10)),
    );

/// "Batch 64th (Day)"; with several batches in the course and none chosen: all of them, e.g. "Batch 62, Batch 63".
String _batchText(Offering o, String? batch) {
  if (batch != null) return batchLabel(batch);
  final b = o.batches;
  if (b.length == 1) return batchLabel(b.first);
  return b.map(batchLabel).join(', ');
}

/// Printable width of the page being built (A4 portrait or landscape minus margins); set by each report.
double _avail = 539;

/// Column widths that fit the text: every column is as wide as its longest cell (headers may wrap between words),
/// the table fills the page width, and when it is too wide the widest column wraps between words.
Map<int, pw.TableColumnWidth> _fitWidths(List<String> headers, List<List<String>> rows) {
  const cw = 4.5, hw = 5.0, pad = 8.0;
  final n = headers.length;
  final w = List<double>.filled(n, 0), minW = List<double>.filled(n, 0);
  double longestWord(String x) => x.split(RegExp(r'[\s\n]+')).fold(0, (a, b) => b.length > a ? b.length : a).toDouble();
  for (var i = 0; i < n; i++) {
    final h = t(headers[i]);
    var full = h.split('\n').fold(0, (a, b) => b.length > a ? b.length : a).toDouble() * hw;
    var word = longestWord(h) * hw;
    for (final r in rows) {
      if (i >= r.length) continue;
      final c = t(r[i]);
      final l = c.split('\n').fold(0, (a, b) => b.length > a ? b.length : a).toDouble() * cw;
      if (l > full) full = l;
      final lw = longestWord(c) * cw;
      if (lw > word) word = lw;
    }
    w[i] = full + pad;
    minW[i] = word + pad;
    if (minW[i] > w[i]) w[i] = minW[i];
  }
  var sum = w.fold(0.0, (a, b) => a + b);
  var guard = 0;
  while (sum > _avail && guard++ < 5000) {
    var k = -1;
    for (var i = 0; i < n; i++) {
      if (w[i] - 1 >= minW[i] && (k < 0 || w[i] > w[k])) k = i;
    }
    if (k < 0) break;
    w[k] -= 1;
    sum -= 1;
  }
  if (sum < _avail) {
    final f = _avail / sum;
    for (var i = 0; i < n; i++) {
      w[i] *= f;
    }
  } else if (sum > _avail) {
    final f = _avail / sum; // cannot wrap any more: scale everything down
    for (var i = 0; i < n; i++) {
      w[i] *= f;
    }
  }
  return {for (var i = 0; i < n; i++) i: pw.FixedColumnWidth(w[i])};
}

pw.Widget _table(List<String> headers, List<List<String>> rows, {Map<int, pw.TableColumnWidth>? widths, int leftCols = 1}) =>
    pw.TableHelper.fromTextArray(
      headers: headers.map(t).toList(),
      data: rows.map((r) => r.map(t).toList()).toList(),
      headerStyle: _hdr,
      cellStyle: _small,
      headerDecoration: const pw.BoxDecoration(color: _light),
      cellAlignment: pw.Alignment.center,
      cellAlignments: {for (var i = 0; i < leftCols; i++) i: pw.Alignment.centerLeft},
      headerAlignment: pw.Alignment.center,
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
      columnWidths: widths ?? _fitWidths(headers, rows),
    );

pw.Widget _bars(List<String> labels, List<double> values, {double max = 3, PdfColor color = _blue, double height = 90}) {
  return pw.Container(
    height: height + 30,
    padding: const pw.EdgeInsets.all(6),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400, width: 0.5)),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
      children: [
        for (var i = 0; i < values.length; i++)
          pw.Column(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
            pw.Text(values[i] == 0 ? '' : _f(values[i]), style: const pw.TextStyle(fontSize: 6)),
            pw.Container(width: 14, height: (values[i].clamp(0, max) / max) * height, color: color),
            pw.SizedBox(height: 2),
            pw.Text(labels[i], style: const pw.TextStyle(fontSize: 6)),
          ]),
      ],
    ),
  );
}

const _courseSigners = ['Course Teacher', 'OBE Committee', 'Head of the Department'];
const _programSigners = ['Prepared by', 'OBE Committee', 'Head of the Department'];

/// Signature lines + page number at the bottom of EVERY page.
pw.Widget _footer(pw.Context ctx, String left, {List<String> signers = _courseSigners}) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 6),
      child: pw.Column(children: [
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          for (final s in signers)
            pw.Column(children: [
              pw.SizedBox(height: 22),
              pw.Container(width: 140, height: 0.7, color: PdfColors.black),
              pw.SizedBox(height: 2),
              pw.Text(t(s), style: const pw.TextStyle(fontSize: 8)),
            ]),
        ]),
        pw.SizedBox(height: 4),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(t(left), style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
          pw.Text('Generated ${_today()}', style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
        ]),
      ]),
    );

pw.MemoryImage? _logo;

/// Prime University logo (assets/pu_logo.jpg), put at the left of every report header.
Future<void> _loadLogo() async {
  if (_logo != null) return;
  try {
    final b = await rootBundle.load('assets/pu_logo.jpg');
    _logo = pw.MemoryImage(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes));
  } catch (_) {
    _logo = null; // reports still work without the logo
  }
}

pw.Widget _header(ObeSettings st, String right) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 4),
      margin: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _blue, width: 1))),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        pw.Row(children: [
          if (_logo != null) pw.Padding(padding: const pw.EdgeInsets.only(right: 8), child: pw.Image(_logo!, height: 34)),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(t(st.institution), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _blue)),
            pw.Text(t(st.department), style: const pw.TextStyle(fontSize: 8, color: _blue)),
          ]),
        ]),
        pw.Text(t(right), style: const pw.TextStyle(fontSize: 8)),
      ]),
    );

// ---------------------------------------------------------------- course report

/// [batch]: null = all students; otherwise [r] must be o.compute(st, batch: batch).
Future<Uint8List> courseReportPdf(Offering o, ObeSettings st, CourseResult r, {String? batch}) async {
  _avail = 539;
  await _loadLogo();
  final doc = pw.Document(title: '${o.code} OBE report${batch == null ? '' : ' ${batchLabel(batch)}'}', author: st.institution);
  final n = r.nCo;
  final ms = buildMarksSheet(o, [for (final x in r.students) x.student]);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 24),
    header: (ctx) => _header(st, '${o.code}  |  Section ${o.section}${batch == null ? '' : '  |  ${batchLabel(batch)}'}  |  ${o.semesterName}'),
    footer: (ctx) => _footer(ctx, '${o.code} ${o.title}'),
    build: (ctx) => [
      pw.Text('Course OBE Attainment Report', style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 6),
      _table(['Item', 'Details'], [
        ['Course', '${o.code} - ${o.title}'],
        ['Credit / Type', '${_f(o.credit, 2)}  /  ${typeLabel(o.type)}'],
        ['Level - Term', o.levelTerm],
        ['Semester / Section', '${o.semesterName}  /  ${o.section}'],
        ['Course teacher', o.teacherName.isEmpty ? '-' : o.teacherName],
        if (batch != null || o.hasBatches) ['Batch', _batchText(o, batch)],
        ['Number of students', '${r.nStudents}'],
        ['Competence threshold', '${_f(st.threshold, 0)}% of the marks of a CO'],
        ['Attainment levels', st.benchmarks.map((b) => '${_f(b.pct, 0)}% students -> level ${b.level}').join(';  ')],
        ['Status', o.status],
      ], widths: {0: const pw.FixedColumnWidth(110), 1: const pw.FlexColumnWidth()}, leftCols: 2),
      _section('Course Outcomes (COs)'),
      _table(['CO', 'Statement'], [for (var k = 0; k < n; k++) ['CO${k + 1}', o.cos[k]]],
          widths: {0: const pw.FixedColumnWidth(34), 1: const pw.FlexColumnWidth()}, leftCols: 2),
      _section('CO - PO mapping (3 = strong, 2 = medium, 1 = weak)'),
      _table(['CO', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
        for (var k = 0; k < n; k++) ['CO${k + 1}', for (var j = 0; j < 12; j++) o.mapping[k][j] == 0 ? '' : '${o.mapping[k][j]}']
      ]),
      for (var a = 0; a < r.assessments.length; a++) _block([
        _section('${r.assessments[a].name}  (total ${_f(r.assessments[a].total, 1)} marks)'),
        pw.Text(
            t("Bloom's levels: ${[
              for (var b = 0; b < 6; b++)
                if (r.assessments[a].bloomMarks[b] > 0) '${kBloomNames[b]} ${_f(r.assessments[a].bloomMarks[b], 1)}'
            ].join(', ')}"),
            style: _small),
        pw.SizedBox(height: 3),
        _table(['CO', 'Allocated marks', 'Students >= threshold', '% of students', 'Attainment level'], [
          for (var k = 0; k < n; k++)
            r.assessments[a].perCo[k].assessed
                ? [
                    'CO${k + 1}',
                    _f(r.assessments[a].perCo[k].allocated, 1),
                    '${r.assessments[a].perCo[k].reached}',
                    '${_f(r.assessments[a].perCo[k].pctStudents * 100, 0)}%',
                    '${r.assessments[a].perCo[k].level}',
                  ]
                : ['CO${k + 1}', '-', '-', '-', 'Not assessed']
        ]),
      ]),
      _block([
        _section('Final CO attainment'),
        _table(['CO', for (final a in r.assessments) a.name, 'Sum', 'Tools', 'CO attainment'], [
        for (var k = 0; k < n; k++)
          [
            'CO${k + 1}',
            for (final a in r.assessments) a.perCo[k].assessed ? '${a.perCo[k].level}' : '-',
            _f(r.levelSum[k], 0),
            '${r.tools[k]}',
            _f(r.coAttainment[k]),
          ],
        ['Average', for (final _ in r.assessments) '', '', '', _f(r.avgCo)],
        ]),
        pw.SizedBox(height: 6),
        _bars([for (var k = 0; k < n; k++) 'CO${k + 1}'], r.coAttainment),
      ]),
      _block([
        _section('Course PO attainment = average over mapped COs of (mapping / 3) x CO attainment'),
        _table(['', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
          for (var k = 0; k < n; k++) ['CO${k + 1}', for (var j = 0; j < 12; j++) o.mapping[k][j] == 0 ? '' : _f(r.poCalc[k][j])],
          ['COs mapped', for (var j = 0; j < 12; j++) '${r.poMappedCos[j]}'],
          ['PO attainment', for (var j = 0; j < 12; j++) r.poMappedCos[j] == 0 ? '-' : _f(r.poAttainment[j])],
        ]),
        pw.SizedBox(height: 6),
        _bars([for (var j = 0; j < 12; j++) 'PO${j + 1}'], r.poAttainment, color: const PdfColor.fromInt(0xFFC0504D)),
      ]),
      if (batch == null && o.batches.length > 1) ...[
        _section('Batch-wise comparison (same questions, marks and thresholds; each batch counted separately)'),
        _table(['Batch', 'Students', for (var k = 0; k < n; k++) 'CO${k + 1}', 'Avg CO'], [
          for (final e in o.compareBatches(st))
            [batchLabel(e.$1), '${e.$2.nStudents}', for (var k = 0; k < n; k++) _f(e.$2.coAttainment[k]), _f(e.$2.avgCo)]
        ]),
        pw.SizedBox(height: 6),
        _table(['Batch', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
          for (final e in o.compareBatches(st))
            [batchLabel(e.$1), for (var j = 0; j < 12; j++) e.$2.poMappedCos[j] == 0 ? '-' : _f(e.$2.poAttainment[j])]
        ]),
      ],
      _section('Student-wise marks and grade'),
      pw.Text(
          t('Grade by percentage of the total marks (${_f(ms.maxTotal, 0)}): A+ 80, A 75, A- 70, B+ 65, B 60, B- 55, C+ 50, C 45, D 40, F below 40. '
              'Marks not entered count as 0.'),
          style: _small),
      pw.SizedBox(height: 3),
      _table([
        'Sl',
        'Student ID',
        'Name',
        if (o.hasBatches) 'Batch',
        for (var a = 0; a < ms.assessmentNames.length; a++) '${ms.assessmentNames[a]}\n(${_f(ms.assessmentMax[a], 0)})',
        'Total\n(${_f(ms.maxTotal, 0)})',
        '%',
        'Grade',
        'GP',
      ], [
        for (var i = 0; i < ms.rows.length; i++)
          [
            '${i + 1}',
            ms.rows[i].student.id,
            ms.rows[i].student.name,
            if (o.hasBatches) ms.rows[i].student.batch,
            for (final m in ms.rows[i].perAssessment) _f(m, 1),
            _f(ms.rows[i].total, 1),
            _f(ms.rows[i].pct, 1),
            ms.rows[i].grade,
            _f(ms.rows[i].gp),
          ],
        [
          '',
          '',
          'Class average',
          if (o.hasBatches) '',
          for (var a = 0; a < ms.assessmentNames.length; a++)
            _f(ms.rows.isEmpty ? 0 : ms.rows.fold(0.0, (x, r) => x + r.perAssessment[a]) / ms.rows.length, 1),
          _f(ms.avgTotal, 1),
          _f(ms.classAvgPct, 1),
          '',
          '',
        ],
      ], leftCols: 3),
      pw.SizedBox(height: 4),
      _table(['Grade', for (final g in kGradeOrder) g], [
        ['Students', for (final g in kGradeOrder) '${ms.gradeCounts[g]}']
      ]),
      _section('Student-wise CO achievement (% of the CO marks across all assessments)'),
      _table(['Sl', 'Student ID', 'Name', for (var k = 0; k < n; k++) 'CO${k + 1} %'], [
        for (var i = 0; i < r.students.length; i++)
          [
            '${i + 1}',
            r.students[i].student.id,
            r.students[i].student.name,
            for (var k = 0; k < n; k++) r.students[i].pct[k] == null ? '-' : _f(r.students[i].pct[k]!, 1),
          ],
        ['', '', 'Class average', for (var k = 0; k < n; k++) _f(r.classAvgPct[k], 1)],
        ['', '', '% students >= threshold', for (var k = 0; k < n; k++) '${_f(r.pctReaching[k] * 100, 0)}%'],
      ], leftCols: 3),
    ],
  ));
  return doc.save();
}

// ---------------------------------------------------------------- program report

Future<Uint8List> programReportPdf(
  ObeSettings st,
  String semesterName,
  List<Offering> included,
  List<ProgramPoRow> prog,
  Map<String, List<double?>> byLevelTerm,
) async {
  _avail = 786;
  await _loadLogo();
  final doc = pw.Document(title: 'Program PO attainment $semesterName', author: st.institution);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 22),
    header: (ctx) => _header(st, 'Program PO attainment  |  $semesterName'),
    footer: (ctx) => _footer(ctx, 'B.Sc. in EEE - OBE program report', signers: _programSigners),
    build: (ctx) => [
      pw.Text('Program Outcome (PO) Attainment', style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
      pw.Text(t('Courses included: ${included.length}.  Target level: ${_f(st.poTarget, 1)}.'), style: _small),
      pw.SizedBox(height: 6),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          flex: 3,
          child: _table(['PO', 'Program Outcome', 'Courses', 'Average', 'Credit-weighted', 'Status'], [
            for (var j = 0; j < 12; j++)
              [
                'PO${j + 1}',
                kPoNames[j],
                '${prog[j].courses}',
                _f(prog[j].average),
                _f(prog[j].creditWeighted),
                prog[j].courses == 0 ? 'Not addressed' : (prog[j].average >= st.poTarget ? 'Attained' : 'Not attained'),
              ]
          ], widths: {1: const pw.FlexColumnWidth(3)}, leftCols: 2),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(flex: 2, child: _bars([for (var j = 0; j < 12; j++) 'PO${j + 1}'], [for (final p in prog) p.average], height: 140)),
      ]),
      _section('Average course PO attainment by Level - Term'),
      _table(['Level - Term', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
        for (final e in byLevelTerm.entries)
          [e.key, for (final v in e.value) v == null ? '-' : _f(v)]
      ]),
      _section('Course PO attainment'),
      _table(['Code', 'Title', 'Sec', 'Teacher', 'Status', 'Avg CO', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
        for (final o in included)
          [
            o.code,
            o.title,
            o.section,
            o.teacherName,
            o.status,
            _f(o.storedAvgCo),
            for (final v in o.storedPo) v == 0 ? '' : _f(v),
          ]
      ], widths: {
        0: const pw.FixedColumnWidth(48),
        1: const pw.FlexColumnWidth(4),
        2: const pw.FixedColumnWidth(22),
        3: const pw.FlexColumnWidth(2),
      }, leftCols: 4),
    ],
  ));
  return doc.save();
}


// ---------------------------------------------------------------- batch PO report (semester by semester + 4 years)

Future<Uint8List> batchPoReportPdf(ObeSettings st, BatchPoReport r, {bool includeDrafts = false}) async {
  _avail = 786;
  await _loadLogo();
  final name = batchLabel(r.batch);
  final doc = pw.Document(title: 'PO attainment $name', author: st.institution);
  String status(ProgramPoRow p) => p.courses == 0 ? 'Not addressed' : (p.average >= st.poTarget ? 'Attained' : 'Not attained');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 22),
    header: (ctx) => _header(st, 'PO attainment  |  $name'),
    footer: (ctx) => _footer(ctx, 'B.Sc. in EEE - $name PO attainment', signers: _programSigners),
    build: (ctx) => [
      pw.Text('Program Outcome (PO) Attainment - $name', style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
      pw.Text(
        t('Semesters: ${r.semesters.length}.  Course offerings: ${r.offerings.length}.  Target level: ${_f(st.poTarget, 1)}.  '
            'POs attained over all semesters: ${r.attained(st.poTarget)} of 12.'
            '${includeDrafts ? '  Drafts included.' : '  Submitted and approved offerings only.'}'),
        style: _small,
      ),
      pw.Text(t('Every course is calculated with the students of $name only.'), style: _small),
      _section('Cumulative PO attainment of $name (all semesters)'),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          flex: 3,
          child: _table(['PO', 'Program Outcome', 'Courses', 'Average', 'Credit-weighted', 'Status'], [
            for (var j = 0; j < 12; j++)
              [
                'PO${j + 1}',
                kPoNames[j],
                '${r.cumulative[j].courses}',
                _f(r.cumulative[j].average),
                _f(r.cumulative[j].creditWeighted),
                status(r.cumulative[j]),
              ]
          ], widths: {1: const pw.FlexColumnWidth(3)}, leftCols: 2),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(flex: 2, child: _bars([for (var j = 0; j < 12; j++) 'PO${j + 1}'], [for (final p in r.cumulative) p.average], height: 140)),
      ]),
      _section('PO attainment semester by semester (average of the courses of each semester)'),
      _table(['Semester', 'Courses', 'Credits', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
        for (final s in r.semesters)
          [
            s.semester.name,
            '${s.offerings.length}',
            _f(s.credits, 1),
            for (final p in s.prog) p.courses == 0 ? '-' : _f(p.average),
          ],
        [
          'All semesters',
          '${r.offerings.length}',
          _f(r.offerings.fold(0.0, (a, o) => a + o.credit), 1),
          for (final p in r.cumulative) p.courses == 0 ? '-' : _f(p.average),
        ],
      ], widths: {0: const pw.FlexColumnWidth(3)}),
      pw.Text(t('PO attained when the average is at least ${_f(st.poTarget, 1)}. "-" = not addressed in that semester.'), style: _small),
      if (r.byLevelTerm.isNotEmpty) ...[
        _section('Average course PO attainment by Level - Term'),
        _table(['Level - Term', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
          for (final e in r.byLevelTerm.entries) [e.key, for (final v in e.value) v == null ? '-' : _f(v)]
        ]),
      ],
      for (final s in r.semesters) ...[
        _section('${s.semester.name} - course PO attainment'),
        _table(['Code', 'Title', 'Sec', 'Level-Term', 'Avg CO', for (var j = 0; j < 12; j++) 'PO${j + 1}'], [
          for (final o in s.offerings)
            [o.code, o.title, o.section, o.levelTerm, _f(o.storedAvgCo), for (final v in o.storedPo) v == 0 ? '' : _f(v)],
        ], widths: {
          0: const pw.FixedColumnWidth(48),
          1: const pw.FlexColumnWidth(4),
          2: const pw.FixedColumnWidth(22),
        }, leftCols: 2),
      ],
    ],
  ));
  return doc.save();
}
