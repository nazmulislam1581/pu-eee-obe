import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pu_eee_obe/engine/obe_engine.dart';
import 'package:pu_eee_obe/models.dart';
import 'package:pu_eee_obe/services/excel_io.dart';
import 'package:pu_eee_obe/services/pdf_reports.dart';

/// Generates real report files from the workbook fixtures (kept by CI for review)
/// and checks that an exported marks template imports back unchanged.
void main() {
  final fixtures = (jsonDecode(File('test/fixtures/workbooks.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final curriculum = {
    for (final c in (jsonDecode(File('assets/curriculum.json').readAsStringSync()) as List).cast<Map<String, dynamic>>()) c['code']: c
  };
  const st = ObeSettings();
  final out = Directory('build/test-output')..createSync(recursive: true);

  Offering offeringFrom(Map<String, dynamic> f, {String status = 'submitted'}) {
    final c = curriculum[f['code']]!;
    return Offering(
      id: f['code'] as String,
      semesterId: 's1',
      semesterName: 'Spring 2027 (sample)',
      courseId: courseIdFromCode(f['code'] as String),
      code: f['code'] as String,
      title: c['title'] as String,
      credit: (c['credit'] as num).toDouble(),
      type: c['type'] as String,
      levelTerm: c['lt'] as String,
      category: c['category'] as String,
      section: 'A',
      teacherEmail: 'teacher@pu.edu',
      teacherName: 'Sample Teacher',
      status: status,
      cos: (c['cos'] as List).cast<String>(),
      mapping: (f['mapping'] as List).map((r) => (r as List).map((x) => (x as num).toInt()).toList()).toList(),
      students: (f['students'] as List).map((e) => Student.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
      assessments: (f['assessments'] as List).map((e) => Assessment.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }

  Map<String, dynamic> fx(String code) => fixtures.firstWhere((f) => f['code'] == code);

  for (final code in ['EEE 3109', 'EEE 3110', 'EEE 4100']) {
    test('course report and Excel files for $code', () async {
      final o = offeringFrom(fx(code));
      final r = o.compute(st);
      final pdf = await courseReportPdf(o, st, r);
      expect(pdf.length, greaterThan(5000));
      File('${out.path}/${courseIdFromCode(code)} report.pdf').writeAsBytesSync(pdf);
      final xlsx = courseResultsWorkbook(o, st, r);
      expect(xlsx.length, greaterThan(3000));
      File('${out.path}/${courseIdFromCode(code)} results.xlsx').writeAsBytesSync(xlsx);
      final ex = Excel.decodeBytes(xlsx);
      expect(ex.tables.keys, containsAll(['Course Information', 'CO Attainment', 'PO Attainment', 'Student CO']));
    });
  }

  test('marks template round trip keeps every mark', () {
    final o = offeringFrom(fx('EEE 3109'));
    final bytes = marksTemplate(o);
    File('${out.path}/EEE3109 marks template.xlsx').writeAsBytesSync(bytes);
    final copy = offeringFrom(fx('EEE 3109'));
    for (final a in copy.assessments) {
      a.marks.clear();
    }
    final rep = importMarks(copy, Uint8List.fromList(bytes));
    expect(rep.problems, isEmpty);
    for (var i = 0; i < o.assessments.length; i++) {
      for (final s in o.students) {
        for (var q = 0; q < o.assessments[i].questions.length; q++) {
          expect(copy.assessments[i].mark(s.id, q), o.assessments[i].mark(s.id, q), reason: '${o.assessments[i].name} ${s.id} q$q');
        }
      }
    }
    expect(copy.compute(st).poAttainment, o.compute(st).poAttainment);
  });

  test('student list parsing from pasted Excel text', () {
    final list = studentsFromTable(parseDelimited('Student ID\tName\n2026751001\tRafiul Hasan\n2026751002\tNusrat Jahan\n2026751001\tDuplicate\n'));
    expect(list.map((s) => s.id), ['2026751001', '2026751002']);
    final withSl = studentsFromTable(parseDelimited('1,2026751003,Sadia Akter\n2,2026751004,Tanvir Ahmed'));
    expect(withSl.map((s) => s.name), ['Sadia Akter', 'Tanvir Ahmed']);
  });

  test('program report PDF and Excel for all 92 courses', () async {
    final offs = [for (final f in fixtures) offeringFrom(f)];
    for (final o in offs) {
      o.results = o.compute(st).toSummaryMap();
    }
    final prog = computeProgram([for (final o in offs) (o.credit, o.storedPo)]);
    final byLt = <String, List<double?>>{};
    for (final lt in kLevelTerms) {
      final rows = offs.where((o) => o.levelTerm == lt).toList();
      if (rows.isEmpty) continue;
      byLt[lt] = [
        for (var j = 0; j < 12; j++)
          () {
            final v = rows.map((o) => o.storedPo[j]).where((x) => x > 0).toList();
            return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
          }()
      ];
    }
    final pdf = await programReportPdf(st, 'Spring 2027 (sample)', offs, prog, byLt);
    File('${out.path}/Program report.pdf').writeAsBytesSync(pdf);
    File('${out.path}/Program results.xlsx').writeAsBytesSync(programWorkbook(st, 'Spring 2027 (sample)', offs, prog));
    expect(pdf.length, greaterThan(10000));
  });
}
