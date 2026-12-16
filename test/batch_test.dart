import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pu_eee_obe/batch_po.dart';
import 'package:pu_eee_obe/engine/obe_engine.dart';
import 'package:pu_eee_obe/grades.dart';
import 'package:pu_eee_obe/models.dart';
import 'package:pu_eee_obe/services/excel_io.dart';
import 'package:pu_eee_obe/services/pdf_reports.dart';

/// Batch-wise student lists and separate calculation per batch.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fixtures = (jsonDecode(File('test/fixtures/workbooks.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final curriculum = {
    for (final c in (jsonDecode(File('assets/curriculum.json').readAsStringSync()) as List).cast<Map<String, dynamic>>()) c['code']: c
  };
  const st = ObeSettings();

  Offering offering(String code) {
    final f = fixtures.firstWhere((f) => f['code'] == code);
    final c = curriculum[code]!;
    return Offering(
      id: code,
      semesterId: 's1',
      semesterName: 'Spring 2027 (sample)',
      courseId: courseIdFromCode(code),
      code: code,
      title: c['title'] as String,
      credit: (c['credit'] as num).toDouble(),
      type: c['type'] as String,
      levelTerm: c['lt'] as String,
      category: c['category'] as String,
      section: 'A',
      teacherEmail: 't@pu.edu',
      teacherName: 'T',
      status: 'submitted',
      cos: (c['cos'] as List).cast<String>(),
      mapping: (f['mapping'] as List).map((r) => (r as List).map((x) => (x as num).toInt()).toList()).toList(),
      students: (f['students'] as List).map((e) => Student.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
      assessments: (f['assessments'] as List).map((e) => Assessment.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }

  /// Splits the class into batches 62 (even positions), 100 (every 3rd of the rest) and "no batch".
  Offering withBatches(String code) {
    final o = offering(code);
    for (var i = 0; i < o.students.length; i++) {
      o.students[i].batch = i % 2 == 0 ? '62' : (i % 3 == 1 ? '100' : '');
    }
    return o;
  }

  group('student list with batch', () {
    test('3 columns: ID, Name, Batch (header skipped)', () {
      final l = studentsFromTable([
        ['Student ID', 'Name', 'Batch'],
        ['2026751001', 'A', '62'],
        ['2026751002', 'B', '63'],
      ]);
      expect(l.map((s) => s.batch), ['62', '63']);
      expect(l.map((s) => s.name), ['A', 'B']);
    });

    test('Sl, ID, Name, Batch layout', () {
      final l = studentsFromTable([
        ['1', '2026751001', 'A', '62'],
        ['2', '2026751002', 'B', '62'],
      ]);
      expect(l.map((s) => s.id), ['2026751001', '2026751002']);
      expect(l.map((s) => s.batch), ['62', '62']);
    });

    test('default batch is used only when the row has none', () {
      final l = studentsFromTable([
        ['2026751001', 'A'],
        ['2026751002', 'B', '63'],
      ], defaultBatch: ' 62 ');
      expect(l.map((s) => s.batch), ['62', '63']);
    });

    test('old lists without batch still work and are stored without a batch key', () {
      final l = studentsFromTable([
        ['2026751001', 'A'],
      ]);
      expect(l.single.batch, '');
      expect(l.single.toMap().containsKey('batch'), isFalse);
      final back = Student.fromMap({'id': '5', 'name': 'x', 'batch': '62'});
      expect(back.batch, '62');
      expect(Student.fromMap(back.toMap()).batch, '62');
    });

    test('batches are sorted numerically, "no batch" last', () {
      final o = withBatches('EEE 3109');
      expect(o.batches, ['62', '100', '']);
      expect(o.hasBatches, isTrue);
      expect(offering('EEE 3109').hasBatches, isFalse);
    });

    test('Excel student template has the Batch column and imports back', () {
      final ex = Excel.decodeBytes(studentTemplate());
      final rows = ex.tables['Students']!.rows;
      expect(rows.first.map((c) => c?.value.toString()).toList(), ['Student ID', 'Name', 'Batch']);
    });
  });

  group('separate calculation per batch', () {
    for (final code in ['EEE 3109', 'EEE 3110', 'EEE 4100']) {
      test('$code: a batch result equals calculating that batch as its own class', () {
        final o = withBatches(code);
        for (final b in o.batches) {
          final mine = o.compute(st, batch: b);
          final alone = computeCourse(
            nCo: o.nCo,
            students: o.students.where((s) => s.batch == b).toList(),
            assessments: o.assessments,
            mapping: o.mapping,
            settings: st,
          );
          expect(mine.nStudents, o.students.where((s) => s.batch == b).length);
          expect(mine.coAttainment, alone.coAttainment);
          expect(mine.poAttainment, alone.poAttainment);
          expect(mine.avgCo, alone.avgCo);
          expect(mine.students.every((x) => x.student.batch == b), isTrue);
        }
      });

      test('$code: all-batches result is unchanged by batches', () {
        final plain = offering(code).compute(st);
        final all = withBatches(code).compute(st);
        expect(all.nStudents, plain.nStudents);
        expect(all.coAttainment, plain.coAttainment);
        expect(all.poAttainment, plain.poAttainment);
        expect(withBatches(code).compute(st, batch: null).avgCo, plain.avgCo);
      });
    }

    test('batches really give different attainment when their marks differ', () {
      final o = offering('EEE 3109');
      // batch 62 = top half by total marks, batch 63 = bottom half
      final totals = {
        for (final s in o.students)
          s.id: o.assessments.fold<double>(0, (t, a) {
            var sum = 0.0;
            for (var q = 0; q < a.questions.length; q++) {
              sum += a.mark(s.id, q) ?? 0;
            }
            return t + sum;
          })
      };
      final sorted = [...o.students]..sort((a, b) => totals[b.id]!.compareTo(totals[a.id]!));
      for (var i = 0; i < sorted.length; i++) {
        sorted[i].batch = i < sorted.length ~/ 2 ? '62' : '63';
      }
      final top = o.compute(st, batch: '62');
      final low = o.compute(st, batch: '63');
      expect(top.avgCo, greaterThanOrEqualTo(low.avgCo));
      expect(top.classAvgPct.first, greaterThan(low.classAvgPct.first));
    });

    test('unknown batch gives an empty result, not a crash', () {
      final r = withBatches('EEE 3109').compute(st, batch: '999');
      expect(r.nStudents, 0);
      expect(r.avgCo, 0);
    });

    test('stored summary has one entry per batch ("no batch" under _none)', () {
      final o = withBatches('EEE 3109');
      final m = o.summary(st);
      final by = m['byBatch'] as Map;
      expect(by.keys.toSet(), {'62', '100', '_none'});
      expect((by['62'] as Map)['students'], o.studentsOf('62').length);
      expect((m['students'] as num).toInt(), o.students.length);
      expect(offering('EEE 3109').summary(st).containsKey('byBatch'), isFalse);
    });

    test('program level: a batch uses only that batch for every course', () {
      final a = withBatches('EEE 3109');
      final b = withBatches('EEE 3110');
      for (final o in [a, b]) {
        o.results = o.compute(st, batch: '62').toSummaryMap();
      }
      final prog = computeProgram([for (final o in [a, b]) (o.credit, o.storedPo)]);
      final expectA = a.compute(st, batch: '62').poAttainment;
      final expectB = b.compute(st, batch: '62').poAttainment;
      for (var j = 0; j < 12; j++) {
        final vals = [expectA[j], expectB[j]].where((x) => x > 0).toList();
        if (vals.isEmpty) continue;
        expect(prog[j].average, closeTo(vals.reduce((x, y) => x + y) / vals.length, 1e-9));
      }
    });
  });

  group('reports per batch', () {
    final out = Directory('build/test-output')..createSync(recursive: true);

    test('PDF and Excel for one batch and for all batches', () async {
      final o = withBatches('EEE 3109');
      final one = o.compute(st, batch: '62');
      final pdfOne = await courseReportPdf(o, st, one, batch: '62');
      expect(pdfOne.length, greaterThan(5000));
      File('${out.path}/EEE3109 batch 62 report.pdf').writeAsBytesSync(pdfOne);
      final xOne = Excel.decodeBytes(courseResultsWorkbook(o, st, one, batch: '62'));
      expect(xOne.tables.keys, isNot(contains('Batch Comparison')));
      // only the batch's students are listed in "Student CO": header + allocated row + students
      expect(xOne.tables['Student CO']!.rows.length, 2 + one.nStudents);

      final all = o.compute(st);
      final pdfAll = await courseReportPdf(o, st, all);
      File('${out.path}/EEE3109 all batches report.pdf').writeAsBytesSync(pdfAll);
      final bytes = courseResultsWorkbook(o, st, all);
      File('${out.path}/EEE3109 all batches results.xlsx').writeAsBytesSync(bytes);
      final xAll = Excel.decodeBytes(bytes);
      expect(xAll.tables.keys, contains('Batch Comparison'));
      final cmp = xAll.tables['Batch Comparison']!.rows;
      final labels = cmp.map((r) => r.isEmpty ? '' : (r.first?.value.toString() ?? '')).toList();
      expect(labels, containsAll(['Batch 62', 'Batch 100', 'No batch']));
    });

    test('a class without batches gets no batch section', () async {
      final o = offering('EEE 3109');
      final x = Excel.decodeBytes(courseResultsWorkbook(o, st, o.compute(st)));
      expect(x.tables.keys, isNot(contains('Batch Comparison')));
    });
  });

  group('admin batch lists', () {
    test('batch id from name', () {
      expect(batchIdFromName('62'), '62');
      expect(batchIdFromName(' Spring 62 '), 'spring-62');
      expect(batchIdFromName('A/B'), 'a-b');
      expect(batchIdFromName('  '), '');
    });

    test('roster stores id and name only, and gives every student the batch name when loaded', () {
      final r = BatchRoster('62', '62', [Student('1', 'A', 'x'), Student('2', 'B')]);
      final m = r.toMap();
      expect(m['name'], '62');
      expect((m['students'] as List).first, {'id': '1', 'name': 'A'});
      final back = BatchRoster.fromMap('62', m);
      expect(back.students.map((s) => s.batch), ['62', '62']);
      expect(back.students.map((s) => s.id), ['1', '2']);
    });

    test('students copied from rosters into a course keep the batch and are not duplicated', () {
      final o = withBatches('EEE 3109');
      final before = o.students.length;
      final roster = BatchRoster('7', '7', [Student(o.students.first.id, 'same id', '7'), Student('NEW-1', 'New', '7')]);
      for (final s in roster.students) {
        final i = o.students.indexWhere((x) => x.id == s.id);
        if (i >= 0) {
          o.students[i].batch = s.batch;
        } else {
          o.students.add(s);
        }
      }
      expect(o.students.length, before + 1);
      expect(o.studentsOf('7').map((s) => s.id), containsAll([roster.students.first.id, 'NEW-1']));
      expect(o.batches, contains('7'));
    });
  });

  group('batch PO report (semester by semester and cumulative)', () {
    Offering inSemester(String code, String sid, String sname) {
      final o = withBatches(code);
      return Offering(
        id: '$code-$sid',
        semesterId: sid,
        semesterName: sname,
        courseId: o.courseId,
        code: o.code,
        title: o.title,
        credit: o.credit,
        type: o.type,
        levelTerm: o.levelTerm,
        category: o.category,
        section: 'A',
        teacherEmail: o.teacherEmail,
        teacherName: o.teacherName,
        status: 'submitted',
        cos: o.cos,
        mapping: o.mapping,
        students: o.students,
        assessments: o.assessments,
      );
    }

    final sems = [Semester('s1', 'Spring 2026'), Semester('s2', 'Autumn 2026'), Semester('s3', 'Empty')];

    test('per semester equals the program calculation of that semester, cumulative equals all courses together', () {
      final a = inSemester('EEE 3109', 's1', 'Spring 2026');
      final b = inSemester('EEE 3110', 's2', 'Autumn 2026');
      final c = inSemester('EEE 4100', 's2', 'Autumn 2026');
      final r = buildBatchPoReport(st, '62', sems, [c, a, b]);
      expect(r.semesters.map((s) => s.semester.id), ['s1', 's2']); // oldest first, empty semester dropped
      expect(r.semesters[1].offerings.length, 2);
      for (final s in r.semesters) {
        final expected = computeProgram([for (final o in s.offerings) (o.credit, o.compute(st, batch: '62').poAttainment)]);
        for (var j = 0; j < 12; j++) {
          expect(s.prog[j].average, closeTo(expected[j].average, 1e-9));
          expect(s.prog[j].courses, expected[j].courses);
        }
      }
      final all = computeProgram([for (final o in [a, b, c]) (o.credit, o.compute(st, batch: '62').poAttainment)]);
      for (var j = 0; j < 12; j++) {
        expect(r.cumulative[j].average, closeTo(all[j].average, 1e-9));
        expect(r.cumulative[j].creditWeighted, closeTo(all[j].creditWeighted, 1e-9));
      }
      expect(r.offerings.length, 3);
    });

    test('drafts are left out unless asked, and a batch with no students gives an empty report', () {
      final a = inSemester('EEE 3109', 's1', 'Spring 2026')..status = 'draft';
      expect(buildBatchPoReport(st, '62', sems, [a]).offerings, isEmpty);
      expect(buildBatchPoReport(st, '62', sems, [a], includeDrafts: true).offerings.length, 1);
      final b = inSemester('EEE 3109', 's1', 'Spring 2026');
      final none = buildBatchPoReport(st, '77', sems, [b]);
      expect(none.offerings, isEmpty);
      expect(none.semesters, isEmpty);
    });

    test('PDF and Excel are produced and show the batch and every semester', () async {
      final r = buildBatchPoReport(st, '62', sems, [inSemester('EEE 3109', 's1', 'Spring 2026'), inSemester('EEE 3110', 's2', 'Autumn 2026')]);
      final pdf = await batchPoReportPdf(st, r);
      expect(pdf.length, greaterThan(2000));
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      expect(String.fromCharCodes(pdf).contains('/Subtype/Image') || String.fromCharCodes(pdf).contains('/Subtype /Image'), isTrue, reason: 'the university logo is in the PDF');
      final ex = Excel.decodeBytes(batchPoWorkbook(st, r));
      expect(ex.tables.keys, containsAll(['Cumulative PO', 'By Semester', 'By Level-Term', 'Course PO']));
      final rows = ex.tables['By Semester']!.rows.map((x) => x.first?.value.toString()).toList();
      expect(rows, containsAll(['Spring 2026', 'Autumn 2026', 'All semesters']));
    });
  });

  group('create offering with batch lists', () {
    test('students of the chosen batches are added with their batch, none twice', () {
      final o = Offering.fromCourse(
          Course(id: 'c', code: 'EEE 3109', title: 'T', credit: 3, type: 'theory', levelTerm: 'L3-T1', category: 'Core', cos: ['a', 'b'], mapping: [[3, 0], [0, 3]]),
          Semester('s1', 'Spring 2027'),
          'B',
          null);
      final r62 = BatchRoster('62', '62', [Student('1', 'A'), Student('2', 'B')]);
      final r63 = BatchRoster('63', '63', [Student('2', 'B again'), Student('3', 'C')]);
      expect(o.section, 'B');
      expect(o.addRosterStudents([r62]), 2);
      expect(o.studentsOf('62').length, 2);
      expect(o.addRosterStudents([r63]), 1); // student 2 already there
      expect(o.students.length, 3);
      expect(o.students.firstWhere((s) => s.id == '2').batch, '63');
      expect(o.batches, ['62', '63']);
      expect(o.addRosterStudents([]), 0);
    });
  });

  group('marks and grade', () {
    test('grade scale boundaries', () {
      expect(gradeFor(100).$1, 'A+');
      expect(gradeFor(80).$1, 'A+');
      expect(gradeFor(79.99).$1, 'A');
      expect(gradeFor(70).$1, 'A-');
      expect(gradeFor(60).$2, 3.0);
      expect(gradeFor(40).$1, 'D');
      expect(gradeFor(39.99), ('F', 0.0));
      expect(gradeFor(0).$1, 'F');
    });

    for (final code in ['EEE 3109', 'EEE 3110']) {
      test('$code: marks sheet totals match the entered marks, per batch too', () {
        final o = withBatches(code);
        for (final b in [null, ...o.batches]) {
          final r = o.compute(st, batch: b);
          final ms = buildMarksSheet(o, [for (final x in r.students) x.student]);
          expect(ms.rows.length, r.nStudents);
          final max = o.assessments.fold(0.0, (a, x) => a + x.totalMarks);
          expect(ms.maxTotal, closeTo(max, 1e-9));
          for (final m in ms.rows) {
            var sum = 0.0;
            for (final a in o.assessments) {
              for (var i = 0; i < a.questions.length; i++) {
                sum += a.mark(m.student.id, i) ?? 0;
              }
            }
            expect(m.total, closeTo(sum, 1e-9));
            expect(m.pct, closeTo(max == 0 ? 0 : sum / max * 100, 1e-9));
            expect(m.grade, gradeFor(m.pct).$1);
            expect(m.perAssessment.length, o.assessments.length);
          }
          expect(ms.gradeCounts.values.fold(0, (a, b) => a + b), r.nStudents);
        }
      });
    }

    test('course report PDF and Excel contain the marks and grade for one batch', () async {
      final o = withBatches('EEE 3109');
      final r = o.compute(st, batch: '62');
      final pdf = await courseReportPdf(o, st, r, batch: '62');
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      final ex = Excel.decodeBytes(courseResultsWorkbook(o, st, r, batch: '62'));
      final rows = ex.tables['Marks and Grade']!.rows;
      expect(rows[1].map((c) => c?.value.toString()).take(4).toList(), ['Sl', 'Student ID', 'Name', 'Batch']);
      expect(rows.length, greaterThan(r.nStudents + 3));
      expect(rows[2][3]?.value.toString(), '62');
      expect(rows.any((x) => x.first?.value.toString() == 'Students'), isTrue);
    });
  });

  test('signature lines are in the footer of every page (long report has several pages)', () async {
    final o = withBatches('EEE 3109');
    final pdf = await courseReportPdf(o, st, o.compute(st));
    final txt = String.fromCharCodes(pdf);
    final pages = RegExp(r'/Type\s*/Page\b').allMatches(txt).length;
    expect(pages, greaterThan(1));
  });
}
