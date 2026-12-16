// With the system's "Reduce motion" on nothing in the app moves; the end
// state shows at once (tokens.json motion.reducedMotion). This guard keeps
// that true for new code: a declarative Animated widget or a timed move takes
// its time through respectingMotion/getDuration, and a file that owns an
// AnimationController reads the setting. What is let through is listed with
// its reason, and the list only shrinks.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _declarative = [
  'AnimatedContainer',
  'AnimatedOpacity',
  'AnimatedAlign',
  'AnimatedPadding',
  'AnimatedPositioned',
  'AnimatedPositionedDirectional',
  'AnimatedSize',
  'AnimatedRotation',
  'AnimatedScale',
  'AnimatedSlide',
  'AnimatedFractionallySizedBox',
  'AnimatedDefaultTextStyle',
  'AnimatedPhysicalModel',
  'AnimatedSwitcher',
  'AnimatedCrossFade',
  'TweenAnimationBuilder',
];

const _timedCalls = [
  'animateTo',
  'animateToPage',
  'ensureVisible',
  'nextPage',
  'previousPage',
];

/// What a time expression or a file may hold to count as reading the setting.
final _reads = RegExp(
  r'respectingMotion|getDuration|getReducedDuration|[dD]isableAnimations|'
  r'isReducedMotion|shouldAnimate',
);

/// path -> reason it may hold something the rules would flag.
const _listed = <String, String>{
  'lib/widgets/common/hoverable_card.dart':
      'the time is a variable taken from getReducedDuration',
  'lib/widgets/common/icons/butlery_expansion_chevron.dart':
      'the time is a variable that is Duration.zero when reduced',
  'lib/widgets/common/press_fill.dart':
      'the scale stays at 1 when reduced, so the time moves nothing',
  'lib/widgets/common/surfaces/butlery_disc.dart':
      'a shared surface: the caller passes a time through respectingMotion',
  'lib/widgets/common/surfaces/butlery_outlined_box.dart':
      'a shared surface: the caller passes a time through respectingMotion',
  'lib/widgets/image/recipe_image_widget.dart':
      'the branch jumps with jumpToPage when reduced, animateToPage is the '
      'other branch',
  'lib/widgets/recipe/recipe_waiting_row_host.dart':
      'the time is a variable taken from respectingMotion',
};

String _code(String path) => File(path)
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

/// The arguments of the call whose `(` is at [open], with everything nested
/// in brackets blanked, so a time further down a child does not count. The
/// name of a nested call stays, its argument list goes.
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

/// The text of the named top-level argument, up to the next top-level comma.
String? _argument(String args, String name) {
  final m = RegExp('\\b$name\\s*:([^,]*)').firstMatch(args);
  return m?.group(1);
}

List<String> timeNotThroughSetting(String path, String code) {
  final found = <String>[];
  final widgets = RegExp(
    '\\b(${_declarative.join('|')})\\b(?:<[^>(]*>)?\\s*\\(',
  );
  for (final m in widgets.allMatches(code)) {
    final time = _argument(_topLevelArgs(code, m.end - 1), 'duration');
    if (time == null || !_reads.hasMatch(time)) {
      found.add('$path ${m.group(1)} duration');
    }
  }
  final calls = RegExp('\\.(${_timedCalls.join('|')})\\(');
  for (final m in calls.allMatches(code)) {
    final args = _topLevelArgs(code, m.end - 1);
    if (args.trim().isEmpty) continue;
    final time = _argument(args, 'duration');
    // ensureVisible with no duration jumps at once.
    if (time == null && m.group(1) == 'ensureVisible') continue;
    if (time == null || !_reads.hasMatch(time)) {
      found.add('$path ${m.group(1)} duration');
    }
  }
  return found;
}

List<String> controllerWithoutSetting(String path, String code) {
  if (!RegExp(r'\bAnimationController\(').hasMatch(code)) return const [];
  return _reads.hasMatch(code) ? const [] : ['$path AnimationController'];
}

void main() {
  test('every animated time passes through the reduced-motion setting', () {
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      final code = _code(path);
      found
        ..addAll(timeNotThroughSetting(path, code))
        ..addAll(controllerWithoutSetting(path, code));
    }
    final unlisted = found
        .where((h) => !_listed.keys.any((p) => h.startsWith('$p ')))
        .toList();
    expect(unlisted, isEmpty, reason: 'use .respectingMotion(context)');
  });

  test('every listed file still holds what it is listed for', () {
    for (final path in _listed.keys) {
      final code = _code(path);
      expect(
        [
          ...timeNotThroughSetting(path, code),
          ...controllerWithoutSetting(path, code),
        ],
        isNotEmpty,
        reason: '$path no longer needs its entry',
      );
    }
  });

  test('the scans see what they are meant to catch', () {
    expect(
      timeNotThroughSetting('x', 'AnimatedOpacity(duration: d, child: a)'),
      ['x AnimatedOpacity duration'],
    );
    expect(
      timeNotThroughSetting(
        'x',
        'AnimatedOpacity(duration: AppMotion.micro.respectingMotion(c), '
            'child: a)',
      ),
      isEmpty,
    );
    // A setting read in a child is not the widget's own.
    expect(
      timeNotThroughSetting(
        'x',
        'AnimatedSize(duration: d, child: AnimatedOpacity('
            'duration: x.respectingMotion(c)))',
      ),
      ['x AnimatedSize duration'],
    );
    expect(
      timeNotThroughSetting(
        'x',
        'TweenAnimationBuilder<double>(duration: d.respectingMotion(c), '
            'builder: b)',
      ),
      isEmpty,
    );
    expect(timeNotThroughSetting('x', 'c.animateTo(1, duration: d)'), [
      'x animateTo duration',
    ]);
    expect(
      timeNotThroughSetting(
        'x',
        'c.animateTo(1, duration: getDuration(c, d), curve: k)',
      ),
      isEmpty,
    );
    expect(
      timeNotThroughSetting(
        'x',
        'Scrollable.ensureVisible(t, duration: '
            'MediaQuery.disableAnimationsOf(c) ? Duration.zero : d)',
      ),
      isEmpty,
    );
    expect(timeNotThroughSetting('x', 'p.ensureVisible(box)'), isEmpty);
    expect(
      timeNotThroughSetting('x', 'AnimatedBuilder(animation: a)'),
      isEmpty,
    );

    expect(controllerWithoutSetting('x', 'AnimationController(vsync: v)'), [
      'x AnimationController',
    ]);
    expect(
      controllerWithoutSetting(
        'x',
        'AnimationController(vsync: v); if (isReducedMotion(c)) stop();',
      ),
      isEmpty,
    );
  });
}
