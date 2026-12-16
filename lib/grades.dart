import 'engine/obe_engine.dart';
import 'models.dart';

/// Letter grade scale (UGC Bangladesh, percentage of the total marks of the course).
const List<(double, String, double)> kGradeScale = [
  (80, 'A+', 4.00),
  (75, 'A', 3.75),
  (70, 'A-', 3.50),
  (65, 'B+', 3.25),
  (60, 'B', 3.00),
  (55, 'B-', 2.75),
  (50, 'C+', 2.50),
  (45, 'C', 2.25),
  (40, 'D', 2.00),
];
const List<String> kGradeOrder = ['A+', 'A', 'A-', 'B+', 'B', 'B-', 'C+', 'C', 'D', 'F'];

(String, double) gradeFor(double pct) {
  for (final (min, g, gp) in kGradeScale) {
    if (pct + 1e-9 >= min) return (g, gp);
  }
  return ('F', 0);
}

class StudentMarks {
  final Student student;
  final List<double> perAssessment; // marks obtained in each assessment (not entered = 0)
  final double total;
  final double pct;
  final String grade;
  final double gp;
  const StudentMarks(this.student, this.perAssessment, this.total, this.pct, this.grade, this.gp);
}

/// Marks, total, percentage and letter grade of every student of a course (or of one batch).
class MarksSheet {
  final List<String> assessmentNames;
  final List<double> assessmentMax;
  final double maxTotal;
  final List<StudentMarks> rows;
  MarksSheet(this.assessmentNames, this.assessmentMax, this.maxTotal, this.rows);

  double get classAvgPct => rows.isEmpty ? 0 : rows.fold(0.0, (a, r) => a + r.pct) / rows.length;
  double get avgTotal => rows.isEmpty ? 0 : rows.fold(0.0, (a, r) => a + r.total) / rows.length;
  Map<String, int> get gradeCounts {
    final m = {for (final g in kGradeOrder) g: 0};
    for (final r in rows) {
      m[r.grade] = (m[r.grade] ?? 0) + 1;
    }
    return m;
  }
}

MarksSheet buildMarksSheet(Offering o, List<Student> students) {
  final max = [for (final a in o.assessments) a.totalMarks];
  final maxTotal = max.fold(0.0, (a, b) => a + b);
  final rows = <StudentMarks>[];
  for (final s in students) {
    final per = <double>[];
    for (final a in o.assessments) {
      var sum = 0.0;
      for (var i = 0; i < a.questions.length; i++) {
        sum += a.mark(s.id, i) ?? 0;
      }
      per.add(sum);
    }
    final total = per.fold(0.0, (a, b) => a + b);
    final pct = maxTotal == 0 ? 0.0 : total / maxTotal * 100;
    final (g, gp) = gradeFor(pct);
    rows.add(StudentMarks(s, per, total, pct, g, gp));
  }
  return MarksSheet([for (final a in o.assessments) a.name], max, maxTotal, rows);
}
