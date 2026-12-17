
import 'engine/obe_engine.dart';

String courseIdFromCode(String code) => code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

String typeLabel(String t) => switch (t) {
      'lab' => 'Laboratory',
      'project' => 'Project / Attachment',
      _ => 'Theory',
    };

const List<String> kLevelTerms = ['L1-T1', 'L1-T2', 'L2-T1', 'L2-T2', 'L3-T1', 'L3-T2', 'L4-T1', 'L4-T2', 'L4 (Elective)'];

class Course {
  final String id;
  String code;
  String title;
  double credit;
  String type; // theory | lab | project
  String levelTerm;
  String category;
  List<String> cos; // CO statements, index 0 = CO1
  List<List<int>> mapping; // [co][po] 0..3
  String note;

  Course({
    required this.id,
    required this.code,
    required this.title,
    required this.credit,
    required this.type,
    required this.levelTerm,
    required this.category,
    required this.cos,
    required this.mapping,
    this.note = '',
  });

  Map<String, dynamic> toMap() => {
        'code': code,
        'title': title,
        'credit': credit,
        'type': type,
        'levelTerm': levelTerm,
        'category': category,
        'cos': cos,
        'mapping': mappingToMap(mapping),
        'note': note,
      };

  factory Course.fromMap(String id, Map<String, dynamic> m) {
    final cos = ((m['cos'] as List?) ?? []).map((e) => e.toString()).toList();
    return Course(
      id: id,
      code: (m['code'] ?? id).toString(),
      title: (m['title'] ?? '').toString(),
      credit: (m['credit'] as num?)?.toDouble() ?? 0,
      type: (m['type'] ?? 'theory').toString(),
      levelTerm: (m['levelTerm'] ?? '').toString(),
      category: (m['category'] ?? '').toString(),
      cos: cos,
      mapping: mappingFromMap(m['mapping'], cos.length),
      note: (m['note'] ?? '').toString(),
    );
  }
}

/// Firestore cannot store arrays of arrays, so the mapping is stored as {"1": [12], "2": [12], ...}.
Map<String, dynamic> mappingToMap(List<List<int>> mapping) =>
    {for (var k = 0; k < mapping.length; k++) '${k + 1}': mapping[k]};

List<List<int>> mappingFromMap(dynamic raw, int nCo) {
  final out = List.generate(nCo, (_) => List<int>.filled(12, 0));
  if (raw is Map) {
    raw.forEach((k, v) {
      final i = int.tryParse(k.toString());
      if (i == null || i < 1 || i > nCo || v is! List) return;
      for (var j = 0; j < 12 && j < v.length; j++) {
        out[i - 1][j] = (v[j] as num?)?.toInt() ?? 0;
      }
    });
  }
  return out;
}

class Staff {
  final String email;
  String name;
  String role; // admin | teacher
  bool active;
  Staff({required this.email, required this.name, required this.role, this.active = true});
  bool get isAdmin => role == 'admin';
  Map<String, dynamic> toMap() => {'email': email, 'name': name, 'role': role, 'active': active};
  factory Staff.fromMap(String id, Map<String, dynamic> m) => Staff(
        email: id,
        name: (m['name'] ?? '').toString(),
        role: (m['role'] ?? 'teacher').toString(),
        active: m['active'] != false,
      );
}

class Semester {
  final String id;
  String name;
  Semester(this.id, this.name);
  factory Semester.fromMap(String id, Map<String, dynamic> m) => Semester(id, (m['name'] ?? id).toString());
}

class Offering {
  final String id;
  String semesterId;
  String semesterName;
  String courseId;
  String code;
  String title;
  double credit;
  String type;
  String levelTerm;
  String category;
  String section;
  String teacherEmail;
  String teacherName;
  String status; // draft | submitted | approved
  List<String> cos;
  List<List<int>> mapping;
  List<Student> students;
  List<Assessment> assessments;
  Map<String, dynamic>? results; // summary stored on every save
  DateTime? updatedAt;
  DateTime? submittedAt;

  Offering({
    required this.id,
    required this.semesterId,
    required this.semesterName,
    required this.courseId,
    required this.code,
    required this.title,
    required this.credit,
    required this.type,
    required this.levelTerm,
    required this.category,
    required this.section,
    required this.teacherEmail,
    required this.teacherName,
    required this.status,
    required this.cos,
    required this.mapping,
    required this.students,
    required this.assessments,
    this.results,
    this.updatedAt,
    this.submittedAt,
  });

  bool get isDraft => status == 'draft';

  /// Adds the students of the given batch lists (batch = list name). A student already in the offering keeps
  /// their marks and only gets the batch. Returns how many new students were added.
  int addRosterStudents(Iterable<BatchRoster> rosters) {
    var added = 0;
    for (final r in rosters) {
      for (final x in r.students) {
        final i = students.indexWhere((s) => s.id == x.id);
        if (i >= 0) {
          students[i].batch = r.name;
          if (students[i].name.isEmpty) students[i].name = x.name;
        } else {
          students.add(Student(x.id, x.name, r.name));
          added++;
        }
      }
    }
    return added;
  }
  int get nCo => cos.length;

  factory Offering.fromCourse(Course c, Semester s, String section, Staff? teacher) => Offering(
        id: '',
        semesterId: s.id,
        semesterName: s.name,
        courseId: c.id,
        code: c.code,
        title: c.title,
        credit: c.credit,
        type: c.type,
        levelTerm: c.levelTerm,
        category: c.category,
        section: section,
        teacherEmail: teacher?.email ?? '',
        teacherName: teacher?.name ?? '',
        status: 'draft',
        cos: [...c.cos],
        mapping: [for (final r in c.mapping) [...r]],
        students: [],
        assessments: defaultPlan(c.type, c.cos),
      );

  Map<String, dynamic> toMap() => {
        'semesterId': semesterId,
        'semesterName': semesterName,
        'courseId': courseId,
        'code': code,
        'title': title,
        'credit': credit,
        'type': type,
        'levelTerm': levelTerm,
        'category': category,
        'section': section,
        'teacherEmail': teacherEmail,
        'teacherName': teacherName,
        'status': status,
        'cos': cos,
        'mapping': mappingToMap(mapping),
        'students': students.map((s) => s.toMap()).toList(),
        'assessments': assessments.map((a) => a.toMap()).toList(),
        'results': results,
      };

  /// Fields a teacher is allowed to change (must match TEACHER_FIELDS in api/lib.php).
  Map<String, dynamic> teacherWorkMap() => {
        'students': students.map((s) => s.toMap()).toList(),
        'assessments': assessments.map((a) => a.toMap()).toList(),
        'results': results,
      };

  factory Offering.fromMap(String id, Map<String, dynamic> m) {
    final cos = ((m['cos'] as List?) ?? []).map((e) => e.toString()).toList();
    DateTime? ts(dynamic v) => v is String ? DateTime.tryParse(v) : null;
    return Offering(
      id: id,
      semesterId: (m['semesterId'] ?? '').toString(),
      semesterName: (m['semesterName'] ?? '').toString(),
      courseId: (m['courseId'] ?? '').toString(),
      code: (m['code'] ?? '').toString(),
      title: (m['title'] ?? '').toString(),
      credit: (m['credit'] as num?)?.toDouble() ?? 0,
      type: (m['type'] ?? 'theory').toString(),
      levelTerm: (m['levelTerm'] ?? '').toString(),
      category: (m['category'] ?? '').toString(),
      section: (m['section'] ?? '').toString(),
      teacherEmail: (m['teacherEmail'] ?? '').toString(),
      teacherName: (m['teacherName'] ?? '').toString(),
      status: (m['status'] ?? 'draft').toString(),
      cos: cos,
      mapping: mappingFromMap(m['mapping'], cos.length),
      students: ((m['students'] as List?) ?? [])
          .map((e) => Student.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      assessments: ((m['assessments'] as List?) ?? [])
          .map((e) => Assessment.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      results: m['results'] is Map ? Map<String, dynamic>.from(m['results'] as Map) : null,
      updatedAt: ts(m['updatedAt']),
      submittedAt: ts(m['submittedAt']),
    );
  }

  /// Distinct batches of the students, sorted ("no batch" last).
  List<String> get batches => ({for (final s in students) s.batch}.toList()..sort(compareBatch));

  /// True when at least one student has a batch.
  bool get hasBatches => students.any((s) => s.batch.isNotEmpty);

  /// Students of one batch; null = all students.
  List<Student> studentsOf(String? batch) => batch == null ? students : students.where((s) => s.batch == batch).toList();

  /// CO / PO attainment. With [batch] only the students of that batch are counted,
  /// everything else (questions, marks, thresholds, levels) is calculated exactly as for the whole class.
  CourseResult compute(ObeSettings s, {String? batch}) =>
      computeCourse(nCo: nCo, students: studentsOf(batch), assessments: assessments, mapping: mapping, settings: s);

  /// One result per batch, in batch order.
  List<(String, CourseResult)> compareBatches(ObeSettings s) => [for (final b in batches) (b, compute(s, batch: b))];

  /// Summary stored with the offering: whole class, plus one entry per batch.
  Map<String, dynamic> summary(ObeSettings s) => {
        ...compute(s).toSummaryMap(),
        if (hasBatches) 'byBatch': {for (final e in compareBatches(s)) (e.$1.isEmpty ? '_none' : e.$1): e.$2.toSummaryMap()},
      };

  List<double> get storedPo {
    final p = results?['poAttainment'];
    if (p is List) return p.map((e) => (e as num?)?.toDouble() ?? 0).toList();
    return List<double>.filled(12, 0);
  }

  double get storedAvgCo => (results?['avgCo'] as num?)?.toDouble() ?? 0;
}

/// Admin-maintained list of the students of one batch (collection "batches").
/// Teachers copy students from here into their course offering ("Add from batch list").
class BatchRoster {
  final String id;
  String name; // e.g. "62"
  List<Student> students;
  BatchRoster(this.id, this.name, this.students);

  Map<String, dynamic> toMap() => {
        'name': name,
        'students': students.map((s) => {'id': s.id, 'name': s.name}).toList(),
      };

  factory BatchRoster.fromMap(String id, Map<String, dynamic> m) {
    final name = (m['name'] ?? id).toString();
    return BatchRoster(
      id,
      name,
      ((m['students'] as List?) ?? [])
          .map((e) => Student.fromMap(Map<String, dynamic>.from(e as Map))..batch = name)
          .toList(),
    );
  }
}

/// Document id of a batch: "62" -> "62", "Spring 62" -> "spring-62".
String batchIdFromName(String name) => name.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '').toLowerCase();


/// A registered account (admin view): who has verified the email.
class AppUser {
  final String email;
  final String name;
  final bool verified;
  const AppUser(this.email, this.name, this.verified);
  factory AppUser.fromMap(Map<String, dynamic> m) =>
      AppUser((m['email'] ?? '').toString(), (m['name'] ?? '').toString(), m['verified'] == true);
}
