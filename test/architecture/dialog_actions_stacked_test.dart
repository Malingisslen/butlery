import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files that own the stacked layout itself and so may mention raw actions.
const _allowlist = <String>{
  'lib/widgets/common/dialogs/dialog_actions_stack.dart',
  // Passes on the actions it is given; its callers are read as AlertDialogs.
  'lib/widgets/common/dialogs/butlery_alert_dialog.dart',
};

/// The shared shells, which may build Flutter's dialog.
const _shells = <String>{
  'lib/widgets/common/dialogs/butlery_alert_dialog.dart',
  // ButleryProgressDialog.
  'lib/widgets/common/dialogs/butlery_dialog.dart',
  // LoadingDialog.
  'lib/widgets/common/dialogs/base_dialog.dart',
};

/// Returns one message per direct `AlertDialog(`, comment lines aside.
List<String> findDirectAlertDialogs(String source, String label) {
  final direct = RegExp(r'\b(?:Cupertino)?AlertDialog(?:\.adaptive)?\(');
  final lines = source.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      if (!lines[i].trimLeft().startsWith('//') && direct.hasMatch(lines[i]))
        '$label:${i + 1}',
  ];
}

/// Returns one message per `AlertDialog(` whose `actions:` argument is not
/// wrapped in `stackedDialogActions(`.
List<String> findUnstackedAlertDialogs(String source, String label) {
  final problems = <String>[];
  for (final m in RegExp(r'\b(?:Butlery)?AlertDialog\(').allMatches(source)) {
    var depth = 1;
    var i = m.end;
    while (depth > 0 && i < source.length) {
      final c = source[i];
      if ('([{'.contains(c)) depth++;
      if (')]}'.contains(c)) depth--;
      i++;
    }
    final body = source.substring(m.end, i);
    // Only an `actions:` at the dialog's own argument level counts, not one
    // belonging to a nested widget.
    var d = 0;
    for (var k = 0; k < body.length; k++) {
      final c = body[k];
      if ('([{'.contains(c)) d++;
      if (')]}'.contains(c)) d--;
      if (d == 0 && body.startsWith('actions:', k)) {
        final rest = body.substring(k + 'actions:'.length).trimLeft();
        if (!rest.startsWith('stackedDialogActions(')) {
          final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
          problems.add('$label:$line');
        }
        break;
      }
    }
  }
  return problems;
}

void main() {
  test(
    'every AlertDialog with actions stacks them via stackedDialogActions',
    () {
      final problems = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (_allowlist.contains(path)) continue;
        problems.addAll(
          findUnstackedAlertDialogs(entity.readAsStringSync(), path),
        );
      }
      expect(
        problems,
        isEmpty,
        reason:
            'Wrap AlertDialog actions in stackedDialogActions([cancel, ..., '
            'primary]) from dialog_actions_stack.dart.',
      );
    },
  );

  test('only the shared shells build an AlertDialog', () {
    final problems = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (_shells.contains(path)) continue;
      problems.addAll(
        findDirectAlertDialogs(entity.readAsStringSync(), path),
      );
    }
    expect(
      problems,
      isEmpty,
      reason: 'Use ButleryDialog from butlery_dialog.dart.',
    );
  });

  group('scan self-test', () {
    test('refuses a direct AlertDialog and accepts the shell', () {
      const source = '''
Widget a() => AlertDialog(title: Text('x'));
Widget b() => AlertDialog.adaptive();
Widget c() => ButleryAlertDialog(title: Text('x'));
Widget d() => ButleryDialog(title: 'x', actions: const []);
// AlertDialog( in a comment''';
      expect(findDirectAlertDialogs(source, 'fixture'), [
        'fixture:1',
        'fixture:2',
      ]);
    });

    test('catches unwrapped actions', () {
      const bad = '''
Widget a() => AlertDialog(
  title: Text('x'),
  actions: [TextButton(onPressed: null, child: Text('ok'))],
);''';
      expect(findUnstackedAlertDialogs(bad, 'fixture'), ['fixture:1']);
    });

    test('accepts wrapped actions and dialogs without actions', () {
      const good = '''
Widget a() => AlertDialog(
  actions: stackedDialogActions([TextButton(onPressed: null, child: Text('ok'))]),
);
Widget b() => AlertDialog(title: Text('x'));''';
      expect(findUnstackedAlertDialogs(good, 'fixture'), isEmpty);
    });

    test('ignores actions of a nested widget', () {
      const nested = '''
Widget a() => AlertDialog(content: Foo(actions: [Bar()]));''';
      expect(findUnstackedAlertDialogs(nested, 'fixture'), isEmpty);
    });
  });
}
