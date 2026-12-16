import 'engine/obe_engine.dart';
import 'models.dart';

/// PO attainment of one semester for one batch.
class SemesterPo {
  final Semester semester;
  final List<Offering> offerings;
  final List<ProgramPoRow> prog;
  SemesterPo(this.semester, this.offerings, this.prog);
  double get credits => offerings.fold(0.0, (a, o) => a + o.credit);
}

/// PO attainment of one batch: semester by semester, and cumulative over all semesters (the whole 4 years).
class BatchPoReport {
  final String batch;
  final List<SemesterPo> semesters; // oldest first, only semesters with at least one included course
  final List<ProgramPoRow> cumulative;
  final Map<String, List<double?>> byLevelTerm; // average course PO per Level-Term
  BatchPoReport(this.batch, this.semesters, this.cumulative, this.byLevelTerm);

  List<Offering> get offerings => [for (final s in semesters) ...s.offerings];
  int attained(double target) => [for (final p in cumulative) p.courses > 0 && p.average >= target].where((x) => x).length;
}

/// [semestersOldestFirst] decides the order. Offerings are recalculated with the students of [batch] only.
/// Drafts are left out unless [includeDrafts].
BatchPoReport buildBatchPoReport(
  ObeSettings st,
  String batch,
  List<Semester> semestersOldestFirst,
  List<Offering> offerings, {
  bool includeDrafts = false,
}) {
  final bySem = <String, List<Offering>>{};
  for (final o in offerings) {
    if (o.status == 'draft' && !includeDrafts) continue;
    if (o.studentsOf(batch).isEmpty) continue;
    o.results = o.compute(st, batch: batch).toSummaryMap();
    bySem.putIfAbsent(o.semesterId, () => []).add(o);
  }
  final sems = <SemesterPo>[];
  for (final s in semestersOldestFirst) {
    final list = bySem[s.id];
    if (list == null || list.isEmpty) continue;
    list.sort((a, b) {
      final c = a.levelTerm.compareTo(b.levelTerm);
      return c != 0 ? c : a.code.compareTo(b.code);
    });
    sems.add(SemesterPo(s, list, computeProgram([for (final o in list) (o.credit, o.storedPo)])));
  }
  final all = [for (final s in sems) ...s.offerings];
  final cumulative = computeProgram([for (final o in all) (o.credit, o.storedPo)]);
  final byLt = <String, List<double?>>{};
  for (final lt in kLevelTerms) {
    final rows = all.where((o) => o.levelTerm == lt).toList();
    if (rows.isEmpty) continue;
    byLt[lt] = [
      for (var j = 0; j < 12; j++)
        () {
          final v = rows.map((o) => o.storedPo[j]).where((x) => x > 0).toList();
          return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
        }()
    ];
  }
  return BatchPoReport(batch, sems, cumulative, byLt);
}
