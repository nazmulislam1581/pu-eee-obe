import 'package:flutter/material.dart';

import '../engine/obe_engine.dart';
import '../models.dart';
import '../services/excel_io.dart';
import '../services/files.dart';
import 'common.dart';

class MarksTab extends StatefulWidget {
  final Offering o;
  final bool canEdit;
  final VoidCallback onChanged;
  const MarksTab({super.key, required this.o, required this.canEdit, required this.onChanged});

  @override
  State<MarksTab> createState() => _MarksTabState();
}

class _MarksTabState extends State<MarksTab> {
  int sel = 0;
  String? batchFilter; // only students of this batch are listed (null = all)
  int version = 0; // bump to rebuild all text cells after bulk changes

  Offering get o => widget.o;
  Assessment get a => o.assessments[sel];

  void _bulkChanged() {
    setState(() => version++);
    widget.onChanged();
  }

  // ---------------------------------------------------------------- question setup

  Widget _questionSetup() {
    final ed = widget.canEdit;
    final alloc = List<double>.filled(o.nCo, 0);
    final bloom = List<double>.filled(6, 0);
    for (final q in a.questions) {
      if (q.co >= 1 && q.co <= o.nCo) alloc[q.co - 1] += q.max;
      if (q.bloom >= 1 && q.bloom <= 6) bloom[q.bloom - 1] += q.max;
    }
    return SectionCard(
      title: '${a.name}: question setup',
      actions: [
        if (ed)
          FilledButton.tonalIcon(
            onPressed: () {
              final last = a.questions.isEmpty ? null : a.questions.last;
              a.questions.add(Question(
                label: '${a.questions.length + 1}',
                co: last?.co ?? 1,
                bloom: last?.bloom ?? 2,
                max: last?.max ?? 5,
              ));
              _bulkChanged();
            },
            icon: const Icon(Icons.add),
            label: const Text('Add question'),
          ),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Each row is one question (or criterion). Choose the CO it tests, its Bloom level and its full marks.',
            style: TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _qRow(const ['#', 'Question / criterion', 'Sub', 'CO', "Bloom's level", 'Full marks', ''], header: true),
            for (var i = 0; i < a.questions.length; i++) _questionRow(i, ed),
          ]),
        ),
        const SizedBox(height: 10),
        Text(
          'Total ${fnum(a.totalMarks)} marks.   Per CO: '
          '${[for (var k = 0; k < o.nCo; k++) 'CO${k + 1} ${fnum(alloc[k])}'].join(',  ')}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          "Bloom's: ${[for (var b = 0; b < 6; b++) if (bloom[b] > 0) '${kBloomNames[b]} ${fnum(bloom[b])}'].join(',  ')}",
          style: const TextStyle(fontSize: 12),
        ),
      ]),
    );
  }

  static const _qw = [36.0, 190.0, 60.0, 90.0, 150.0, 90.0, 48.0];

  Widget _qRow(List<String> cells, {bool header = false}) => Container(
        color: header ? const Color(0xFFDDEBF7) : null,
        child: Row(children: [
          for (var i = 0; i < cells.length; i++)
            SizedBox(
              width: _qw[i],
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Text(cells[i], style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
              ),
            ),
        ]),
      );

  Widget _questionRow(int i, bool ed) {
    final q = a.questions[i];
    final k = 'q$version-$sel-$i';
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
      child: Row(children: [
        SizedBox(width: _qw[0], child: Text('${i + 1}', textAlign: TextAlign.center)),
        SizedBox(
          width: _qw[1],
          child: _TextCell(
            key: ValueKey('$k-l'),
            initial: q.label,
            enabled: ed,
            onChanged: (v) {
              q.label = v;
              widget.onChanged();
            },
          ),
        ),
        SizedBox(
          width: _qw[2],
          child: _TextCell(
            key: ValueKey('$k-s'),
            initial: q.sub,
            enabled: ed,
            onChanged: (v) {
              q.sub = v;
              widget.onChanged();
            },
          ),
        ),
        SizedBox(
          width: _qw[3],
          child: DropdownButton<int>(
            value: (q.co >= 1 && q.co <= o.nCo) ? q.co : null,
            hint: const Text('CO?'),
            isDense: true,
            items: [for (var c = 1; c <= o.nCo; c++) DropdownMenuItem(value: c, child: Text('CO$c'))],
            onChanged: ed
                ? (v) {
                    setState(() => q.co = v ?? q.co);
                    widget.onChanged();
                  }
                : null,
          ),
        ),
        SizedBox(
          width: _qw[4],
          child: DropdownButton<int>(
            value: q.bloom.clamp(1, 6),
            isDense: true,
            items: [for (var b = 1; b <= 6; b++) DropdownMenuItem(value: b, child: Text('$b ${kBloomNames[b - 1]}'))],
            onChanged: ed
                ? (v) {
                    setState(() => q.bloom = v ?? q.bloom);
                    widget.onChanged();
                  }
                : null,
          ),
        ),
        SizedBox(
          width: _qw[5],
          child: _TextCell(
            key: ValueKey('$k-m'),
            initial: fnum(q.max),
            enabled: ed,
            numeric: true,
            validator: (v) => v != null && v > 0,
            onChanged: (v) {
              final d = double.tryParse(v);
              if (d != null && d > 0) {
                setState(() => q.max = d);
                widget.onChanged();
              }
            },
          ),
        ),
        SizedBox(
          width: _qw[6],
          child: ed
              ? IconButton(
                  tooltip: 'Delete question',
                  icon: const Icon(Icons.delete_outline, size: 19),
                  onPressed: () async {
                    final hasMarks = a.marks.values.any((l) => i < l.length && l[i] != null);
                    if (hasMarks &&
                        !await confirm(context, 'Delete question ${i + 1}?', 'Marks entered for this question will be deleted.',
                            ok: 'Delete', danger: true)) {
                      return;
                    }
                    a.removeQuestion(i);
                    _bulkChanged();
                  },
                )
              : null,
        ),
      ]),
    );
  }

  // ---------------------------------------------------------------- marks grid

  Future<void> _pasteMarks() async {
    final text = await askText(
      context,
      'Paste marks for ${a.name}',
      label: 'Rows: Student ID, (Name), then one mark per question in order',
      hint: '2026751001\tRafiul Hasan\t4\t3.5\t5\n2026751002\tNusrat Jahan\t5\t4\t4.5',
      lines: 14,
    );
    if (text == null || text.trim().isEmpty) return;
    final ids = {for (final s in o.students) s.id};
    var rows = 0;
    var bad = 0;
    final unknown = <String>[];
    for (final r in parseDelimited(text)) {
      if (r.isEmpty) continue;
      final id = r[0].replaceAll('.', '');
      if (!ids.contains(id)) {
        if (double.tryParse(id) == null || id.length >= 5) unknown.add(id);
        continue;
      }
      var rest = r.sublist(1);
      if (rest.isNotEmpty && double.tryParse(rest.first) == null && rest.first.isNotEmpty) rest = rest.sublist(1); // name
      for (var qi = 0; qi < a.questions.length && qi < rest.length; qi++) {
        final s = rest[qi].trim();
        if (s.isEmpty) {
          a.setMark(id, qi, null);
          continue;
        }
        final v = double.tryParse(s);
        if (v == null || v < 0 || v > a.questions[qi].max) {
          bad++;
          continue;
        }
        a.setMark(id, qi, v);
      }
      rows++;
    }
    _bulkChanged();
    if (mounted) {
      snack(
        context,
        '$rows student row(s) pasted.'
        '${bad > 0 ? ' $bad value(s) skipped (not a number or above full marks).' : ''}'
        '${unknown.isNotEmpty ? ' Not in the student list: ${unknown.take(5).join(', ')}${unknown.length > 5 ? '...' : ''}' : ''}',
        error: bad > 0 || unknown.isNotEmpty,
      );
    }
  }

  Future<void> _uploadTemplate() async {
    try {
      final f = await pickFile(accept: '.xlsx');
      if (f == null) return;
      final rep = importMarks(o, f.bytes);
      _bulkChanged();
      if (!mounted) return;
      if (rep.problems.isEmpty) {
        snack(context, '${rep.filled} marks imported from ${f.name}.');
      } else {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('${rep.filled} marks imported, ${rep.problems.length} problem(s)'),
            content: SizedBox(
              width: 560,
              height: 320,
              child: ListView(children: [for (final p in rep.problems) Text('- $p')]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        );
      }
    } catch (e) {
      if (mounted) snack(context, 'Could not read the file: $e', error: true);
    }
  }

  Widget _marksGrid() {
    final ed = widget.canEdit;
    if (batchFilter != null && !o.batches.contains(batchFilter)) batchFilter = null;
    final shown = o.studentsOf(batchFilter);
    const wSl = 40.0, wId = 120.0, wName = 200.0, wQ = 74.0, wT = 70.0;
    final width = wSl + wId + wName + wQ * a.questions.length + wT;
    Widget head(String t, double w, {String? sub}) => Container(
          width: w,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(children: [
            Text(t, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
            if (sub != null) Text(sub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
          ]),
        );
    return SectionCard(
      title: '${a.name}: marks',
      actions: [
        if (ed) FilledButton.tonalIcon(onPressed: _pasteMarks, icon: const Icon(Icons.content_paste), label: const Text('Paste from Excel')),
        OutlinedButton.icon(
          onPressed: () => downloadBytes(marksTemplate(o), '${o.code} Sec ${o.section} marks.xlsx', kXlsxMime),
          icon: const Icon(Icons.download),
          label: const Text('Excel template (all assessments)'),
        ),
        if (ed) OutlinedButton.icon(onPressed: _uploadTemplate, icon: const Icon(Icons.upload_file), label: const Text('Upload filled template')),
        if (ed)
          TextButton(
            onPressed: () async {
              if (await confirm(context, 'Clear all marks of ${a.name}?', 'This cannot be undone after saving.', ok: 'Clear', danger: true)) {
                a.marks.clear();
                _bulkChanged();
              }
            },
            child: Text('Clear marks', style: TextStyle(color: Colors.red.shade700)),
          ),
      ],
      child: o.students.isEmpty
          ? const Text('Add students first (Students tab).')
          : a.questions.isEmpty
              ? const Text('Add questions first (question setup above).')
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (o.hasBatches)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        const Text('Students:', style: TextStyle(fontWeight: FontWeight.w600)),
                        ChoiceChip(
                          label: Text('All (${o.students.length})'),
                          selected: batchFilter == null,
                          onSelected: (_) => setState(() => batchFilter = null),
                        ),
                        for (final b in o.batches)
                          ChoiceChip(
                            label: Text('${batchLabel(b)} (${o.studentsOf(b).length})'),
                            selected: batchFilter == b,
                            onSelected: (_) => setState(() => batchFilter = b),
                          ),
                      ]),
                    ),
                  SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    child: Column(children: [
                      Container(
                        color: const Color(0xFFDDEBF7),
                        child: Row(children: [
                          head('Sl', wSl),
                          head('Student ID', wId),
                          head('Name', wName),
                          for (final q in a.questions) head('Q${q.label}${q.sub}', wQ, sub: 'CO${q.co} / ${fnum(q.max)}'),
                          head('Total', wT, sub: fnum(a.totalMarks)),
                        ]),
                      ),
                      SizedBox(
                        height: (shown.length * 40.0).clamp(80.0, 560.0),
                        child: ListView.builder(
                          itemCount: shown.length,
                          itemExtent: 40,
                          itemBuilder: (context, i) {
                            final s = shown[i];
                            return _MarkRow(
                              key: ValueKey('r$version-$sel-$batchFilter-${s.id}'),
                              index: i,
                              student: s,
                              a: a,
                              enabled: ed,
                              widths: const [wSl, wId, wName, wQ, wT],
                              onChanged: widget.onChanged,
                            );
                          },
                        ),
                      ),
                    ]),
                  ),
                ),
                ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (o.assessments.isEmpty) return const Center(child: Text('No assessments defined.'));
    if (sel >= o.assessments.length) sel = 0;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < o.assessments.length; i++)
          ChoiceChip(
            label: Text('${o.assessments[i].name} (${fnum(o.assessments[i].totalMarks)})'),
            selected: sel == i,
            onSelected: (_) => setState(() => sel = i),
          ),
      ]),
      const SizedBox(height: 12),
      _questionSetup(),
      _marksGrid(),
    ]);
  }
}

class _MarkRow extends StatefulWidget {
  final int index;
  final Student student;
  final Assessment a;
  final bool enabled;
  final List<double> widths;
  final VoidCallback onChanged;
  const _MarkRow({
    super.key,
    required this.index,
    required this.student,
    required this.a,
    required this.enabled,
    required this.widths,
    required this.onChanged,
  });

  @override
  State<_MarkRow> createState() => _MarkRowState();
}

class _MarkRowState extends State<_MarkRow> {
  double get total {
    var t = 0.0;
    for (var i = 0; i < widget.a.questions.length; i++) {
      t += widget.a.mark(widget.student.id, i) ?? 0;
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.widths;
    final a = widget.a;
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
      child: Row(children: [
        SizedBox(width: w[0], child: Text('${widget.index + 1}', textAlign: TextAlign.center)),
        SizedBox(width: w[1], child: Text(widget.student.id, style: const TextStyle(fontSize: 12.5))),
        SizedBox(width: w[2], child: Text(widget.student.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
        for (var qi = 0; qi < a.questions.length; qi++)
          SizedBox(
            width: w[3],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: _TextCell(
                initial: a.mark(widget.student.id, qi) == null ? '' : fnum(a.mark(widget.student.id, qi)!),
                enabled: widget.enabled,
                numeric: true,
                filled: true,
                validator: (v) => v == null || (v >= 0 && v <= a.questions[qi].max),
                onChanged: (s) {
                  final t = s.trim();
                  final v = t.isEmpty ? null : double.tryParse(t);
                  if (t.isNotEmpty && (v == null || v < 0 || v > a.questions[qi].max)) return;
                  a.setMark(widget.student.id, qi, v);
                  setState(() {});
                  widget.onChanged();
                },
              ),
            ),
          ),
        SizedBox(width: w[4], child: Text(fnum(total), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

/// A small text field that keeps its own controller and shows red when the value is invalid.
class _TextCell extends StatefulWidget {
  final String initial;
  final bool enabled;
  final bool numeric;
  final bool filled;
  final bool Function(double? v)? validator;
  final ValueChanged<String> onChanged;
  const _TextCell({
    super.key,
    required this.initial,
    required this.enabled,
    required this.onChanged,
    this.numeric = false,
    this.filled = false,
    this.validator,
  });

  @override
  State<_TextCell> createState() => _TextCellState();
}

class _TextCellState extends State<_TextCell> {
  late final TextEditingController c = TextEditingController(text: widget.initial);
  bool bad = false;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: c,
      enabled: widget.enabled,
      textAlign: widget.numeric ? TextAlign.center : TextAlign.start,
      keyboardType: widget.numeric ? const TextInputType.numberWithOptions(decimal: true) : null,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        isDense: true,
        filled: widget.filled,
        fillColor: bad ? Colors.red.shade100 : kInputFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        border: const OutlineInputBorder(),
        errorText: null,
      ),
      onChanged: (s) {
        if (widget.validator != null) {
          final t = s.trim();
          final v = t.isEmpty ? null : double.tryParse(t);
          final ok = (t.isEmpty || v != null) && widget.validator!(v);
          if (ok == bad) setState(() => bad = !ok);
        }
        widget.onChanged(s);
      },
    );
  }
}
