import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../batch_po.dart';
import '../engine/obe_engine.dart';
import '../grades.dart';
import '../models.dart';

// ---------------------------------------------------------------- reading helpers

dynamic _cellValue(Data? d) {
  final v = d?.value;
  if (v == null) return null;
  final dynamic inner = (v as dynamic).value;
  if (inner == null || inner is num || inner is String) return inner;
  try {
    final dynamic t = inner.text;
    if (t != null) return t.toString();
  } catch (_) {}
  return inner.toString();
}

String _str(Data? d) {
  final v = _cellValue(d);
  if (v == null) return '';
  if (v is double && v == v.roundToDouble()) return v.toInt().toString();
  return v.toString().trim();
}

double? _dbl(Data? d) {
  final v = _cellValue(d);
  if (v == null) return null;
  if (v is num) return v.toDouble();
  final s = v.toString().trim();
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

/// Rows of plain strings from an .xlsx (first sheet) or .csv file.
List<List<String>> readTable(String fileName, Uint8List bytes) {
  if (fileName.toLowerCase().endsWith('.csv') || fileName.toLowerCase().endsWith('.txt')) {
    return parseDelimited(utf8.decode(bytes, allowMalformed: true));
  }
  final ex = Excel.decodeBytes(bytes);
  final first = ex.tables.keys.first;
  return [
    for (final r in ex.tables[first]!.rows) [for (final c in r) _str(c)]
  ];
}

/// Parses text pasted from Excel (tab separated) or CSV.
List<List<String>> parseDelimited(String text) {
  final out = <List<String>>[];
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) continue;
    final sep = line.contains('\t') ? '\t' : ',';
    out.add(line.split(sep).map((s) => s.trim().replaceAll('"', '')).toList());
  }
  return out;
}

/// Students from a table with "ID, Name, Batch" columns (Batch is optional; a header row is skipped
/// automatically). Students without a batch in the table get [defaultBatch].
List<Student> studentsFromTable(List<List<String>> rows, {String defaultBatch = ''}) {
  final out = <Student>[];
  final seen = <String>{};
  for (final r in rows) {
    if (r.isEmpty) continue;
    var off = 0;
    // allow "Sl, ID, Name, Batch" layouts
    if (r.length > 2 && int.tryParse(r[0].trim()) != null && r[0].trim().length < 4 && r[1].trim().length >= 4) {
      off = 1;
    }
    var id = r[off].trim();
    final name = r.length > off + 1 ? r[off + 1].trim() : '';
    var batch = r.length > off + 2 ? r[off + 2].trim() : '';
    if (id.isEmpty || id.toLowerCase().contains('id') || id.toLowerCase() == 'sl') continue;
    if (batch.isEmpty) batch = defaultBatch.trim();
    id = id.replaceAll('.', '').replaceAll('/', '-');
    if (seen.add(id)) out.add(Student(id, name, batch));
  }
  return out;
}

// ---------------------------------------------------------------- writing helpers

CellValue? _cv(dynamic v) {
  if (v == null) return null;
  if (v is int) return IntCellValue(v);
  if (v is num) return DoubleCellValue(v.toDouble());
  return TextCellValue(v.toString());
}

void _row(Sheet s, List<dynamic> values) => s.appendRow(values.map(_cv).toList());

Excel _newBook() => Excel.createExcel();

List<int> _finish(Excel ex, List<String> sheetOrder) {
  for (final name in ex.tables.keys.toList()) {
    if (!sheetOrder.contains(name)) ex.delete(name);
  }
  for (final name in ex.tables.keys) {
    _autofit(ex[name]);
  }
  ex.setDefaultSheet(sheetOrder.first);
  return ex.encode() ?? <int>[];
}

/// Column widths that fit the content (title rows with a single cell are ignored).
void _autofit(Sheet sh) {
  final w = <int, int>{};
  for (final row in sh.rows) {
    final filled = row.where((c) => c?.value != null).length;
    if (filled <= 1) continue;
    for (var i = 0; i < row.length; i++) {
      final v = row[i]?.value;
      if (v == null) continue;
      final len = v.toString().length;
      if (len > (w[i] ?? 0)) w[i] = len;
    }
  }
  w.forEach((i, len) => sh.setColumnWidth(i, (len.clamp(5, 60) * 1.15 + 2).toDouble()));
}

String fnum2(double x) => x == x.roundToDouble() ? x.toInt().toString() : x.toString();

String _r(double x, [int d = 2]) => x.toStringAsFixed(d);

// ---------------------------------------------------------------- marks template

/// One sheet per assessment: row 1 question labels, row 2 CO, row 3 max marks,
/// then one row per student (ID, Name, marks...).
List<int> marksTemplate(Offering o) {
  final ex = _newBook();
  final names = <String>[];
  for (final a in o.assessments) {
    final name = _sheetName(a.name, names);
    names.add(name);
    final s = ex[name];
    _row(s, ['Student ID', 'Name', for (var i = 0; i < a.questions.length; i++) 'Q${a.questions[i].label}${a.questions[i].sub}']);
    _row(s, ['', 'CO', for (final q in a.questions) 'CO${q.co}']);
    _row(s, ['', 'Max marks', for (final q in a.questions) q.max]);
    for (final st in o.students) {
      _row(s, [st.id, st.name, for (var i = 0; i < a.questions.length; i++) a.mark(st.id, i)]);
    }
  }
  return _finish(ex, names);
}

String _sheetName(String n, List<String> used) {
  var s = n.replaceAll(RegExp(r'[\\/*?:\[\]]'), ' ');
  if (s.length > 28) s = s.substring(0, 28);
  var t = s;
  var i = 2;
  while (used.contains(t)) {
    t = '$s $i';
    i++;
  }
  return t;
}

class MarksImportReport {
  int filled = 0;
  final List<String> problems = [];
}

/// Reads a filled marks template back. Students are matched by ID; questions by column order.
MarksImportReport importMarks(Offering o, Uint8List bytes) {
  final rep = MarksImportReport();
  final ex = Excel.decodeBytes(bytes);
  final keys = ex.tables.keys.toList();
  final expected = <String>[];
  for (final a in o.assessments) {
    expected.add(_sheetName(a.name, expected));
  }
  for (var ai = 0; ai < o.assessments.length; ai++) {
    final a = o.assessments[ai];
    String? sheet = keys.contains(expected[ai]) ? expected[ai] : null;
    sheet ??= ai < keys.length ? keys[ai] : null;
    if (sheet == null) {
      rep.problems.add('No sheet found for ${a.name}');
      continue;
    }
    final rows = ex.tables[sheet]!.rows;
    final ids = {for (final s in o.students) s.id};
    for (var r = 3; r < rows.length; r++) {
      final row = rows[r];
      if (row.isEmpty) continue;
      final id = _str(row[0]).replaceAll('.', '');
      if (id.isEmpty) continue;
      if (!ids.contains(id)) {
        rep.problems.add('${a.name}: student $id is not in the student list');
        continue;
      }
      for (var qi = 0; qi < a.questions.length; qi++) {
        final c = 2 + qi;
        final v = c < row.length ? _dbl(row[c]) : null;
        if (v != null && (v < 0 || v > a.questions[qi].max)) {
          rep.problems.add('${a.name}: $id Q${a.questions[qi].label}${a.questions[qi].sub} = $v is outside 0-${a.questions[qi].max}');
          continue;
        }
        a.setMark(id, qi, v);
        if (v != null) rep.filled++;
      }
    }
  }
  return rep;
}

List<int> studentTemplate() {
  final ex = _newBook();
  final s = ex['Students'];
  _row(s, ['Student ID', 'Name', 'Batch']);
  _row(s, ['2026751001', 'Example Student (delete this row)', '62']);
  return _finish(ex, ['Students']);
}

// ---------------------------------------------------------------- results export

/// [batch]: null = all students; otherwise [r] must be the result for that batch (o.compute(st, batch: batch)).
List<int> courseResultsWorkbook(Offering o, ObeSettings st, CourseResult r, {String? batch}) {
  final ex = _newBook();
  final info = ex['Course Information'];
  _row(info, [st.institution]);
  _row(info, [st.department]);
  _row(info, ['Attainment of COs and POs']);
  _row(info, []);
  for (final kv in [
    ['Semester', o.semesterName],
    ['Course Code', o.code],
    ['Course Title', o.title],
    ['Credit', o.credit],
    ['Course Type', typeLabel(o.type)],
    ['Level - Term', o.levelTerm],
    ['Section', o.section],
    ['Course Teacher', o.teacherName],
    ['Status', o.status],
    ['Batch', batch == null ? (o.hasBatches ? o.batches.map(batchLabel).join(', ') : '-') : batchLabel(batch)],
    ['Students', r.nStudents],
    ['Competence threshold (%)', st.threshold],
  ]) {
    _row(info, kv);
  }
  _row(info, []);
  _row(info, ['CO', 'Course Outcome']);
  for (var k = 0; k < o.nCo; k++) {
    _row(info, ['CO${k + 1}', o.cos[k]]);
  }
  _row(info, []);
  _row(info, ['CO \\ PO', for (var j = 0; j < 12; j++) 'PO${j + 1}']);
  for (var k = 0; k < o.nCo; k++) {
    _row(info, ['CO${k + 1}', for (var j = 0; j < 12; j++) o.mapping[k][j] == 0 ? null : o.mapping[k][j]]);
  }

  final co = ex['CO Attainment'];
  _row(co, ['CO', for (final a in r.assessments) a.name, 'Sum', 'No. of tools', 'CO attainment']);
  for (var k = 0; k < r.nCo; k++) {
    _row(co, [
      'CO${k + 1}',
      for (final a in r.assessments) a.perCo[k].assessed ? a.perCo[k].level : '-',
      r.levelSum[k],
      r.tools[k],
      r.coAttainment[k],
    ]);
  }
  _row(co, ['Average CO attainment', for (final _ in r.assessments) null, null, null, r.avgCo]);
  _row(co, []);
  for (final a in r.assessments) {
    _row(co, [a.name]);
    _row(co, ['CO', 'Allocated marks', 'Students >= threshold', '% of students', 'Level']);
    for (var k = 0; k < r.nCo; k++) {
      final c = a.perCo[k];
      _row(co, ['CO${k + 1}', c.allocated, c.reached, _r(c.pctStudents * 100, 0), c.assessed ? c.level : 'Not assessed']);
    }
    _row(co, []);
  }

  final po = ex['PO Attainment'];
  _row(po, ['', for (var j = 0; j < 12; j++) 'PO${j + 1}']);
  for (var k = 0; k < r.nCo; k++) {
    _row(po, ['CO${k + 1}', for (var j = 0; j < 12; j++) double.parse(_r(r.poCalc[k][j], 3))]);
  }
  _row(po, ['No. of COs mapped', for (var j = 0; j < 12; j++) r.poMappedCos[j]]);
  _row(po, ['Course PO attainment', for (var j = 0; j < 12; j++) double.parse(_r(r.poAttainment[j], 3))]);

  final sc = ex['Student CO'];
  _row(sc, ['Sl', 'Student ID', 'Name', 'Batch', for (var k = 0; k < r.nCo; k++) 'CO${k + 1} marks', for (var k = 0; k < r.nCo; k++) 'CO${k + 1} %']);
  _row(sc, ['', '', 'Allocated', '', for (var k = 0; k < r.nCo; k++) r.allocatedTotal[k], for (var k = 0; k < r.nCo; k++) null]);
  for (var i = 0; i < r.students.length; i++) {
    final s = r.students[i];
    _row(sc, [
      i + 1,
      s.student.id,
      s.student.name,
      s.student.batch,
      for (var k = 0; k < r.nCo; k++) s.total[k],
      for (var k = 0; k < r.nCo; k++) s.pct[k] == null ? null : double.parse(_r(s.pct[k]!, 1)),
    ]);
  }

  final ms = buildMarksSheet(o, [for (final x in r.students) x.student]);
  final mg = ex['Marks and Grade'];
  _row(mg, ['Student-wise marks and grade' + (batch == null ? '' : ' - ${batchLabel(batch)}')]);
  _row(mg, [
    'Sl',
    'Student ID',
    'Name',
    'Batch',
    for (var a = 0; a < ms.assessmentNames.length; a++) '${ms.assessmentNames[a]} (${fnum2(ms.assessmentMax[a])})',
    'Total (${fnum2(ms.maxTotal)})',
    '%',
    'Grade',
    'GP',
  ]);
  for (var i = 0; i < ms.rows.length; i++) {
    final m = ms.rows[i];
    _row(mg, [
      i + 1,
      m.student.id,
      m.student.name,
      m.student.batch,
      for (final x in m.perAssessment) double.parse(_r(x, 2)),
      double.parse(_r(m.total, 2)),
      double.parse(_r(m.pct, 1)),
      m.grade,
      m.gp,
    ]);
  }
  _row(mg, []);
  _row(mg, ['Grade', for (final g in kGradeOrder) g]);
  _row(mg, ['Students', for (final g in kGradeOrder) ms.gradeCounts[g]]);
  _row(mg, ['Scale: A+ 80, A 75, A- 70, B+ 65, B 60, B- 55, C+ 50, C 45, D 40, F below 40 (% of total marks). Marks not entered count as 0.']);

  final names = ['Course Information', 'CO Attainment', 'PO Attainment', 'Student CO', 'Marks and Grade'];
  if (batch == null && o.batches.length > 1) {
    final cmp = o.compareBatches(st);
    final b = ex['Batch Comparison'];
    names.add('Batch Comparison');
    _row(b, ['CO attainment by batch']);
    _row(b, ['Batch', 'Students', for (var k = 0; k < o.nCo; k++) 'CO${k + 1}', 'Average CO']);
    for (final e in cmp) {
      _row(b, [batchLabel(e.$1), e.$2.nStudents, for (var k = 0; k < o.nCo; k++) e.$2.coAttainment[k], e.$2.avgCo]);
    }
    _row(b, []);
    _row(b, ['Course PO attainment by batch']);
    _row(b, ['Batch', 'Students', for (var j = 0; j < 12; j++) 'PO${j + 1}']);
    for (final e in cmp) {
      _row(b, [batchLabel(e.$1), e.$2.nStudents, for (var j = 0; j < 12; j++) e.$2.poMappedCos[j] == 0 ? null : double.parse(_r(e.$2.poAttainment[j], 3))]);
    }
  }
  for (final a in o.assessments) {
    final n = _sheetName('Marks - ${a.name}', names);
    names.add(n);
    final s = ex[n];
    _row(s, ['Student ID', 'Name', for (final q in a.questions) 'Q${q.label}${q.sub} (CO${q.co}, max ${_r(q.max, 1)})', 'Total']);
    for (final stt in o.studentsOf(batch)) {
      final ms = [for (var i = 0; i < a.questions.length; i++) a.mark(stt.id, i)];
      _row(s, [stt.id, stt.name, ...ms, ms.fold<double>(0, (x, y) => x + (y ?? 0))]);
    }
  }
  return _finish(ex, names);
}

List<int> programWorkbook(ObeSettings st, String semesterName, List<Offering> included, List<ProgramPoRow> prog) {
  final ex = _newBook();
  final p = ex['Program PO Attainment'];
  _row(p, [st.institution]);
  _row(p, [st.department]);
  _row(p, ['Program PO attainment - $semesterName']);
  _row(p, []);
  _row(p, ['PO', 'Program Outcome', 'Courses', 'Average attainment', 'Credit-weighted', 'Target', 'Status']);
  for (var j = 0; j < 12; j++) {
    final r = prog[j];
    _row(p, [
      'PO${j + 1}',
      kPoNames[j],
      r.courses,
      double.parse(_r(r.average, 3)),
      double.parse(_r(r.creditWeighted, 3)),
      st.poTarget,
      r.courses == 0 ? 'Not addressed' : (r.average >= st.poTarget ? 'Attained' : 'Not attained'),
    ]);
  }
  final c = ex['Course PO Attainment'];
  _row(c, ['Code', 'Title', 'Section', 'Credit', 'Type', 'Level-Term', 'Teacher', 'Status', 'Avg CO', for (var j = 0; j < 12; j++) 'PO${j + 1}']);
  for (final o in included) {
    final po = o.storedPo;
    _row(c, [
      o.code,
      o.title,
      o.section,
      o.credit,
      typeLabel(o.type),
      o.levelTerm,
      o.teacherName,
      o.status,
      double.parse(_r(o.storedAvgCo, 3)),
      for (var j = 0; j < 12; j++) po[j] == 0 ? null : double.parse(_r(po[j], 3)),
    ]);
  }
  return _finish(ex, ['Program PO Attainment', 'Course PO Attainment']);
}


List<int> batchPoWorkbook(ObeSettings st, BatchPoReport r) {
  final ex = _newBook();
  final name = batchLabel(r.batch);
  final c = ex['Cumulative PO'];
  _row(c, [st.institution]);
  _row(c, [st.department]);
  _row(c, ['PO attainment of $name - all semesters']);
  _row(c, []);
  _row(c, ['PO', 'Program Outcome', 'Courses', 'Average attainment', 'Credit-weighted', 'Target', 'Status']);
  for (var j = 0; j < 12; j++) {
    final p = r.cumulative[j];
    _row(c, [
      'PO${j + 1}',
      kPoNames[j],
      p.courses,
      double.parse(_r(p.average, 3)),
      double.parse(_r(p.creditWeighted, 3)),
      st.poTarget,
      p.courses == 0 ? 'Not addressed' : (p.average >= st.poTarget ? 'Attained' : 'Not attained'),
    ]);
  }
  final s = ex['By Semester'];
  _row(s, ['PO attainment of $name by semester (average of the courses)']);
  _row(s, ['Semester', 'Courses', 'Credits', for (var j = 0; j < 12; j++) 'PO${j + 1}']);
  for (final x in r.semesters) {
    _row(s, [x.semester.name, x.offerings.length, x.credits, for (final p in x.prog) p.courses == 0 ? null : double.parse(_r(p.average, 3))]);
  }
  _row(s, [
    'All semesters',
    r.offerings.length,
    r.offerings.fold(0.0, (a, o) => a + o.credit),
    for (final p in r.cumulative) p.courses == 0 ? null : double.parse(_r(p.average, 3))
  ]);
  final lt = ex['By Level-Term'];
  _row(lt, ['Level - Term', for (var j = 0; j < 12; j++) 'PO${j + 1}']);
  for (final e in r.byLevelTerm.entries) {
    _row(lt, [e.key, for (final v in e.value) v == null ? null : double.parse(_r(v, 3))]);
  }
  final co = ex['Course PO'];
  _row(co, ['Semester', 'Code', 'Title', 'Section', 'Credit', 'Level-Term', 'Teacher', 'Status', 'Avg CO', for (var j = 0; j < 12; j++) 'PO${j + 1}']);
  for (final x in r.semesters) {
    for (final o in x.offerings) {
      final po = o.storedPo;
      _row(co, [
        x.semester.name, o.code, o.title, o.section, o.credit, o.levelTerm, o.teacherName, o.status,
        double.parse(_r(o.storedAvgCo, 3)),
        for (var j = 0; j < 12; j++) po[j] == 0 ? null : double.parse(_r(po[j], 3)),
      ]);
    }
  }
  return _finish(ex, ['Cumulative PO', 'By Semester', 'By Level-Term', 'Course PO']);
}
