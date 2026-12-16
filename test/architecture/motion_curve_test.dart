// Every curve in the app is AppMotion.curve (tokens.json motion.easing), so a
// widget that animates names it, and a hand-picked curve is a speed nobody
// decided. The files that still draw their own curve are pinned by count.
// Declarative Animated* widgets default to a linear curve, so each one must
// name its curve; the shared surfaces (ButleryAnimatedDisc and the like) carry
// the token curve as their own default and are not scanned.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _ownCurves = <String, int>{
  'lib/widgets/common/brand/butlery_cloche.dart': 2,
  'lib/widgets/common/brand/butlery_cloche_lift.dart': 1,
  'lib/widgets/common/brand/start_splash.dart': 2,
};

const _motionFile = 'lib/theme/app_motion.dart';

/// Animated widgets that take a curve, and the named arguments each needs.
const _curveArgs = <String, List<String>>{
  'AnimatedContainer': ['curve'],
  'AnimatedOpacity': ['curve'],
  'AnimatedAlign': ['curve'],
  'AnimatedPadding': ['curve'],
  'AnimatedPositioned': ['curve'],
  'AnimatedPositionedDirectional': ['curve'],
  'AnimatedSize': ['curve'],
  'AnimatedRotation': ['curve'],
  'AnimatedScale': ['curve'],
  'AnimatedSlide': ['curve'],
  'AnimatedFractionallySizedBox': ['curve'],
  'AnimatedDefaultTextStyle': ['curve'],
  'AnimatedPhysicalModel': ['curve'],
  'AnimatedSwitcher': ['switchInCurve', 'switchOutCurve'],
  'AnimatedCrossFade': ['firstCurve', 'sizeCurve'],
  'TweenAnimationBuilder': ['curve'],
};

/// Calls that move something over time and take both a time and a curve.
const _timedCalls = [
  'animateTo',
  'animateToPage',
  'ensureVisible',
  'nextPage',
  'previousPage',
];

String _code(String path) => File(path)
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

final _curveUse = RegExp(r'\bCurves\.|\bEasing\.|\bCubic\(');

/// The arguments of the call whose `(` is at [open], with everything nested
/// in brackets blanked, so a `curve:` further down a child does not count.
String _topLevelArgs(String code, int open) {
  final out = StringBuffer();
  var depth = 0;
  for (var i = open; i < code.length; i++) {
    final c = code[i];
    if (c == "'" || c == '"') {
      final end = code.indexOf(c, i + 1);
      if (end == -1) break;
      i = end;
      if (depth == 1) out.write('s');
      continue;
    }
    if (c == '(' || c == '[' || c == '{') {
      depth++;
      if (depth == 1) continue;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) return out.toString();
      continue;
    }
    if (depth == 1) out.write(c);
  }
  return out.toString();
}

bool _names(String args, String name) => RegExp('\\b$name\\s*:').hasMatch(args);

List<String> animatedWithoutCurve(String path, String code) {
  final found = <String>[];
  final widgets = RegExp(
    '\\b(${_curveArgs.keys.join('|')})\\b(?:<[^>(]*>)?\\s*\\(',
  );
  for (final m in widgets.allMatches(code)) {
    final args = _topLevelArgs(code, m.end - 1);
    for (final need in _curveArgs[m.group(1)]!) {
      if (!_names(args, need)) found.add('$path ${m.group(1)} lacks $need:');
    }
  }
  return found;
}

List<String> timedCallWithoutCurve(String path, String code) {
  final found = <String>[];
  final calls = RegExp('\\.(${_timedCalls.join('|')})\\(');
  for (final m in calls.allMatches(code)) {
    final args = _topLevelArgs(code, m.end - 1);
    if (args.trim().isEmpty) continue;
    // ensureVisible with no duration jumps at once, so there is no curve.
    if (m.group(1) == 'ensureVisible' && !_names(args, 'duration')) continue;
    for (final need in ['duration', 'curve']) {
      if (!_names(args, need)) found.add('$path ${m.group(1)} lacks $need:');
    }
  }
  return found;
}

Iterable<String> _libFiles() sync* {
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    yield f.path.replaceAll(r'\', '/');
  }
}

void main() {
  test('a hand-picked curve lives only where the map says', () {
    final counts = <String, int>{};
    for (final path in _libFiles()) {
      if (path == _motionFile) continue;
      final n = _curveUse.allMatches(_code(path)).length;
      if (n > 0) counts[path] = n;
    }
    expect(counts, _ownCurves);
  });

  test('every Animated widget names its curve', () {
    final found = <String>[];
    for (final path in _libFiles()) {
      found.addAll(animatedWithoutCurve(path, _code(path)));
    }
    expect(found, isEmpty, reason: 'pass curve: AppMotion.curve');
  });

  test('every timed scroll, page and tab move names time and curve', () {
    final found = <String>[];
    for (final path in _libFiles()) {
      found.addAll(timedCallWithoutCurve(path, _code(path)));
    }
    expect(found, isEmpty, reason: 'pass duration: and curve: AppMotion.curve');
  });

  test('the scans see what they are meant to catch', () {
    expect(_curveUse.hasMatch('curve: Curves.easeIn'), isTrue);
    expect(_curveUse.hasMatch('const Cubic(0, 0, 1, 1)'), isTrue);
    expect(_curveUse.hasMatch('curve: AppMotion.curve'), isFalse);

    expect(
      animatedWithoutCurve('x', 'AnimatedOpacity(opacity: 1, child: a)'),
      ['x AnimatedOpacity lacks curve:'],
    );
    expect(
      animatedWithoutCurve(
        'x',
        'AnimatedOpacity(duration: d, curve: AppMotion.curve, child: a)',
      ),
      isEmpty,
    );
    // A curve further down a child is not the widget's own.
    expect(
      animatedWithoutCurve(
        'x',
        'AnimatedContainer(child: AnimatedSize(curve: c, child: a))',
      ),
      ['x AnimatedContainer lacks curve:'],
    );
    expect(
      animatedWithoutCurve(
        'x',
        'AnimatedSwitcher(switchInCurve: c, child: a)',
      ),
      ['x AnimatedSwitcher lacks switchOutCurve:'],
    );
    expect(
      animatedWithoutCurve(
        'x',
        'TweenAnimationBuilder<double>(duration: d, builder: b)',
      ),
      ['x TweenAnimationBuilder lacks curve:'],
    );
    // Not a curve-taking widget: the scan leaves it alone.
    expect(animatedWithoutCurve('x', 'AnimatedBuilder(animation: a)'), isEmpty);

    expect(timedCallWithoutCurve('x', 'c.animateTo(1)'), [
      'x animateTo lacks duration:',
      'x animateTo lacks curve:',
    ]);
    expect(
      timedCallWithoutCurve(
        'x',
        'Scrollable.ensureVisible(t, duration: d, alignment: 0.1)',
      ),
      ['x ensureVisible lacks curve:'],
    );
    expect(
      timedCallWithoutCurve('x', 'p.nextPage(duration: d, curve: c)'),
      isEmpty,
    );
    expect(timedCallWithoutCurve('x', 'p.nextPage()'), isEmpty);
    expect(timedCallWithoutCurve('x', 'p.ensureVisible(box)'), isEmpty);
  });
}
