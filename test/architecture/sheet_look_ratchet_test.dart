/// Design drift in sheets, dialogs and edges (docs/loften/utseende.md).
///
/// What exists today is frozen per file in sheet_look_ratchet_frozen.json.
/// A count may fall and a file may disappear without touching that file, so
/// parallel branches never have to edit it for each other. Only a new file or
/// a higher count fails.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/design_migration_census.dart';
import '../../tools/design_variants.dart';

const _frozenPath = 'test/architecture/sheet_look_ratchet_frozen.json';
const _goldenDir = 'test/views/golden_linux/goldens';
const _common = 'lib/widgets/common/';

/// The files that declare the two openers.
const _openerHomes = {
  'lib/widgets/common/sheets/butlery_sheet.dart',
  'lib/widgets/common/dialogs/butlery_dialog.dart',
};

/// [source] without comments and with the text of every string blanked, so
/// words and brackets inside them are never counted.
String codeOnly(String source) {
  final code = stripComments(source);
  final out = StringBuffer();
  String? quote;
  var raw = false;
  // Open `${` interpolations: the string they sit in, and their brace depth.
  final stack = <(String, int)>[];
  var depth = 0;
  for (var i = 0; i < code.length; i++) {
    final c = code[i];
    if (quote == null) {
      if (c == "'" || c == '"') {
        quote = code.startsWith(c * 3, i) ? c * 3 : c;
        raw = i > 0 && code[i - 1] == 'r';
        out.write(quote);
        i += quote.length - 1;
        continue;
      }
      if (c == '{') depth++;
      if (c == '}') {
        if (depth == 0 && stack.isNotEmpty) {
          (quote, depth) = stack.removeLast();
          raw = false;
          out.write(' ');
          continue;
        }
        depth--;
      }
      out.write(c);
    } else if (!raw && c == r'\') {
      out.write('  ');
      i++;
    } else if (!raw && code.startsWith(r'${', i)) {
      stack.add((quote, depth));
      quote = null;
      depth = 0;
      out.write('  ');
      i++;
    } else if (code.startsWith(quote, i)) {
      out.write(quote);
      i += quote.length - 1;
      quote = null;
    } else {
      out.write(c == '\n' ? '\n' : ' ');
    }
  }
  return out.toString();
}

/// Every lib file, as [codeOnly], read once.
Map<String, String> readLib(CensusSource src) => {
  for (final p in src.libDartFiles()) p: codeOnly(src.read(p)!),
};

Map<String, int> _perFile(
  Map<String, String> lib,
  int Function(String path, String code) count,
) => {
  for (final e in lib.entries)
    if (count(e.key, e.value) case final n when n > 0) e.key: n,
};

// Guard 1: edges drawn by hand.
Map<String, int> handDrawnEdges(Map<String, String> lib) =>
    _perFile(lib, (path, code) {
      if (path.startsWith('lib/theme/') || path.startsWith(_common)) return 0;
      return callArguments(code, 'Border.all').length +
          callArguments(code, 'ButleryOutlinedBox').where((args) {
            final colour = namedArgument(args, 'borderColor');
            return colour != null && colour != 'null';
          }).length;
    });

// Guard 2: rows straight on the paper of a sheet or dialog.
final _sheetOrDialogClass = RegExp(r'\bclass\s+\w+(?:Sheet|Dialog)\b');
final _sheetClass = RegExp(r'\bclass\s+\w+Sheet\b');
final _opensSheet = RegExp(r'\bshowButlerySheet\b');
final _opensEither = RegExp(r'\bshowButlery(?:Sheet|Dialog)\b');
final _rowCall = RegExp(
  r'(?<![\w.$])(?:ButleryListRow(?:\.\w+)?|CheckRow|ButleryRadioRow|'
  r'PersonCheckRow|ButleryItemRow|HairlineTile|ButleryDisclosureRow)'
  r'\s*(?:<[^()]*?>)?\s*\(',
);
bool isSheetOrDialogBody(String code) =>
    _sheetOrDialogClass.hasMatch(code) || _opensEither.hasMatch(code);

/// Calls that put the rows written inside them on a white card.
const _cardCalls = [
  'ButlerySheetCard',
  'ButlerySheetListCard',
  'ButleryCardSurface',
  'TitledListSheet',
  'showButleryListSheet',
  'showButleryMenuSheet',
];

/// [code] without what stands inside a white card.
String _offCard(String code) {
  final carded = [
    for (final name in _cardCalls) ...callArguments(code, name),
    ...callArguments(
      code,
      'ButleryRowGroup',
    ).where((a) => namedArgument(a, 'onCard') == 'true'),
    for (final name in ['ButleryListSection', 'ButleryListSection.counted'])
      ...callArguments(
        code,
        name,
      ).where((a) => namedArgument(a, 'card') != 'false'),
  ]..sort((a, b) => b.length.compareTo(a.length));
  var out = code;
  for (final args in carded) {
    if (args.isNotEmpty) out = out.replaceFirst(args, '');
  }
  return out;
}

/// A row built in a helper and handed to a card counts too: the text cannot
/// show where it lands, so it is frozen rather than let through.
Map<String, int> rowsOnPaper(Map<String, String> lib) => _perFile(
  lib,
  (path, code) => isSheetOrDialogBody(code)
      ? _rowCall.allMatches(_offCard(code)).length
      : 0,
);

Map<String, int> cardsTurnedOff(Map<String, String> lib) => _perFile(
  lib,
  (path, code) => path.startsWith(_common)
      ? 0
      : RegExp(r'\bonCard\s*:\s*false\b').allMatches(code).length,
);

// Guard 3: a centred title in a sheet.
final _titleRole = RegExp(
  r'\b(?:title|headline)(?:Large|Medium|Small)(?:Bold)?\b',
);

/// The `Text(...)` arguments [widget] comes down to through single-child
/// wrappers, or null.
String? _onlyText(String? widget) {
  if (widget == null) return null;
  final m = RegExp(
    r'^(?:const )?(Text|Padding|Semantics)\(',
  ).firstMatch(widget);
  if (m == null) return null;
  final args = callArguments(widget, m[1]!).firstOrNull;
  if (args == null || m[1] == 'Text') return args;
  return _onlyText(namedArgument(args, 'child'));
}

Map<String, int> centredSheetTitles(Map<String, String> lib) =>
    _perFile(lib, (path, code) {
      // A view that opens a sheet is a page, so its own titles are left alone.
      if (!_sheetClass.hasMatch(code) &&
          (!_opensSheet.hasMatch(code) || path.endsWith('_view.dart'))) {
        return 0;
      }
      bool isTitle(String args) =>
          _titleRole.hasMatch(namedArgument(args, 'style') ?? '');
      bool aligned(String args) =>
          namedArgument(args, 'textAlign') == 'TextAlign.center';
      final byAlign = callArguments(
        code,
        'Text',
      ).where((a) => isTitle(a) && aligned(a)).length;
      final byCenter = callArguments(code, 'Center')
          .map((a) => _onlyText(namedArgument(a, 'child')))
          .nonNulls
          .where((a) => isTitle(a) && !aligned(a))
          .length;
      return byAlign + byCenter;
    });

// Guard 4: every sheet or dialog a file opens has a picture.
Map<String, int> openerCalls(Map<String, String> lib) => _perFile(
  lib,
  (path, code) => _openerHomes.contains(path)
      ? 0
      : callArguments(code, 'showButlerySheet').length +
            callArguments(code, 'showButleryDialog').length,
);

/// Files with more openers than pictures and frozen allowance together, and
/// mapped pictures whose golden is not there in both modes.
List<String> unpictured(
  Map<String, int> calls,
  Map<String, int> noPictureYet,
  Map<String, List<String>> pictures,
  bool Function(String path) exists,
) {
  final out = <String>[];
  for (final f in calls.keys.toList()..sort()) {
    final names = pictures[f] ?? const <String>[];
    final bare = calls[f]! - names.length;
    final allowed = noPictureYet[f] ?? 0;
    if (bare > allowed) {
      out.add('$f: $bare without a picture (frozen $allowed)');
    }
    for (final name in names) {
      for (final mode in ['light', 'dark']) {
        final png = '$_goldenDir/${name}_$mode.png';
        if (!exists(png)) out.add('$f: $png is missing');
      }
    }
  }
  return out;
}

// Guard 5: a card drawn as an outline on paper.
const _outlinedBoxCalls = [
  'ButleryOutlinedBox',
  'ButleryOutlinedBox.decoration',
  'ButleryAnimatedOutlinedBox',
];
const _outlinedBoxHome =
    'lib/widgets/common/surfaces/butlery_outlined_box.dart';

/// Boxes with the pale edge and the card's corner, in shared widgets too.
Map<String, int> outlineCards(Map<String, String> lib) => _perFile(lib, (
  path,
  code,
) {
  if (path.startsWith('lib/theme/') || path == _outlinedBoxHome) return 0;
  bool pale(String? v) => v != null && v.contains('outlineVariant');
  bool cardCorner(String? v) => v == null || v.contains('radiusCard');
  return [
            for (final name in _outlinedBoxCalls) ...callArguments(code, name),
          ]
          .where(
            (a) =>
                pale(namedArgument(a, 'borderColor')) &&
                cardCorner(namedArgument(a, 'radius')) &&
                cardCorner(namedArgument(a, 'borderRadius')),
          )
          .length +
      callArguments(code, 'BoxDecoration').where((a) {
        final corner = namedArgument(a, 'borderRadius');
        return pale(namedArgument(a, 'border')) &&
            corner != null &&
            corner.contains('radiusCard');
      }).length;
});

/// The files of [now] that are new or count higher than in [frozen].
List<String> risen(Map<String, int> now, Map<String, int> frozen) => [
  for (final f in now.keys.toList()..sort())
    if (now[f]! > (frozen[f] ?? 0)) '$f: ${now[f]} (frozen ${frozen[f] ?? 0})',
];

void main() {
  final lib = readLib(CensusSource('.'));
  test('the scan reads lib', () => expect(lib.length, greaterThan(1000)));
  final frozen =
      jsonDecode(File(_frozenPath).readAsStringSync()) as Map<String, dynamic>;
  Map<String, int> counts(String key) =>
      (frozen[key] as Map<String, dynamic>).cast<String, int>();

  void holds(List<String> offenders, String rule) => expect(
    offenders,
    isEmpty,
    reason: '$rule\n${offenders.join('\n')}',
  );

  test('no new hand-drawn edge (U-06, U-13, U-25)', () {
    holds(
      risen(handDrawnEdges(lib), counts('handDrawnEdges')),
      'New hand-drawn edge (Border.all or ButleryOutlinedBox borderColor). '
      'What lies on paper is white with a soft shadow and no edge: use '
      'ButleryCardSurface, ButlerySheetCard or ButleryListSection. See '
      'docs/loften/utseende.md rows U-06, U-13, U-25.',
    );
  });

  test('no new outline card (U-06)', () {
    holds(
      risen(outlineCards(lib), counts('outlineCards')),
      'A new card drawn as a pale outline with the card corner. A card on '
      'paper is white with a soft shadow and no edge: use ButleryCardSurface '
      '(common/surfaces/butlery_card_surface.dart). See '
      'docs/loften/utseende.md row U-06.',
    );
  });

  test('no new row straight on the paper of a sheet or dialog (U-13)', () {
    holds(
      risen(rowsOnPaper(lib), counts('rowsOnPaper')),
      'Rows straight on the paper of a sheet or dialog. Put them in '
      'ButlerySheetCard or ButlerySheetListCard, written where the row is. If '
      'a helper hands the row to a card, raise the file in $_frozenPath and '
      'say so in the PR. See '
      'docs/loften/utseende.md row U-13.',
    );
  });

  test('no row group turns its white card off (U-13)', () {
    holds(
      risen(cardsTurnedOff(lib), const {}),
      'onCard: false takes the white card away. Use ButlerySheetCard or '
      'ButleryListSection. See docs/loften/utseende.md row U-13.',
    );
  });

  test('no new centred title in a sheet (U-13)', () {
    holds(
      risen(centredSheetTitles(lib), counts('centredSheetTitles')),
      'Centred title in a sheet. The title stands to the left: use '
      'ButlerySheetHeader or ButlerySheetFrame. See '
      'docs/loften/utseende.md row U-13.',
    );
  });

  test('every new sheet or dialog has a picture (U-02)', () {
    holds(
      unpictured(
        openerCalls(lib),
        counts('noPictureYet'),
        {
          for (final e in (frozen['pictures'] as Map<String, dynamic>).entries)
            e.key: (e.value as List).cast<String>(),
        },
        (path) => File(path).existsSync(),
      ),
      'A sheet or dialog without a golden. Add a light and dark golden '
      '(test/views/golden_linux/README.md) and list its name, one for each '
      'opener call, under the file in "pictures" in $_frozenPath, or open it '
      'through a shared confirm helper. See docs/loften/utseende.md row U-02.',
    );
  });

  group('probes', () {
    const path = 'lib/views/probe.dart';
    Map<String, String> probe(String source, [String at = path]) => readLib(
      _OnlyFile(at, source),
    );

    test('a hand-drawn edge counts; no edge, comments and strings do not', () {
      expect(
        handDrawnEdges(
          probe(
            'final a = Border.all(color: c);\n'
            'final b = ButleryOutlinedBox(borderColor: cs.outline);',
          ),
        ),
        {path: 2},
      );
      expect(
        handDrawnEdges(
          probe(
            '// Border.all()\n'
            "const s = 'Border.all( \${x('y')} Border.all(';\n"
            'final b = ButleryOutlinedBox(borderColor: null);\n'
            'final c = ButleryOutlinedBox(color: cs.surface);',
          ),
        ),
        isEmpty,
      );
      expect(
        handDrawnEdges(probe('final a = Border.all();', '${_common}x.dart')),
        isEmpty,
      );
    });

    test('an outline card counts, a white card and a chip do not', () {
      expect(
        outlineCards(
          probe(
            'final a = ButleryOutlinedBox(borderColor: cs.outlineVariant);\n'
                'final b = BoxDecoration(border: Border.all(color: '
                'cs.outlineVariant), borderRadius: BorderRadius.circular('
                'AppDimensions.radiusCard));',
            '${_common}x.dart',
          ),
        ),
        {'${_common}x.dart': 2},
      );
      expect(
        outlineCards(
          probe(
            'final a = ButleryCardSurface(child: c);\n'
            'final b = ButleryOutlinedBox(borderColor: cs.outlineVariant, '
            'radius: AppDimensions.radiusControl);\n'
            'final c = BoxDecoration(border: Border.all(color: '
            'cs.outlineVariant));',
          ),
        ),
        isEmpty,
      );
    });

    test('a bare row beside a card counts', () {
      const code =
          'class ProbeSheet { build() => [ButlerySheetCard(rows: '
          '[CheckRow()]), CheckRow()]; }';
      expect(rowsOnPaper(probe(code)), {path: 1});
    });

    test('a bare row in a sheet counts, one on a card does not', () {
      const bare = 'class ProbeSheet { build() => CheckRow(); }';
      expect(rowsOnPaper(probe(bare)), {path: 1});
      expect(
        rowsOnPaper(
          probe('f() => showButleryDialog(x: ButleryListRow.check());'),
        ),
        {path: 1},
      );
      expect(
        rowsOnPaper(
          probe(
            'class ProbeSheet { build() => '
            'ButlerySheetCard(rows: [CheckRow()]); }',
          ),
        ),
        isEmpty,
      );
      expect(
        rowsOnPaper(probe('class ProbeView { build() => CheckRow(); }')),
        isEmpty,
      );
      expect(
        rowsOnPaper(
          probe(
            'f() => showButlerySheet(x: showButleryListSheet(y: '
            'ButleryListRow()));',
          ),
        ),
        isEmpty,
      );
      expect(
        cardsTurnedOff(probe('f() => ButleryRowGroup(onCard: false);')),
        {path: 1},
      );
      expect(
        cardsTurnedOff(probe('f() => ButleryRowGroup(onCard: true);')),
        isEmpty,
      );
    });

    test('a centred title counts, a left one and body text do not', () {
      expect(
        centredSheetTitles(
          probe(
            'class ProbeSheet { build() => [ '
            'Text(t, style: AppTextStyles.titleLarge, '
            'textAlign: TextAlign.center), '
            'Center(child: Padding(child: '
            'Text(t, style: text.headlineSmall))) ]; }',
          ),
        ),
        {path: 2},
      );
      expect(
        centredSheetTitles(
          probe(
            'class ProbeSheet { build() => [ '
            'Text(t, style: AppTextStyles.titleLarge), '
            'Text(t, style: AppTextStyles.bodyMedium, '
            'textAlign: TextAlign.center) ]; }',
          ),
        ),
        isEmpty,
      );
    });

    test('each opener needs its own golden in both modes', () {
      final calls = openerCalls(
        probe(
          'f() => showButlerySheet<List<String>>(context: c);\n'
          'g() => showButleryDialog(context: c);',
        ),
      );
      expect(calls, {path: 2});
      bool all(String _) => true;
      expect(unpictured(calls, {}, {}, all), hasLength(1));
      expect(unpictured(calls, {path: 2}, {}, all), isEmpty);
      // A second opener in a file frozen at one.
      expect(unpictured(calls, {path: 1}, {}, all), hasLength(1));
      expect(
        unpictured(
          calls,
          {path: 1},
          {
            path: ['x'],
          },
          all,
        ),
        isEmpty,
      );
      expect(
        unpictured(
          calls,
          {},
          {
            path: ['x', 'y'],
          },
          (p) => p.endsWith('light.png'),
        ),
        hasLength(2),
      );
    });

    test('a lower count and a removed file pass', () {
      expect(risen({'a': 1}, {'a': 3, 'gone': 2}), isEmpty);
      expect(risen({'a': 4, 'new': 1}, {'a': 3}), hasLength(2));
      expect(
        unpictured(
          {},
          {'gone': 1},
          {
            'gone2': ['x'],
          },
          (_) => false,
        ),
        isEmpty,
      );
    });
  });
}

/// A tree that holds one file.
class _OnlyFile extends CensusSource {
  _OnlyFile(this.path, String source) : super('.', overrides: {path: source});

  final String path;

  @override
  List<String> libDartFiles() => [path];
}
