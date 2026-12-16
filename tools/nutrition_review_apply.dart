/// Brings Malin's marks from the review page (BUT-2499 del G) into the repo.
///
/// ```
/// dart run tools/nutrition_review_apply.dart <marks.json>
/// ```
///
/// `<marks.json>` is the page's `marks` collection as the artefact database
/// returns it: a JSON array or one JSON object per line, each a mark
/// `{id, s, t, at, sig}` or a document wrapping one under `data`.
///
/// A "Stämmer" mark whose signature still matches the row sets `check=malin`
/// in NUTRITION.csv and records the signature in the approvals file; a "Fel"
/// mark on a row she had approved sets it back to `check=agent`. Every mark
/// except an approval is printed for the thread to act on: "Fel" with her comment,
/// and marks made on values that have changed since. Only the `check` cell of
/// an approved row is rewritten; every other line keeps its bytes.
library;

import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';

import 'nutrition_review_page.dart' show approvalsPath, rowKey, rowSig;
import 'nutrition_table_build.dart' show nutritionCsvPath, parseCsv;

List<Map<String, dynamic>> readMarks(String text) {
  final trimmed = text.trim();
  final raw = trimmed.startsWith('[')
      ? jsonDecode(trimmed) as List
      : [
          for (final l in const LineSplitter().convert(trimmed))
            if (l.trim().isNotEmpty) jsonDecode(l),
        ];
  return [
    for (final m in raw.cast<Map<String, dynamic>>())
      (m['data'] as Map<String, dynamic>?) ?? m,
  ];
}

/// Replaces the `check` cell of one CSV line, keeping the rest of its bytes.
/// `check` and `note` are the last two columns, so only the tail is rebuilt.
String withCheck(String line, Map<String, String> row, String check) {
  String tail(String c) => csv.encode([
    [c, row['note'] ?? ''],
  ]).trimRight();
  final old = tail(row['check']!);
  if (!line.endsWith(',$old')) {
    throw StateError('cannot locate the check cell in: $line');
  }
  return '${line.substring(0, line.length - old.length)}${tail(check)}';
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tools/nutrition_review_apply.dart <marks>');
    exit(64);
  }
  final marks = readMarks(File(args.first).readAsStringSync());
  final file = File(nutritionCsvPath);
  final text = file.readAsStringSync();
  final rows = {for (final r in parseCsv(text)) rowKey(r): r};

  final approve = <String>{};
  final revoke = <String>{};
  final wrong = <String>[];
  final stale = <String>[];
  for (final m in marks) {
    final id = m['id'] as String? ?? '';
    final row = rows[id];
    final comment = (m['t'] as String? ?? '').trim();
    if (row == null) {
      // Ingredients with no nutrition row: her suggestion of a food.
      wrong.add('$id (utan livsmedel): $comment');
    } else if (m['sig'] != rowSig(row)) {
      stale.add('$id: markerad ${m['s']} på äldre värden: $comment');
    } else if (m['s'] == 'ok') {
      approve.add(id);
    } else {
      // "Fel" on a row she approved earlier withdraws that approval.
      if (row['check'] == 'malin') revoke.add(id);
      wrong.add('$id: $comment');
    }
  }

  // Read before anything is written, so a missing file stops the run clean.
  final existing = File(approvalsPath).readAsLinesSync();
  final lines = text.split('\n');
  final approved = <String>[];
  for (var i = 1; i < lines.length; i++) {
    if (lines[i].trim().isEmpty) continue;
    final row = parseCsv('${lines.first}\n${lines[i]}').single;
    final key = rowKey(row);
    if (approve.contains(key)) {
      lines[i] = withCheck(lines[i], row, 'malin');
      approved.add(key);
    } else if (revoke.contains(key)) {
      lines[i] = withCheck(lines[i], row, 'agent');
    }
  }

  final today = DateTime.now().toIso8601String().substring(0, 10);
  final kept = [
    for (final l in existing.skip(1))
      if (l.trim().isNotEmpty &&
          !{...approve, ...revoke}.contains(
            parseCsv('${existing.first}\n$l').single['key'],
          ))
        l,
  ];
  final added = [
    for (final key in approved)
      csv.encode([
        [key, rowSig(rows[key]!), today],
      ]).trimRight(),
  ];
  file.writeAsStringSync(lines.join('\n'));
  File(approvalsPath).writeAsStringSync(
    '${[existing.first, ...kept, ...added].join('\n')}\n',
  );

  stdout
    ..writeln('Godkända: ${approved.length}')
    ..writeln('Godkännanden återtagna: ${revoke.length}')
    ..writeln('Fel att åtgärda: ${wrong.length}')
    ..writeAll(wrong.map((w) => '  $w\n'))
    ..writeln('Markerade på äldre värden: ${stale.length}')
    ..writeAll(stale.map((w) => '  $w\n'))
    ..writeln('Kör sedan: dart run tools/nutrition_table_build.dart');
}
