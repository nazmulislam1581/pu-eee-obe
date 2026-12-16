// Pure-Dart OBE calculation engine (no Flutter / Firebase imports).
//
// The method is identical to the department's Excel workbooks:
//  * For each assessment and CO: allocated marks = sum of the max marks of the
//    questions tagged with that CO.
//  * A student reaches a CO in an assessment when the marks obtained for that CO
//    are >= allocated x threshold% (and are not 0).
//  * Attainment level of the CO in that assessment = the highest benchmark level
//    whose "% of students" is reached (e.g. 50% -> 1, 60% -> 2, 80% -> 3), else 0.
//  * CO attainment = sum of levels / number of assessments that assess the CO,
//    rounded to 3 decimals.
//  * Course PO attainment = average over the COs mapped to the PO of
//    (mapping level / 3) x CO attainment.

const List<String> kPoNames = [
  'Engineering knowledge',
  'Problem analysis',
  'Design/development of solutions',
  'Investigation',
  'Modern tool usage',
  'The engineer and society',
  'Environment and sustainability',
  'Ethics',
  'Individual work and teamwork',
  'Communication',
  'Project management and finance',
  'Life-long learning',
];

const List<String> kBloomNames = [
  'Remembering',
  'Understanding',
  'Applying',
  'Analyzing',
  'Evaluating',
  'Creating',
];

double round3(double x) => (x * 1000).round() / 1000;

double _num(dynamic v, [double d = 0]) {
  if (v == null) return d;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? d;
}

int _int(dynamic v, [int d = 0]) {
  if (v == null) return d;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? d;
}

class Benchmark {
  final double pct; // % of students
  final int level; // attainment level
  final String remark;
  const Benchmark(this.pct, this.level, this.remark);

  Map<String, dynamic> toMap() => {'pct': pct, 'level': level, 'remark': remark};
  factory Benchmark.fromMap(Map<String, dynamic> m) =>
      Benchmark(_num(m['pct']), _int(m['level']), (m['remark'] ?? '').toString());
}

class ObeSettings {
  final String institution;
  final String department;
  final double threshold; // competence threshold, % of CO marks
  final List<Benchmark> benchmarks;
  final double poTarget;
  final String activeSemesterId;

  const ObeSettings({
    this.institution = 'Prime University',
    this.department = 'Department of Electrical and Electronic Engineering',
    this.threshold = 60,
    this.benchmarks = const [
      Benchmark(50, 1, 'Low'),
      Benchmark(60, 2, 'Medium'),
      Benchmark(80, 3, 'High'),
    ],
    this.poTarget = 2.0,
    this.activeSemesterId = '',
  });

  ObeSettings copyWith({
    String? institution,
    String? department,
    double? threshold,
    List<Benchmark>? benchmarks,
    double? poTarget,
    String? activeSemesterId,
  }) =>
      ObeSettings(
        institution: institution ?? this.institution,
        department: department ?? this.department,
        threshold: threshold ?? this.threshold,
        benchmarks: benchmarks ?? this.benchmarks,
        poTarget: poTarget ?? this.poTarget,
        activeSemesterId: activeSemesterId ?? this.activeSemesterId,
      );

  Map<String, dynamic> toMap() => {
        'institution': institution,
        'department': department,
        'threshold': threshold,
        'benchmarks': benchmarks.map((b) => b.toMap()).toList(),
        'poTarget': poTarget,
        'activeSemesterId': activeSemesterId,
      };

  factory ObeSettings.fromMap(Map<String, dynamic>? m) {
    if (m == null) return const ObeSettings();
    final bl = (m['benchmarks'] as List?)
        ?.map((e) => Benchmark.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    return ObeSettings(
      institution: (m['institution'] ?? 'Prime University').toString(),
      department: (m['department'] ?? 'Department of Electrical and Electronic Engineering').toString(),
      threshold: _num(m['threshold'], 60),
      benchmarks: (bl == null || bl.isEmpty) ? const ObeSettings().benchmarks : bl,
      poTarget: _num(m['poTarget'], 2),
      activeSemesterId: (m['activeSemesterId'] ?? '').toString(),
    );
  }
}

class Question {
  String label; // question number / criterion
  String sub; // a / b / c
  int co; // 1-based CO number
  int bloom; // 1..6
  double max; // maximum marks

  Question({this.label = '', this.sub = '', this.co = 1, this.bloom = 2, this.max = 5});

  Map<String, dynamic> toMap() => {'label': label, 'sub': sub, 'co': co, 'bloom': bloom, 'max': max};
  factory Question.fromMap(Map<String, dynamic> m) => Question(
        label: (m['label'] ?? '').toString(),
        sub: (m['sub'] ?? '').toString(),
        co: _int(m['co'], 1),
        bloom: _int(m['bloom'], 2),
        max: _num(m['max'], 0),
      );
  Question copy() => Question(label: label, sub: sub, co: co, bloom: bloom, max: max);
}

class Student {
  String id;
  String name;
  String batch; // e.g. "62"; empty = no batch given
  Student(this.id, this.name, [this.batch = '']);
  Map<String, dynamic> toMap() => {'id': id, 'name': name, if (batch.isNotEmpty) 'batch': batch};
  factory Student.fromMap(Map<String, dynamic> m) => Student(
        (m['id'] ?? '').toString().trim(),
        (m['name'] ?? '').toString(),
        (m['batch'] ?? '').toString().trim(),
      );
}

/// Display name of a batch ("" means the student has no batch).
String batchLabel(String b) => b.isEmpty ? 'No batch' : 'Batch $b';

/// Sorts batches numerically when possible (62 before 100), with "no batch" last.
int compareBatch(String a, String b) {
  if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
  final x = int.tryParse(a), y = int.tryParse(b);
  if (x != null && y != null) return x.compareTo(y);
  return a.compareTo(b);
}

class Assessment {
  String key; // short key, e.g. CT, Mid
  String name; // display name
  List<Question> questions;
  // marks[studentId] = list aligned with questions (null = not entered)
  Map<String, List<double?>> marks;

  Assessment({required this.key, required this.name, List<Question>? questions, Map<String, List<double?>>? marks})
      : questions = questions ?? [],
        marks = marks ?? {};

  Map<String, dynamic> toMap() => {
        'key': key,
        'name': name,
        'questions': questions.map((q) => q.toMap()).toList(),
        'marks': marks.map((k, v) => MapEntry(k, v)),
      };

  factory Assessment.fromMap(Map<String, dynamic> m) {
    final qs = ((m['questions'] as List?) ?? [])
        .map((e) => Question.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    final mk = <String, List<double?>>{};
    final raw = m['marks'];
    if (raw is Map) {
      raw.forEach((k, v) {
        final list = (v as List?) ?? [];
        mk[k.toString()] = list.map<double?>((x) => x == null ? null : _num(x)).toList();
      });
    }
    return Assessment(key: (m['key'] ?? '').toString(), name: (m['name'] ?? '').toString(), questions: qs, marks: mk);
  }

  double? mark(String studentId, int qIndex) {
    final l = marks[studentId];
    if (l == null || qIndex >= l.length) return null;
    return l[qIndex];
  }

  void setMark(String studentId, int qIndex, double? v) {
    final l = marks.putIfAbsent(studentId, () => <double?>[]);
    while (l.length < questions.length) {
      l.add(null);
    }
    l[qIndex] = v;
  }

  /// Keep marks aligned when a question is removed.
  void removeQuestion(int i) {
    questions.removeAt(i);
    for (final l in marks.values) {
      if (i < l.length) l.removeAt(i);
    }
  }

  double get totalMarks => questions.fold(0.0, (s, q) => s + q.max);
}

// ---------------------------------------------------------------- results

class AssessmentCoResult {
  final double allocated;
  final int reached; // students >= threshold
  final double pctStudents; // 0..1
  final int level;
  bool get assessed => allocated > 0;
  const AssessmentCoResult(this.allocated, this.reached, this.pctStudents, this.level);
}

class AssessmentResult {
  final String key;
  final String name;
  final List<AssessmentCoResult> perCo; // index k-1
  final List<double> bloomMarks; // 6 levels
  final double total;
  const AssessmentResult(this.key, this.name, this.perCo, this.bloomMarks, this.total);
}

class StudentCoResult {
  final Student student;
  final List<List<double>> perAssessment; // [a][k] marks for CO
  final List<double> total; // per CO
  final List<double?> pct; // per CO, null when CO has no marks allocated
  const StudentCoResult(this.student, this.perAssessment, this.total, this.pct);
}

class CourseResult {
  final int nCo;
  final int nStudents;
  final List<AssessmentResult> assessments;
  final List<int> tools; // per CO
  final List<double> levelSum; // per CO
  final List<double> coAttainment; // per CO
  final double avgCo;
  final List<double> poAttainment; // 12
  final List<int> poMappedCos; // 12
  final List<List<double>> poCalc; // [k][j]
  final List<StudentCoResult> students;
  final List<double> allocatedTotal; // per CO across all assessments
  final List<double> classAvgPct; // per CO
  final List<double> pctReaching; // per CO across all assessments (0..1)

  const CourseResult({
    required this.nCo,
    required this.nStudents,
    required this.assessments,
    required this.tools,
    required this.levelSum,
    required this.coAttainment,
    required this.avgCo,
    required this.poAttainment,
    required this.poMappedCos,
    required this.poCalc,
    required this.students,
    required this.allocatedTotal,
    required this.classAvgPct,
    required this.pctReaching,
  });

  Map<String, dynamic> toSummaryMap() => {
        'coAttainment': coAttainment,
        'poAttainment': poAttainment,
        'avgCo': avgCo,
        'students': nStudents,
      };
}

int levelFor(int reached, int nStudents, List<Benchmark> benchmarks) {
  if (nStudents == 0) return 0; // nobody to measure (for example an empty batch)
  final sorted = [...benchmarks]..sort((a, b) => a.pct.compareTo(b.pct));
  var lv = 0;
  for (final b in sorted) {
    if (reached >= nStudents * b.pct / 100) lv = b.level;
  }
  return lv;
}

/// mapping: list of nCo rows, each 12 values (0..3).
CourseResult computeCourse({
  required int nCo,
  required List<Student> students,
  required List<Assessment> assessments,
  required List<List<int>> mapping,
  required ObeSettings settings,
}) {
  final n = students.length;
  final aResults = <AssessmentResult>[];
  final perStudent = List.generate(n, (_) => List.generate(assessments.length, (_) => List<double>.filled(nCo, 0)));
  for (var a = 0; a < assessments.length; a++) {
    final asm = assessments[a];
    final alloc = List<double>.filled(nCo, 0);
    final bloom = List<double>.filled(6, 0);
    for (final q in asm.questions) {
      if (q.co >= 1 && q.co <= nCo) alloc[q.co - 1] += q.max;
      if (q.bloom >= 1 && q.bloom <= 6) bloom[q.bloom - 1] += q.max;
    }
    final reached = List<int>.filled(nCo, 0);
    for (var s = 0; s < n; s++) {
      final st = students[s];
      final coMarks = List<double>.filled(nCo, 0);
      for (var qi = 0; qi < asm.questions.length; qi++) {
        final q = asm.questions[qi];
        if (q.co < 1 || q.co > nCo) continue;
        coMarks[q.co - 1] += asm.mark(st.id, qi) ?? 0;
      }
      for (var k = 0; k < nCo; k++) {
        perStudent[s][a][k] = coMarks[k];
        if (alloc[k] > 0 && coMarks[k] != 0 && coMarks[k] >= alloc[k] * settings.threshold / 100) {
          reached[k]++;
        }
      }
    }
    final perCo = <AssessmentCoResult>[];
    for (var k = 0; k < nCo; k++) {
      if (alloc[k] <= 0) {
        perCo.add(const AssessmentCoResult(0, 0, 0, 0));
      } else {
        perCo.add(AssessmentCoResult(alloc[k], reached[k], n == 0 ? 0 : reached[k] / n, levelFor(reached[k], n, settings.benchmarks)));
      }
    }
    aResults.add(AssessmentResult(asm.key, asm.name, perCo, bloom, asm.totalMarks));
  }

  final tools = List<int>.filled(nCo, 0);
  final levelSum = List<double>.filled(nCo, 0);
  final coAtt = List<double>.filled(nCo, 0);
  for (var k = 0; k < nCo; k++) {
    for (final ar in aResults) {
      if (ar.perCo[k].assessed) {
        tools[k]++;
        levelSum[k] += ar.perCo[k].level;
      }
    }
    coAtt[k] = tools[k] > 0 ? round3(levelSum[k] / tools[k]) : 0;
  }
  final avgCo = nCo == 0 ? 0.0 : round3(coAtt.fold(0.0, (s, x) => s + x) / nCo);

  final po = List<double>.filled(12, 0);
  final poN = List<int>.filled(12, 0);
  final calc = List.generate(nCo, (_) => List<double>.filled(12, 0));
  for (var j = 0; j < 12; j++) {
    var sum = 0.0;
    for (var k = 0; k < nCo; k++) {
      final m = (k < mapping.length && j < mapping[k].length) ? mapping[k][j] : 0;
      if (m > 0) {
        calc[k][j] = m / 3 * coAtt[k];
        sum += calc[k][j];
        poN[j]++;
      }
    }
    po[j] = poN[j] > 0 ? sum / poN[j] : 0;
  }

  final allocTotal = List<double>.filled(nCo, 0);
  for (final ar in aResults) {
    for (var k = 0; k < nCo; k++) {
      allocTotal[k] += ar.perCo[k].allocated;
    }
  }
  final sResults = <StudentCoResult>[];
  final pctSum = List<double>.filled(nCo, 0);
  final pctCnt = List<int>.filled(nCo, 0);
  final reachAll = List<int>.filled(nCo, 0);
  for (var s = 0; s < n; s++) {
    final tot = List<double>.filled(nCo, 0);
    final pct = List<double?>.filled(nCo, null);
    for (var k = 0; k < nCo; k++) {
      for (var a = 0; a < assessments.length; a++) {
        tot[k] += perStudent[s][a][k];
      }
      if (allocTotal[k] > 0) {
        pct[k] = tot[k] / allocTotal[k] * 100;
        pctSum[k] += pct[k]!;
        pctCnt[k]++;
        if (pct[k]! >= settings.threshold) reachAll[k]++;
      }
    }
    sResults.add(StudentCoResult(students[s], perStudent[s], tot, pct));
  }
  final classAvg = List<double>.generate(nCo, (k) => pctCnt[k] == 0 ? 0 : pctSum[k] / pctCnt[k]);
  final pctReach = List<double>.generate(nCo, (k) => pctCnt[k] == 0 ? 0 : reachAll[k] / pctCnt[k]);

  return CourseResult(
    nCo: nCo,
    nStudents: n,
    assessments: aResults,
    tools: tools,
    levelSum: levelSum,
    coAttainment: coAtt,
    avgCo: avgCo,
    poAttainment: po,
    poMappedCos: poN,
    poCalc: calc,
    students: sResults,
    allocatedTotal: allocTotal,
    classAvgPct: classAvg,
    pctReaching: pctReach,
  );
}

// ---------------------------------------------------------------- program level

class ProgramPoRow {
  final int courses;
  final double average;
  final double creditWeighted;
  const ProgramPoRow(this.courses, this.average, this.creditWeighted);
}

/// rows: (credit, poAttainment[12]) for every included course offering.
List<ProgramPoRow> computeProgram(List<(double, List<double>)> rows) {
  final out = <ProgramPoRow>[];
  for (var j = 0; j < 12; j++) {
    var n = 0;
    var s = 0.0;
    var ws = 0.0;
    var w = 0.0;
    for (final (credit, po) in rows) {
      final v = j < po.length ? po[j] : 0.0;
      if (v > 0) {
        n++;
        s += v;
        ws += v * credit;
        w += credit;
      }
    }
    out.add(ProgramPoRow(n, n == 0 ? 0 : s / n, w == 0 ? 0 : ws / w));
  }
  return out;
}

// ---------------------------------------------------------------- defaults

/// Assessment structure by course type (same as the Excel workbooks).
List<Assessment> defaultAssessments(String type) {
  switch (type) {
    case 'lab':
      return [
        Assessment(key: 'LabPerf', name: 'Lab Performance'),
        Assessment(key: 'Quiz', name: 'Lab Quiz / Test'),
        Assessment(key: 'Viva', name: 'Lab Viva'),
      ];
    case 'project':
      return [
        Assessment(key: 'Progress', name: 'Supervisor / Progress Evaluation'),
        Assessment(key: 'Report', name: 'Project Report'),
        Assessment(key: 'Defense', name: 'Presentation and Defense'),
      ];
    default:
      return [
        Assessment(key: 'CT', name: 'Class Test'),
        Assessment(key: 'Assignt', name: 'Assignment'),
        Assessment(key: 'Mid', name: 'Mid Term Examination'),
        Assessment(key: 'Final', name: 'Term Final Examination'),
      ];
  }
}

const Map<int, String> _bloomVerbs = {
  1: 'define state list recall name remember recognize identify outline',
  2: 'explain describe understand interpret discuss summarize summarise classify illustrate familiarity know knowledge',
  3: 'apply solve calculate use compute implement demonstrate perform determine construct prepare measure operate practice draw',
  4: 'analyze analyse analyses analyzes examine compare differentiate investigate test distinguish',
  5: 'evaluate assess justify select judge critique improve appraise',
  6: 'design develop create formulate plan build propose compose generate',
};

/// Suggest a Bloom level from the first recognised action verb of a CO statement.
int bloomFromText(String text) {
  final verbs = <String, int>{};
  _bloomVerbs.forEach((lv, ws) {
    for (final w in ws.split(' ')) {
      verbs[w] = lv;
    }
  });
  for (final m in RegExp(r'[a-z]+').allMatches(text.toLowerCase())) {
    final lv = verbs[m.group(0)];
    if (lv != null) return lv;
  }
  return 2;
}

/// A starting question plan so every CO is assessed at least twice (teachers edit it).
List<Assessment> defaultPlan(String type, List<String> coTexts) {
  final n = coTexts.length;
  final lv = [for (final t in coTexts) bloomFromText(t)];
  final cos = List<int>.generate(n, (i) => i + 1);
  final plan = defaultAssessments(type);
  List<Question> qs(List<int> list, double Function(int count) marks, String Function(int i) label, {bool sub = false}) {
    final m = marks(list.length);
    return [
      for (var i = 0; i < list.length; i++)
        Question(label: label(i), sub: sub ? 'ab'[i % 2] : '', co: list[i], bloom: lv[list[i] - 1], max: m)
    ];
  }

  if (n == 0) return plan;
  if (type == 'lab') {
    plan[0].questions = qs(cos, (_) => 10, (i) => 'Exp. set ${i + 1}');
    plan[1].questions = qs(cos, (_) => 5, (i) => '${i + 1}');
    final viva = n > 2 ? [for (var i = 0; i < n; i += 2) cos[i]] : cos;
    plan[2].questions = qs(viva, (_) => 5, (i) => '${i + 1}');
  } else if (type == 'project') {
    plan[0].questions = qs(cos, (_) => 10, (i) => 'Milestone ${i + 1}');
    plan[1].questions = qs(cos, (_) => 5, (i) => 'Section ${i + 1}');
    plan[2].questions = qs(cos, (_) => 5, (i) => 'Item ${i + 1}');
  } else {
    final h = (n + 1) ~/ 2;
    final ct = cos.sublist(0, h < 4 ? h : 4);
    plan[0].questions = qs(ct, (_) => 5, (i) => '${i + 1}');
    var nm = (n * 0.6 + 0.01).round();
    if (nm < 1) nm = 1;
    if (nm > 6) nm = 6;
    final mid = cos.sublist(0, nm);
    // The assignment covers the last COs, plus any CO that neither the class test nor the mid-term covers.
    final na = h < 3 ? h : 3;
    final asg = {...cos.where((k) => !ct.contains(k) && !mid.contains(k)), ...cos.sublist(n - na)}.toList()..sort();
    plan[1].questions = qs(asg, (c) => c == 1 ? 10 : 5, (i) => '${i + 1}');
    plan[2].questions = qs(mid, (c) => ((30 / c).round()).clamp(5, 30).toDouble(), (i) => '${i ~/ 2 + 1}', sub: true);
    plan[3].questions = qs(cos, (c) => ((60 / c).round()).clamp(5, 60).toDouble(), (i) => '${i ~/ 2 + 1}', sub: true);
  }
  return plan;
}
