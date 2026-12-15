import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/db.dart';
import 'common.dart';
import 'offering_page.dart';

class TeacherHome extends StatelessWidget {
  final Session session;
  const TeacherHome({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My courses  -  OBE Attainment'),
        actions: [
          Center(child: Text(session.staff.name.isEmpty ? session.email : session.staff.name)),
          const SizedBox(width: 8),
          IconButton(tooltip: 'Sign out', onPressed: () => FirebaseAuth.instance.signOut(), icon: const Icon(Icons.logout)),
        ],
      ),
      body: MyCourses(session: session),
    );
  }
}

/// Offerings assigned to the signed-in person (used by teachers and by admins who also teach).
class MyCourses extends StatelessWidget {
  final Session session;
  const MyCourses({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Offering>>(
      stream: Db.I.offeringsForTeacher(session.email),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final list = snap.data!;
        if (list.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('No course has been assigned to you yet.\nThe OBE admin assigns courses to teachers each semester.',
                  textAlign: TextAlign.center),
            ),
          );
        }
        final bySem = <String, List<Offering>>{};
        for (final o in list) {
          bySem.putIfAbsent(o.semesterName, () => []).add(o);
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Open a course, enter the student list and marks, check the results, then press Submit. '
              'After submission the course is locked; ask the admin if you need to change something.',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 12),
            for (final e in bySem.entries) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(e.key, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: kBrand)),
              ),
              Wrap(spacing: 12, runSpacing: 12, children: [for (final o in e.value) OfferingCard(o: o, session: session)]),
            ],
          ],
        );
      },
    );
  }
}

class OfferingCard extends StatelessWidget {
  final Offering o;
  final Session session;
  const OfferingCard({super.key, required this.o, required this.session});

  @override
  Widget build(BuildContext context) {
    var total = 0;
    var filled = 0;
    for (final a in o.assessments) {
      for (final s in o.students) {
        for (var i = 0; i < a.questions.length; i++) {
          total++;
          if (a.mark(s.id, i) != null) filled++;
        }
      }
    }
    final pct = total == 0 ? 0.0 : filled / total;
    return SizedBox(
      width: 330,
      child: Card(
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => OfferingPage(offeringId: o.id, session: session))),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(o.code, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(width: 8),
                Text('Sec ${o.section}'),
                const Spacer(),
                StatusChip(o.status),
              ]),
              const SizedBox(height: 4),
              Text(o.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              Text('${typeLabel(o.type)}  |  ${o.levelTerm}  |  ${o.students.length} students', style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: pct, minHeight: 6, borderRadius: BorderRadius.circular(3)),
              const SizedBox(height: 4),
              Text('Marks entered: ${(pct * 100).toStringAsFixed(0)}%', style: const TextStyle(fontSize: 12)),
              if (o.results != null) Text('Average CO attainment: ${f2(o.storedAvgCo)}', style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }
}
