import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';

const kBrand = Color(0xFF1F4E79);
const kInputFill = Color(0xFFFFF2CC);
const kResultFill = Color(0xFFE2EFDA);

/// Who is signed in, plus the live global settings.
class Session {
  final Staff staff;
  final ObeSettings settings;
  final User user;
  const Session(this.staff, this.settings, this.user);
  String get email => staff.email.toLowerCase();
  bool get isAdmin => staff.isAdmin;
}

String f2(double x) => x.toStringAsFixed(2);
String f1(double x) => x.toStringAsFixed(1);
String fnum(double x) => x == x.roundToDouble() ? x.toInt().toString() : x.toString();

void snack(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? Colors.red.shade700 : null,
    duration: Duration(seconds: error ? 6 : 3),
  ));
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'OK', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: 460, child: Text(message)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r == true;
}

Future<String?> askText(BuildContext context, String title, {String label = '', String initial = '', int lines = 1, String hint = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: lines > 1 ? 640 : 420,
        child: TextField(
          controller: c,
          autofocus: true,
          maxLines: lines,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
      ],
    ),
  );
}

Future<T?> busy<T>(BuildContext context, Future<T> Function() job, {String? done}) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  try {
    final r = await job();
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      if (done != null) snack(context, done);
    }
    return r;
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      snack(context, 'Error: $e', error: true);
    }
    return null;
  }
}

class SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  const SectionCard({super.key, required this.title, required this.child, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kBrand)),
              ...actions,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ]),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String status;
  const StatusChip(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final (c, label) = switch (status) {
      'submitted' => (Colors.orange.shade700, 'Submitted'),
      'approved' => (Colors.green.shade700, 'Approved'),
      _ => (Colors.blueGrey, 'Draft'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: c)),
      child: Text(label, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

Color levelColor(double v) {
  if (v >= 2.5) return Colors.green.shade600;
  if (v >= 2) return Colors.lightGreen.shade600;
  if (v >= 1) return Colors.amber.shade700;
  if (v > 0) return Colors.orange.shade800;
  return Colors.grey.shade400;
}

/// Simple bar chart (0..max) used for CO / PO attainment.
class Bars extends StatelessWidget {
  final List<String> labels;
  final List<double> values;
  final double max;
  final double? target;
  final double height;
  const Bars({super.key, required this.labels, required this.values, this.max = 3, this.target, this.height = 150});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height + 36,
      child: LayoutBuilder(builder: (context, cons) {
        final w = (cons.maxWidth / (values.isEmpty ? 1 : values.length)).clamp(20.0, 70.0);
        return Stack(children: [
          if (target != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 20 + (target!.clamp(0, max) / max) * height,
              child: Container(height: 1.5, color: Colors.red.shade300),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (var i = 0; i < values.length; i++)
                SizedBox(
                  width: w,
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text(values[i] == 0 ? '' : f2(values[i]), style: const TextStyle(fontSize: 10)),
                    Container(
                      width: w * 0.55,
                      height: (values[i].clamp(0, max) / max) * height,
                      decoration: BoxDecoration(color: levelColor(values[i]), borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
                    ),
                    const SizedBox(height: 4),
                    Text(labels[i], style: const TextStyle(fontSize: 11)),
                  ]),
                ),
            ],
          ),
        ]);
      }),
    );
  }
}

/// Compact bordered table built from strings.
class SimpleTable extends StatelessWidget {
  final List<String> headers;
  final List<List<Widget>> rows;
  final Map<int, TableColumnWidth>? widths;
  const SimpleTable({super.key, required this.headers, required this.rows, this.widths});

  static Widget cell(String s, {bool bold = false, Color? bg, TextAlign align = TextAlign.center}) => Container(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Text(s, textAlign: align, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null)),
      );

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        columnWidths: widths,
        border: TableBorder.all(color: Colors.blueGrey.shade200),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: const BoxDecoration(color: Color(0xFFDDEBF7)),
            children: [for (final h in headers) cell(h, bold: true)],
          ),
          ...rows.map((r) => TableRow(children: r)),
        ],
      ),
    );
  }
}

Widget levelCell(double v, {int digits = 2, bool assessed = true}) => Container(
      color: assessed ? levelColor(v).withValues(alpha: 0.25) : null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(assessed ? v.toStringAsFixed(digits) : '-', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
    );
