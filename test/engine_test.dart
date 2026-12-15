import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pu_eee_obe/engine/obe_engine.dart';

/// The fixtures were exported from the 92 Excel OBE workbooks (one per course) whose
/// results were independently verified. The Dart engine must give the same numbers.
void main() {
  final fixtures = (jsonDecode(File('test/fixtures/workbooks.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  const settings = ObeSettings();

  List<double> dl(dynamic l) => (l as List).map((e) => (e as num?)?.toDouble() ?? 0).toList();

  CourseResult run(Map<String, dynamic> f) {
    final students = (f['students'] as List).map((e) => Student.fromMap(Map<String, dynamic>.from(e as Map))).toList();
    final assessments = (f['assessments'] as List).map((e) => Assessment.fromMap(Map<String, dynamic>.from(e as Map))).toList();
    final mapping = (f['mapping'] as List).map((r) => (r as List).map((x) => (x as num).toInt()).toList()).toList();
    return computeCourse(nCo: f['nCo'] as int, students: students, assessments: assessments, mapping: mapping, settings: settings);
  }

  test('fixture file has all 92 courses', () {
    expect(fixtures.length, 92);
  });

  for (final f in fixtures) {
    test('${f['code']} matches the Excel workbook', () {
      final r = run(f);
      final exp = f['expected'] as Map<String, dynamic>;
      final co = dl(exp['coAttainment']);
      final po = dl(exp['poAttainment']);
      for (var k = 0; k < co.length; k++) {
        expect(r.coAttainment[k], closeTo(co[k], 1e-9), reason: 'CO${k + 1}');
      }
      for (var j = 0; j < 12; j++) {
        expect(r.poAttainment[j], closeTo(po[j], 1e-9), reason: 'PO${j + 1}');
      }
      expect(r.avgCo, closeTo((exp['avgCo'] as num).toDouble(), 1e-9));
    });
  }

  test('program PO attainment matches the master workbook', () {
    final exp = (jsonDecode(File('test/fixtures/program_expected.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    final rows = [for (final f in fixtures) ((f['credit'] as num).toDouble(), run(f).poAttainment)];
    final prog = computeProgram(rows);
    for (var j = 0; j < 12; j++) {
      expect(prog[j].courses, exp[j]['courses'], reason: 'PO${j + 1} count');
      expect(prog[j].average, closeTo((exp[j]['average'] as num).toDouble(), 1e-9), reason: 'PO${j + 1} avg');
      expect(prog[j].creditWeighted, closeTo((exp[j]['creditWeighted'] as num).toDouble(), 1e-9), reason: 'PO${j + 1} weighted');
    }
  });

  test('levelFor uses the highest benchmark reached', () {
    final b = const ObeSettings().benchmarks;
    expect(levelFor(40, 40, b), 3);
    expect(levelFor(32, 40, b), 3); // exactly 80%
    expect(levelFor(31, 40, b), 2);
    expect(levelFor(20, 40, b), 1);
    expect(levelFor(19, 40, b), 0);
  });

  test('a CO not assessed anywhere gets 0 and does not break averages', () {
    final a = Assessment(key: 'CT', name: 'Class Test', questions: [Question(label: '1', co: 1, bloom: 2, max: 10)]);
    final st = [Student('1', 'A'), Student('2', 'B')];
    a.setMark('1', 0, 8);
    a.setMark('2', 0, 3);
    final r = computeCourse(nCo: 2, students: st, assessments: [a], mapping: [
      [3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      [0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ], settings: settings);
    expect(r.tools, [1, 0]);
    expect(r.coAttainment[0], 1); // 1 of 2 students = 50% -> level 1
    expect(r.coAttainment[1], 0);
    expect(r.poAttainment[0], closeTo(1, 1e-12));
    expect(r.poAttainment[1], 0);
  });

  test('default plan assesses every CO at least twice', () {
    for (final type in ['theory', 'lab', 'project']) {
      for (var n = 1; n <= 10; n++) {
        final plan = defaultPlan(type, List.filled(n, 'Explain something'));
        for (var k = 1; k <= n; k++) {
          final tools = plan.where((a) => a.questions.any((q) => q.co == k)).length;
          expect(tools >= 2, isTrue, reason: '$type n=$n CO$k');
        }
      }
    }
  });

  test('bloomFromText picks the first action verb', () {
    expect(bloomFromText('Design and develop simple electrical instruments.'), 6);
    expect(bloomFromText('Analyze non-electrical quantities'), 4);
    expect(bloomFromText('Explain the performance'), 2);
  });
}
