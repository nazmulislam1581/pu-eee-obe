import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../engine/obe_engine.dart';
import '../models.dart';
import 'api.dart';

/// All server access (PHP API + MySQL on cPanel) in one place.
/// Lists refresh by themselves every few seconds and straight after every change made here.
class Db {
  Db._();
  static final Db I = Db._();

  final StreamController<void> _changes = StreamController<void>.broadcast();
  void _changed() => _changes.add(null);

  /// Polls [load] while someone listens, and again after every change; only emits when the server data changed.
  Stream<T> _watch<T>(String action, Map<String, String> query, T Function(Map<String, dynamic>) parse, {int seconds = 20}) {
    late StreamController<T> c;
    Timer? timer;
    StreamSubscription<void>? sub;
    var busy = false, closed = false, first = true;
    Future<void> run() async {
      if (busy || closed) return;
      busy = true;
      try {
        final f = await Api.fetch(action, query);
        if (!closed && (first || f.changed)) {
          first = false;
          c.add(parse(f.data));
        }
      } catch (e) {
        // a short network problem later on is ignored; the first load reports its error
        if (!closed && first) c.addError(e);
      }
      busy = false;
    }

    c = StreamController<T>(
      onListen: () {
        run();
        timer = Timer.periodic(Duration(seconds: seconds), (_) => run());
        sub = _changes.stream.listen((_) => run());
      },
      onCancel: () {
        closed = true;
        timer?.cancel();
        sub?.cancel();
      },
    );
    return c.stream;
  }

  List<(String, Map<String, dynamic>)> _docs(Map<String, dynamic> d) => [
        for (final x in (d['docs'] as List? ?? const []))
          ((x as Map)['id'].toString(), Map<String, dynamic>.from(x['data'] as Map? ?? const {})),
      ];

  Future<List<(String, Map<String, dynamic>)>> _listOnce(String coll, [Map<String, String> q = const {}]) async =>
      _docs(await Api.call('list', query: {'coll': coll, ...q}));

  Future<void> _put(String coll, String id, Map<String, dynamic> data, {bool merge = false, bool create = false}) async {
    await Api.call('put', body: {'coll': coll, 'id': id, 'data': data, if (merge) 'merge': true, if (create) 'create': true});
    _changed();
  }

  Future<void> _update(String coll, String id, Map<String, dynamic> data) async {
    await Api.call('update', body: {'coll': coll, 'id': id, 'data': data});
    _changed();
  }

  Future<void> _delete(String coll, String id) async {
    await Api.call('delete', body: {'coll': coll, 'id': id});
    _changed();
  }

  Map<String, dynamic>? _doc(Map<String, dynamic> d) {
    final x = d['doc'];
    return x is Map ? Map<String, dynamic>.from(x['data'] as Map? ?? const {}) : null;
  }

  // ---------- settings
  Stream<ObeSettings> settings() => _watch('get', {'coll': 'settings', 'id': 'global'}, (d) => ObeSettings.fromMap(_doc(d)));
  Future<ObeSettings> settingsOnce() async => ObeSettings.fromMap(_doc(await Api.call('get', query: {'coll': 'settings', 'id': 'global'})));
  Future<void> saveSettings(ObeSettings s) => _put('settings', 'global', s.toMap(), merge: true);

  // ---------- staff
  /// The signed-in person's own staff entry (null when not on the active list).
  Future<Staff?> staffFor(String email) => Auth.instance.reloadStaff();

  Stream<List<Staff>> staffList() => _watch(
      'list',
      {'coll': 'staff'},
      (d) => _docs(d).map((e) => Staff.fromMap(e.$1, e.$2)).toList()..sort((a, b) => a.name.compareTo(b.name)));

  Future<void> saveStaff(Staff s) => _put('staff', s.email.toLowerCase(), {...s.toMap(), 'email': s.email.toLowerCase()}, merge: true);
  Future<void> deleteStaff(String email) => _delete('staff', email.toLowerCase());

  /// Accounts that registered (admin only): to see who still has to verify the email.
  Stream<List<AppUser>> users() => _watch('users', {}, (d) => [
        for (final u in (d['users'] as List? ?? const [])) AppUser.fromMap(Map<String, dynamic>.from(u as Map)),
      ]);

  Future<void> verifyUser(String email) async {
    await Api.call('user_verify', body: {'email': email});
    _changed();
  }

  // ---------- semesters
  Stream<List<Semester>> semesters() => _watch('list', {'coll': 'semesters'}, (d) {
        final l = _docs(d)..sort((a, b) => (b.$2['createdAt'] ?? '').toString().compareTo((a.$2['createdAt'] ?? '').toString()));
        return l.map((e) => Semester.fromMap(e.$1, e.$2)).toList();
      });

  Future<String> addSemester(String name) async {
    final d = await Api.call('put', body: {'coll': 'semesters', 'data': {'name': name}});
    _changed();
    return d['id'].toString();
  }

  Future<void> deleteSemester(String id) => _delete('semesters', id);

  // ---------- courses
  Stream<List<Course>> courses() => _watch('list', {'coll': 'courses'}, (d) {
        final l = _docs(d).map((e) => Course.fromMap(e.$1, e.$2)).toList();
        l.sort((a, b) {
          final x = kLevelTerms.indexOf(a.levelTerm).compareTo(kLevelTerms.indexOf(b.levelTerm));
          return x != 0 ? x : a.code.compareTo(b.code);
        });
        return l;
      });

  Future<void> saveCourse(Course c) => _put('courses', c.id, c.toMap());
  Future<void> deleteCourse(String id) => _delete('courses', id);

  /// Loads assets/curriculum.json (PU EEE OBE curriculum, Jan 2024) into the courses collection.
  Future<int> importCurriculum({bool overwrite = false}) async {
    final raw = jsonDecode(await rootBundle.loadString('assets/curriculum.json')) as List;
    final docs = <Map<String, dynamic>>[];
    for (final e in raw) {
      final m = Map<String, dynamic>.from(e as Map);
      final cos = ((m['cos'] as List?) ?? []).map((x) => x.toString()).toList();
      final mapRaw = Map<String, dynamic>.from(m['map'] as Map? ?? {});
      final mapping = List.generate(cos.length, (_) => List<int>.filled(12, 0));
      mapRaw.forEach((k, v) {
        final i = int.parse(k) - 1;
        if (i < 0 || i >= cos.length) return;
        for (final po in (v as List)) {
          mapping[i][(po as num).toInt() - 1] = 3; // curriculum tick = strong (3)
        }
      });
      final c = Course(
        id: courseIdFromCode(m['code'] as String),
        code: m['code'] as String,
        title: m['title'] as String,
        credit: (m['credit'] as num).toDouble(),
        type: m['type'] as String,
        levelTerm: m['lt'] as String,
        category: (m['category'] ?? '') as String,
        cos: cos,
        mapping: mapping,
        note: (m['note'] ?? '') as String,
      );
      docs.add({'id': c.id, 'data': c.toMap()});
    }
    var n = 0;
    for (var i = 0; i < docs.length; i += 300) {
      final d = await Api.call('batch_put', body: {
        'coll': 'courses',
        'docs': docs.sublist(i, i + 300 > docs.length ? docs.length : i + 300),
        'skipExisting': !overwrite,
      });
      n += (d['count'] as num).toInt();
    }
    _changed();
    return n;
  }

  // ---------- batches (admin-maintained student lists)
  List<BatchRoster> _sortBatches(Iterable<BatchRoster> l) => l.toList()..sort((a, b) => compareBatch(a.name, b.name));

  Stream<List<BatchRoster>> batches() =>
      _watch('list', {'coll': 'batches'}, (d) => _sortBatches(_docs(d).map((e) => BatchRoster.fromMap(e.$1, e.$2))));

  Future<List<BatchRoster>> batchesOnce() async => _sortBatches((await _listOnce('batches')).map((e) => BatchRoster.fromMap(e.$1, e.$2)));

  Future<bool> batchExists(String id) async => _doc(await Api.call('get', query: {'coll': 'batches', 'id': id})) != null;

  Future<void> createBatch(BatchRoster b) => _put('batches', b.id, b.toMap(), create: true);

  Future<void> saveBatch(BatchRoster b) => _update('batches', b.id, b.toMap());

  Future<void> deleteBatch(String id) => _delete('batches', id);

  // ---------- offerings
  Stream<List<Offering>> offeringsForSemester(String semesterId) =>
      _watch('list', {'coll': 'offerings', 'semesterId': semesterId}, (d) => _sortOff(_docs(d).map((e) => Offering.fromMap(e.$1, e.$2)).toList()));

  /// Every offering of every semester (admin only): used for batch-wise PO reports.
  Stream<List<Offering>> allOfferings() =>
      _watch('list', {'coll': 'offerings'}, (d) => _sortOff(_docs(d).map((e) => Offering.fromMap(e.$1, e.$2)).toList()));

  /// A teacher gets only their own offerings from the server (the admin can also pass an email).
  Stream<List<Offering>> offeringsForTeacher(String email) => _watch(
      'list',
      {'coll': 'offerings', 'teacher': email.toLowerCase()},
      (d) => _sortOff(_docs(d).map((e) => Offering.fromMap(e.$1, e.$2)).toList()));

  Stream<Offering> offering(String id) => _watch('get', {'coll': 'offerings', 'id': id}, (d) {
        final x = d['doc'];
        if (x is! Map) throw ApiException('This course offering was not found.', 404);
        return Offering.fromMap(x['id'].toString(), Map<String, dynamic>.from(x['data'] as Map));
      });

  List<Offering> _sortOff(List<Offering> l) {
    l.sort((a, b) {
      final x = kLevelTerms.indexOf(a.levelTerm).compareTo(kLevelTerms.indexOf(b.levelTerm));
      if (x != 0) return x;
      final y = a.code.compareTo(b.code);
      return y != 0 ? y : a.section.compareTo(b.section);
    });
    return l;
  }

  Future<String> createOffering(Offering o) async {
    final d = await Api.call('put', body: {'coll': 'offerings', 'data': o.toMap()});
    _changed();
    return d['id'].toString();
  }

  Future<void> assignTeacher(String id, Staff? t) => _update('offerings', id, {
        'teacherEmail': t?.email.toLowerCase() ?? '',
        'teacherName': t?.name ?? '',
      });

  /// Saves the teacher's work (students, assessments) together with the computed summary.
  Future<void> saveWork(Offering o, ObeSettings s, String byEmail) {
    o.results = o.summary(s);
    return _update('offerings', o.id, {...o.teacherWorkMap(), 'updatedBy': byEmail});
  }

  Future<void> submit(Offering o, ObeSettings s, String byEmail) {
    o.results = o.summary(s);
    return _update('offerings', o.id, {...o.teacherWorkMap(), 'status': 'submitted', 'updatedBy': byEmail});
  }

  Future<void> setStatus(String id, String status, String byEmail) => _update('offerings', id, {'status': status, 'updatedBy': byEmail});

  /// Admin: copy the current CO / mapping of the course into an offering.
  Future<void> refreshFromCourse(Offering o, Course c) => _update('offerings', o.id, {
        'cos': c.cos,
        'mapping': mappingToMap(c.mapping),
        'title': c.title,
        'credit': c.credit,
      });

  Future<void> deleteOffering(String id) => _delete('offerings', id);
}
