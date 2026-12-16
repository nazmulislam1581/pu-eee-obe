import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'admin_batch_po.dart';
import 'admin_batches.dart';
import 'admin_courses.dart';
import 'admin_dashboard.dart';
import 'admin_offerings.dart';
import 'admin_settings.dart';
import 'admin_staff.dart';
import 'common.dart';
import 'teacher_home.dart';

class AdminHome extends StatefulWidget {
  final Session session;
  const AdminHome({super.key, required this.session});
  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int idx = 0;

  static const _dest = [
    (Icons.insights, 'Dashboard'),
    (Icons.school, 'Batch PO'),
    (Icons.assignment, 'Offerings'),
    (Icons.menu_book, 'Courses'),
    (Icons.groups, 'Batches'),
    (Icons.people, 'Staff'),
    (Icons.settings, 'Settings'),
    (Icons.co_present, 'My courses'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final body = switch (idx) {
      0 => AdminDashboard(session: s),
      1 => AdminBatchPo(session: s),
      2 => AdminOfferings(session: s),
      3 => AdminCourses(session: s),
      4 => AdminBatches(session: s),
      5 => AdminStaff(session: s),
      6 => AdminSettings(session: s),
      _ => MyCourses(session: s),
    };
    final wide = MediaQuery.of(context).size.width > 900;
    return Scaffold(
      appBar: AppBar(
        title: Text('${s.settings.institution}  -  OBE Admin  -  ${_dest[idx].$2}'),
        actions: [
          Center(child: Text(s.staff.name.isEmpty ? s.email : s.staff.name)),
          const SizedBox(width: 8),
          IconButton(tooltip: 'Sign out', onPressed: () => FirebaseAuth.instance.signOut(), icon: const Icon(Icons.logout)),
        ],
      ),
      drawer: wide
          ? null
          : Drawer(
              child: ListView(children: [
                const DrawerHeader(child: Text('OBE Admin', style: TextStyle(fontSize: 20))),
                for (var i = 0; i < _dest.length; i++)
                  ListTile(
                    leading: Icon(_dest[i].$1),
                    title: Text(_dest[i].$2),
                    selected: i == idx,
                    onTap: () {
                      setState(() => idx = i);
                      Navigator.pop(context);
                    },
                  ),
              ]),
            ),
      body: Row(children: [
        if (wide)
          NavigationRail(
            selectedIndex: idx,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: (i) => setState(() => idx = i),
            destinations: [for (final d in _dest) NavigationRailDestination(icon: Icon(d.$1), label: Text(d.$2))],
          ),
        if (wide) const VerticalDivider(width: 1),
        Expanded(child: body),
      ]),
    );
  }
}
