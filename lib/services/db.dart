import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../engine/obe_engine.dart';
import '../models.dart';

/// All Firestore access in one place.
class Db {
  Db._();
  static final Db I = Db._();
  final FirebaseFirestore fs = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _staff => fs.collection('staff');
  CollectionReference<Map<String, dynamic>> get _courses => fs.collection('courses');
  CollectionReference<Map<String, dynamic>> get _semesters => fs.collection('semesters');
  CollectionReference<Map<String, dynamic>> get _offerings => fs.collection('offerings');
  CollectionReference<Map<String, dynamic>> get _batches => fs.collection('batches');
  DocumentReference<Map<String, dynamic>> get _settings => fs.collection('settings').doc('global');

  // ---------- settings
  Stream<ObeSettings> settings() => _settings.snapshots().map((d) => ObeSettings.fromMap(d.data()));
  Future<ObeSettings> settingsOnce() async => ObeSettings.fromMap((await _settings.get()).data());
  Future<void> saveSettings(ObeSettings s) => _settings.set(s.toMap(), SetOptions(merge: true));

  // ---------- staff
  Future<Staff?> staffFor(String email) async {
    final d = await _staff.doc(email.toLowerCase()).get();
    if (!d.exists) return null;
    return Staff.fromMap(d.id, d.data()!);
  }

  Stream<List<Staff>> staffList() => _staff.snapshots().map((q) =>
      q.docs.map((d) => Staff.fromMap(d.id, d.data())).toList()..sort((a, b) => a.name.compareTo(b.name)));

  Future<void> saveStaff(Staff s) =>
      _staff.doc(s.email.toLowerCase()).set({...s.toMap(), 'email': s.email.toLowerCase()}, SetOptions(merge: true));
  Future<void> deleteStaff(String email) => _staff.doc(email.toLowerCase()).delete();

  // ---------- semesters
  Stream<List<Semester>> semesters() => _semesters.orderBy('createdAt', descending: true).snapshots().map(
      (q) => q.docs.map((d) => Semester.fromMap(d.id, d.data())).toList());

  Future<String> addSemester(String name) async {
    final ref = await _semesters.add({'name': name, 'createdAt': FieldValue.serverTimestamp()});
    return ref.id;
  }

  Future<void> deleteSemester(String id) => _semesters.doc(id).delete();

  // ---------- courses
  Stream<List<Course>> courses() => _courses.snapshots().map((q) {
        final l = q.docs.map((d) => Course.fromMap(d.id, d.data())).toList();
        l.sort((a, b) {
          final x = kLevelTerms.indexOf(a.levelTerm).compareTo(kLevelTerms.indexOf(b.levelTerm));
          return x != 0 ? x : a.code.compareTo(b.code);
        });
        return l;
      });

  Future<void> saveCourse(Course c) => _courses.doc(c.id).set(c.toMap());
  Future<void> deleteCourse(String id) => _courses.doc(id).delete();

  /// Loads assets/curriculum.json (PU EEE OBE curriculum, Jan 2024) into the courses collection.
  Future<int> importCurriculum({bool overwrite = false}) async {
    final raw = jsonDecode(await rootBundle.loadString('assets/curriculum.json')) as List;
    final existing = (await _courses.get()).docs.map((d) => d.id).toSet();
    var batch = fs.batch();
    var n = 0;
    var inBatch = 0;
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
      if (!overwrite && existing.contains(c.id)) continue;
      batch.set(_courses.doc(c.id), c.toMap());
      n++;
      if (++inBatch == 400) {
        await batch.commit();
        batch = fs.batch();
        inBatch = 0;
      }
    }
    if (inBatch > 0) await batch.commit();
    return n;
  }

  // ---------- batches (admin-maintained student lists)
  List<BatchRoster> _sortBatches(Iterable<BatchRoster> l) => l.toList()..sort((a, b) => compareBatch(a.name, b.name));

  Stream<List<BatchRoster>> batches() =>
      _batches.snapshots().map((q) => _sortBatches(q.docs.map((d) => BatchRoster.fromMap(d.id, d.data()))));

  Future<List<BatchRoster>> batchesOnce() async =>
      _sortBatches((await _batches.get()).docs.map((d) => BatchRoster.fromMap(d.id, d.data())));

  Future<bool> batchExists(String id) async => (await _batches.doc(id).get()).exists;

  Future<void> createBatch(BatchRoster b) =>
      _batches.doc(b.id).set({...b.toMap(), 'createdAt': FieldValue.serverTimestamp(), 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> saveBatch(BatchRoster b) =>
      _batches.doc(b.id).update({...b.toMap(), 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> deleteBatch(String id) => _batches.doc(id).delete();

  // ---------- offerings
  Stream<List<Offering>> offeringsForSemester(String semesterId) => _offerings
      .where('semesterId', isEqualTo: semesterId)
      .snapshots()
      .map((q) => _sortOff(q.docs.map(Offering.fromDoc).toList()));

  /// Every offering of every semester (admin only): used for batch-wise PO reports.
  Stream<List<Offering>> allOfferings() => _offerings.snapshots().map((q) => _sortOff(q.docs.map(Offering.fromDoc).toList()));

  Stream<List<Offering>> offeringsForTeacher(String email) => _offerings
      .where('teacherEmail', isEqualTo: email.toLowerCase())
      .snapshots()
      .map((q) => _sortOff(q.docs.map(Offering.fromDoc).toList()));

  Stream<Offering> offering(String id) => _offerings.doc(id).snapshots().map(Offering.fromDoc);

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
    final ref = await _offerings.add({
      ...o.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> assignTeacher(String id, Staff? t) => _offerings.doc(id).update({
        'teacherEmail': t?.email.toLowerCase() ?? '',
        'teacherName': t?.name ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Saves the teacher's work (students, assessments) together with the computed summary.
  Future<void> saveWork(Offering o, ObeSettings s, String byEmail) {
    o.results = o.summary(s);
    return _offerings.doc(o.id).update({
      ...o.teacherWorkMap(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': byEmail,
    });
  }

  Future<void> submit(Offering o, ObeSettings s, String byEmail) {
    o.results = o.summary(s);
    return _offerings.doc(o.id).update({
      ...o.teacherWorkMap(),
      'status': 'submitted',
      'updatedAt': FieldValue.serverTimestamp(),
      'submittedAt': FieldValue.serverTimestamp(),
      'updatedBy': byEmail,
    });
  }

  Future<void> setStatus(String id, String status, String byEmail) => _offerings.doc(id).update({
        'status': status,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': byEmail,
      });

  /// Admin: copy the current CO / mapping of the course into an offering.
  Future<void> refreshFromCourse(Offering o, Course c) => _offerings.doc(o.id).update({
        'cos': c.cos,
        'mapping': mappingToMap(c.mapping),
        'title': c.title,
        'credit': c.credit,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> deleteOffering(String id) => _offerings.doc(id).delete();
}
