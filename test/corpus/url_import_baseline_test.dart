// claude:large-file-ok — one measuring script; scorer and report stay together.
/// Baseline measurement of URL import on saved pages (BUT-2484 part 0).
///
/// A script shaped as a test, not a CI test: it measures and asserts nothing
/// about the scores. The pages and the answer key are third-party text and
/// live outside the repo.
///
///     `IMPORT_BASELINE_DIR=/path/to/dir flutter test test/corpus/url_import_baseline_test.dart`
///
/// `<dir>` holds `facit/{pages/*.html,fetch1.json,fetch2.json,facit-ny.json}`.
/// The other half of the answer key is read from
/// `<dir>/../helhetstest/omgang-1/{facit,recipes}.json`. The run writes
/// `resultat-lankar.tsv` and `resultat-lankar.md` into `<dir>`, appending
/// `resultat-lankar-noter.md` (hand-written remarks) to the latter.
///
/// What runs: the real `UrlImportStrategy` with the real parser service and
/// ingredient strategy, then `MissingPartSeeder.fromImport` as `ImportManager`
/// does. No network, no AI, no headless browser.
///
/// It also prints (BUT-2484 part 5) how many rows the parser's own confidence
/// would mark and how many wrong rows it would catch, on these pages and on
/// `test/golden/crf_ingredients.json`. The NER model is not loaded here.
@Tags(['corpus-tools'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/site_config_repository.dart';
import 'package:butlery/services/import/missing_part_seeder.dart';
import 'package:butlery/services/import/parsers/unread_line_detector.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/parsing/cache/local_recipe_cache.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';

const _envDir = 'IMPORT_BASELINE_DIR';
const _nonSwedish = {'ht1-29', 'ht1-30'};

/// A cold cache: every page is parsed, as on a first import.
class _ColdCache extends Fake implements LocalRecipeCache {
  @override
  Future<void> init() async {}

  @override
  Future<ParsedRecipe?> get({
    required String? urlHash,
    required String contentHash,
    required ImportSource source,
  }) async => null;

  @override
  Future<void> set({
    required String? urlHash,
    required String contentHash,
    required ImportSource source,
    required ParsedRecipe recipe,
  }) async {}
}

void main() {
  final dir = Platform.environment[_envDir];

  test(
    'URL import baseline over saved pages',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final facitDir = '$dir/facit';
      final htDir = '$dir/../helhetstest/omgang-1';

      final urls = <String, String>{
        for (final f in ['fetch1.json', 'fetch2.json'])
          for (final e in _json('$facitDir/$f') as List)
            (e as Map)['id'] as String: e['url'] as String,
      };
      final facit = <String, dynamic>{
        ..._json('$htDir/facit.json') as Map<String, dynamic>,
        ..._json('$facitDir/facit-ny.json') as Map<String, dynamic>,
      };
      final meta = {
        for (final r
            in (_json('$htDir/recipes.json') as Map)['recipes'] as List)
          (r as Map)['id'] as String: r,
      };

      final ids = [
        for (final f in Directory('$facitDir/pages').listSync())
          f.uri.pathSegments.last.replaceAll('.html', ''),
      ]..sort();

      final ingredientStrategy = IngredientParsingStrategy();
      final parsedCache = ParsedRecipeCache();
      final parser = RecipeParserService(
        getCurrentUserId: () => 'baseline',
        siteConfigRepository: SiteConfigRepository(
          firestore: FakeFirebaseFirestore(),
        ),
        ingredientStrategy: ingredientStrategy,
        cache: _ColdCache(),
      );
      await parser.init();

      Future<
        ({Recipe? recipe, Map<String, dynamic> meta, String error, int ms})
      >
      run(String id) async {
        final bytes = File('$facitDir/pages/$id.html').readAsBytesSync();
        final strategy = UrlImportStrategy(
          httpClient: MockClient(
            (req) async => http.Response.bytes(
              bytes,
              200,
              headers: {'content-type': 'text/html'},
            ),
          ),
          dnsLookup: (host) async => [InternetAddress('8.8.8.8')],
          recipeParser: () => parser,
          parsedRecipeCache: () => parsedCache,
          ingredientStrategy: () => ingredientStrategy,
        );
        final watch = Stopwatch()..start();
        final result = await strategy.import(
          urls[id]!,
          options: const {
            'skipLlm': true,
            UrlImportStrategy.plainHttpOnlyOption: true,
          },
        );
        watch.stop();
        var recipe = result.recipe;
        var error = '';
        if (result.needsAssistance) {
          error = 'needsAssistance';
        } else if (recipe == null) {
          error = result.errorCode?.name ?? 'unknown';
        } else if (recipe.core.ingredients.isEmpty &&
            recipe.core.instructions.isEmpty) {
          // ImportManager turns a title-only result into a failure.
          error = 'noRecipeContent(title only)';
          recipe = null;
        } else {
          recipe = MissingPartSeeder.fromImport(recipe);
        }
        return (
          recipe: recipe,
          meta: result.metadata ?? <String, dynamic>{},
          error: error,
          ms: watch.elapsedMilliseconds,
        );
      }

      // Loads the CRF weights and warms the parsers, so the first timed page
      // does not carry it.
      await run(ids.first);
      expect(
        ingredientStrategy.hasCrf,
        isTrue,
        reason: 'without the CRF weights this measures the regex fallback',
      );

      final rows = <_Row>[];
      final marks = <_Mark>[];
      var droppedRows = 0;
      for (final id in ids) {
        final key = facit[id] as Map<String, dynamic>?;
        if (_nonSwedish.contains(id) ||
            (meta[id] != null && meta[id]!['lang'] != 'sv')) {
          continue;
        }
        if (key == null) continue;
        final out = await run(id);
        final row = _Row(id, urls[id]!)
          ..ms = out.ms
          ..error = out.error
          ..quality = out.meta['overallQuality'] as double?
          ..method = '${out.meta['extraction_method'] ?? '-'}'
          ..tier = '${out.meta['successfulTier'] ?? '-'}'
          ..errorCase =
              key['not_recipe'] == true ||
              key['unreadable'] == true ||
              meta[id]?['readable'] == false
          ..kind = key['not_recipe'] == true ? 'inget recept' : 'oläsbar sida'
          ..got = out.recipe?.title ?? ''
          ..app = out.recipe == null
              ? ''
              : jsonEncode({
                  'title': out.recipe!.title,
                  'ingredients': out.recipe!.core.ingredients,
                  'structured': [
                    for (final i
                        in out.recipe!.core.structuredIngredients ?? const [])
                      [i.amount, i.unit, i.name, i.note],
                  ],
                  'steps': out.recipe!.instructions,
                });
        if (!row.errorCase && out.recipe != null) {
          _score(
            row,
            key,
            out.recipe!,
            File('$facitDir/pages/$id.html').readAsBytesSync(),
          );
          droppedRows += row.missingIngredients.length;
          final lines = out.recipe!.core.ingredients;
          final parsed =
              (await ingredientStrategy.parseLines(lines)).value ?? const [];
          expect(parsed.length, lines.length);
          final badText = [...row.extraIngredients];
          final badReading = [...row.extraStructured];
          final readings = _structuredLines(out.recipe!);
          expect(readings.length, lines.length);
          for (var i = 0; i < lines.length; i++) {
            marks.add(
              _Mark(
                parsed[i].confidence,
                unread: UnreadLineDetector.isUnread(lines[i]),
                wrongText: badText.remove(lines[i]),
                wrongReading: badReading.remove(readings[i]),
              ),
            );
          }
        }
        rows.add(row);
      }

      // The parser's golden lines: the friendliest set there is for it.
      final golden = <_Mark>[];
      for (final e
          in _json('test/golden/crf_ingredients.json') as List<dynamic>) {
        final entry = e as Map<String, dynamic>;
        final line = entry['input'] as String;
        final want = entry['expected'] as Map<String, dynamic>;
        final got = await ingredientStrategy.parseLine(line);
        bool differs(Object? expected, String? actual) =>
            '${expected ?? ''}'.toLowerCase() != (actual ?? '').toLowerCase();
        golden.add(
          _Mark(
            got.confidence,
            unread: UnreadLineDetector.isUnread(line),
            wrongText: false,
            wrongReading:
                differs(want['quantity'], got.quantity) ||
                differs(want['unit'], got.unit) ||
                differs(want['name'], got.name),
          ),
        );
      }
      // ignore: avoid_print
      print('MARKS links\n${_markReport(marks, droppedRows)}');
      // ignore: avoid_print
      print('MARKS golden\n${_markReport(golden, 0)}');

      _writeTsv('$dir/resultat-lankar.tsv', rows);
      _writeSummary(dir!, rows);
      File('$dir/resultat-lankar-appen.json').writeAsStringSync(
        jsonEncode({
          for (final r in rows)
            if (r.app.isNotEmpty) r.id: jsonDecode(r.app),
        }),
      );
    },
    skip: dir == null ? 'set $_envDir to run the URL import baseline' : false,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}

Object? _json(String path) => jsonDecode(File(path).readAsStringSync());

class _Row {
  _Row(this.id, this.url);
  final String id;
  final String url;
  String error = '', method = '-', tier = '-', got = '', kind = '', app = '';
  double? quality;
  int ms = 0;
  bool errorCase = false;
  bool title = false, servings = false, ingredients = false, steps = false;
  bool structured = false, invented = false, markup = false;
  String servingsNote = '', stepsRef = '';
  int wantIngredients = 0, gotIngredients = 0;
  double coverage = 0, extra = 0;
  final missingIngredients = <String>[];
  final extraIngredients = <String>[];
  final missingStructured = <String>[];
  final extraStructured = <String>[];
  final missingSteps = <String>[];
  final lostAmounts = <String>[];

  bool get allRight => title && servings && ingredients && steps;

  /// Which of the app's later tiers this page would go on to.
  String get appWouldReach {
    if (method == 'site_specific' || method == 'schema.org') return '';
    if (method == 'enhanced_parser' &&
        (quality ?? 0) >= defaultQualityThreshold) {
      return '';
    }
    if (method == 'html_text_parse') return 'webview';
    return 'webview+AI';
  }
}

// ---- normalisation --------------------------------------------------------

const _fractions = {
  '½': ' 1/2',
  '¼': ' 1/4',
  '¾': ' 3/4',
  '⅓': ' 1/3',
  '⅔': ' 2/3',
  '⅛': ' 1/8',
};

const _units = {
  'matsked': 'msk',
  'matskedar': 'msk',
  'tesked': 'tsk',
  'teskedar': 'tsk',
  'kryddmått': 'krm',
  'deciliter': 'dl',
  'centiliter': 'cl',
  'milliliter': 'ml',
  'liter': 'l',
  'gram': 'g',
  'kilo': 'kg',
  'kilogram': 'kg',
  'styck': 'st',
  'stycken': 'st',
  'förpackning': 'förp',
  'förpackningar': 'förp',
  'paket': 'förp',
  'pkt': 'förp',
  'burkar': 'burk',
  'klyftor': 'klyfta',
  'krukor': 'kruka',
  'påsar': 'påse',
  'nypor': 'nypa',
  'skivor': 'skiva',
  'kvistar': 'kvist',
};

const _unitWords = {
  'msk',
  'tsk',
  'krm',
  'dl',
  'cl',
  'ml',
  'l',
  'g',
  'kg',
  'hg',
  'st',
  'förp',
  'burk',
  'klyfta',
  'kruka',
  'påse',
  'nypa',
  'skiva',
  'kvist',
  'knippe',
  'näve',
  'port',
  'cm',
  'bit',
  'bitar',
  'ask',
  'tub',
};

String _clean(String s) {
  // Composes the decomposed å, ä, ö some pages carry, and drops the accent in
  // é, so two spellings that look alike compare alike.
  var t = s
      .toLowerCase()
      .replaceAll('a\u030a', 'å')
      .replaceAll('a\u0308', 'ä')
      .replaceAll('o\u0308', 'ö')
      .replaceAll('e\u0301', 'e')
      .replaceAll('é', 'e')
      .replaceAll('\u00a0', ' ')
      .replaceAll('\u00ad', '');
  _fractions.forEach((k, v) => t = t.replaceAll(k, v));
  t = t.replaceAll('⁄', '/').replaceAll(RegExp('[–—−]'), '-');
  // 1 1/2 -> 1.5, 1/2 -> 0.5, 1,5 -> 1.5
  t = t.replaceAllMapped(
    RegExp(r'(\d+)\s+(\d+)/([1-9]\d*)'),
    (m) => _num(int.parse(m[1]!) + int.parse(m[2]!) / int.parse(m[3]!)),
  );
  t = t.replaceAllMapped(
    RegExp(r'(\d+)/([1-9]\d*)'),
    (m) => _num(int.parse(m[1]!) / int.parse(m[2]!)),
  );
  t = t.replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}');
  t = t.replaceAll(RegExp(r'(?<=\d)\s*-\s*(?=\d)'), '-');
  t = t.replaceAllMapped(
    RegExp(r'(\d)(?=(dl|g|kg|msk|tsk|krm|cl|ml|st|cm)\b)'),
    (m) => '${m[1]} ',
  );
  t = t.replaceAll(RegExp(r'[^a-z0-9åäöéèüæø.\- ]'), ' ');
  t = t.replaceAll(RegExp(r'(?<!\d)\.|\.(?!\d)'), ' ');
  t = t.replaceAll(RegExp(r'(?<!\d)-|-(?!\d)'), ' ');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _num(double v) {
  final s = v.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

List<String> _tokens(String s) => [
  for (final w in _clean(s).split(' '))
    if (w.isNotEmpty) _units[w] ?? w,
];

bool _same(String a, String b) {
  if (a == b) return true;
  final shortest = a.length < b.length ? a : b;
  final longest = a.length < b.length ? b : a;
  // Swedish inflection: lök/lökar, tomat/tomater.
  return shortest.length >= 3 &&
      longest.startsWith(shortest) &&
      longest.length - shortest.length <= 3 &&
      !RegExp(r'\d').hasMatch(shortest);
}

({String amount, String unit, List<String> name}) _split(String line) {
  // "rivet skal av ½ apelsin" and "½ apelsin, rivet skal av" say the same.
  final ofAmount = RegExp(
    r'^((?:(?:fint)?rivet |finrivet )?(?:skal(?:et)?|saft(?:en)?) av) (\S+) ',
  ).firstMatch('${_clean(line)} ');
  final t = _tokens(
    ofAmount == null
        ? line
        : '${ofAmount[2]} ${'${_clean(line)} '.substring(ofAmount.end)} '
              '${ofAmount[1]}',
  );
  var amount = '';
  var unit = '';
  final at = t.indexWhere(
    (w) => RegExp(r'^\d+(\.\d+)?(-\d+(\.\d+)?)?$').hasMatch(w),
  );
  // Only a leading amount counts ("ca 2 dl ...").
  if (at == 0 || (at == 1 && (t[0] == 'ca' || t[0] == 'c'))) {
    amount = t.removeAt(at);
    if (at < t.length && _unitWords.contains(t[at])) unit = t.removeAt(at);
  } else if (t.isNotEmpty && _unitWords.contains(t.first)) {
    unit = t.removeAt(0);
  }
  if (unit == 'st') unit = '';
  t.remove('ca');
  return (amount: amount, unit: unit, name: t);
}

/// How many words of [want] are not found in [have].
List<String> _lost(List<String> want, List<String> have) {
  final pool = [...have];
  final lost = <String>[];
  for (final w in want) {
    var i = pool.indexOf(w);
    if (i < 0) i = pool.indexWhere((h) => _same(w, h));
    if (i < 0) {
      lost.add(w);
    } else {
      pool.removeAt(i);
    }
  }
  return lost;
}

String _facitLine(Map<String, dynamic> i) => [i['amount'], i['unit'], i['name']]
    .whereType<String>()
    .join(' ')
    // The labeler's own remark is not part of the row.
    .replaceAll(RegExp(r'\s*\((?:sic|står)\b[^)]*\)'), '');

/// Facit rows no candidate answers, and candidates left over. Exact word
/// matches are taken first, so a short row does not take a longer row's line.
({List<String> missing, List<String> extra}) _match(
  List<String> want,
  List<String> have,
) {
  final free = [for (var i = 0; i < have.length; i++) i];
  final missing = <int>[for (var i = 0; i < want.length; i++) i];
  for (final strict in [true, false]) {
    for (final w in [...missing]) {
      final a = _split(want[w]);
      int? best;
      var bestExtra = 1 << 20;
      for (final h in free) {
        final b = _split(have[h]);
        if (a.amount != b.amount || a.unit != b.unit) continue;
        if (_lost(a.name, b.name).isNotEmpty) continue;
        final surplus = b.name.length - a.name.length;
        if (strict && surplus != 0) continue;
        // More than a preparation phrase on top means rows ran together.
        if (surplus > 8) continue;
        if (surplus < bestExtra) {
          best = h;
          bestExtra = surplus;
        }
      }
      if (best != null) {
        free.remove(best);
        missing.remove(w);
      }
    }
  }
  return (
    missing: [for (final i in missing) want[i]],
    extra: [for (final i in free) have[i]],
  );
}

/// The page's own JSON-LD steps, read here and not by the app.
List<String> _jsonLdSteps(String html) {
  final out = <String>[];
  void steps(Object? n) {
    if (n is String) {
      out.add(html_parser.parseFragment(n).text ?? n);
    } else if (n is List) {
      n.forEach(steps);
    } else if (n is Map) {
      steps(n['itemListElement'] ?? n['text']);
    }
  }

  void walk(Object? n) {
    if (n is List) {
      n.forEach(walk);
    } else if (n is Map) {
      if ('${n['@type']}'.contains('Recipe')) steps(n['recipeInstructions']);
      walk(n['@graph']);
    }
  }

  for (final s in html_parser.parse(html).querySelectorAll('script')) {
    if (s.attributes['type'] != 'application/ld+json') continue;
    try {
      walk(jsonDecode(s.text));
    } on FormatException {
      continue;
    }
  }
  return out;
}

/// Share of the facit's three-word runs found word for word on the page.
double _verbatim(List<String> steps, String html) {
  final page =
      ' ${_tokens(html_parser.parse(html).body?.text ?? '').join(' ')} '
      '${_tokens(_jsonLdSteps(html).join(' ')).join(' ')} ';
  var runs = 0, found = 0;
  for (final s in steps) {
    final t = _tokens(s);
    for (var i = 0; i + 3 <= t.length; i++) {
      runs++;
      if (page.contains(' ${t.sublist(i, i + 3).join(' ')} ')) found++;
    }
  }
  return runs == 0 ? 0 : found / runs;
}

void _score(
  _Row row,
  Map<String, dynamic> key,
  Recipe recipe,
  List<int> bytes,
) {
  final html = utf8.decode(bytes, allowMalformed: true);
  row.title =
      _tokens('${key['title']}').join(' ') == _tokens(recipe.title).join(' ');

  final want = key['servings'] as int?;
  final got = recipe.portions;
  row.servings = want == got;
  row.invented = want == null && got != null;
  if (!row.servings) row.servingsNote = 'facit $want, appen $got';

  final wanted = [
    for (final i in key['ingredients'] as List)
      _facitLine(i as Map<String, dynamic>),
  ];
  final lines = recipe.core.ingredients;
  row
    ..wantIngredients = wanted.length
    ..gotIngredients = lines.length;
  final text = _match(wanted, lines);
  row.missingIngredients.addAll(text.missing);
  row.extraIngredients.addAll(text.extra);
  row.ingredients = lines.length == wanted.length && text.missing.isEmpty;

  final structured = _structuredLines(recipe);
  final s = _match(wanted, structured);
  row.missingStructured.addAll(s.missing);
  row.extraStructured.addAll(s.extra);
  row.structured = structured.length == wanted.length && s.missing.isEmpty;

  final amounts = [
    for (final l in structured) '${_split(l).amount}|${_split(l).unit}',
  ];
  for (final w in s.missing) {
    final a = _split(w);
    if (a.amount.isNotEmpty && !amounts.remove('${a.amount}|${a.unit}')) {
      row.lostAmounts.add(w);
    }
  }
  row.markup = [
    recipe.title,
    ...lines,
    ...recipe.instructions,
  ].any((x) => RegExp(r'</?[a-z]+[ />]|&[a-z]+;').hasMatch(x));

  var ref = [for (final s in key['steps'] as List) '$s'];
  row.stepsRef = 'facit';
  if (_verbatim(ref, html) < 0.7) {
    final ld = _jsonLdSteps(html);
    if (ld.isNotEmpty) {
      ref = ld;
      row.stepsRef = 'sidans receptdata (facit omskrivet)';
    } else {
      row.stepsRef = 'facit (omskrivet, ej kontrollerbart)';
    }
  }
  final wantWords = _tokens(ref.join(' '));
  final gotWords = _tokens(recipe.instructions.join(' '));
  row.coverage = 1 - _lost(wantWords, gotWords).length / wantWords.length;
  row.extra = gotWords.isEmpty
      ? 0
      : _lost(gotWords, wantWords).length / gotWords.length;
  row.steps = row.coverage >= 0.9 && row.extra <= 0.15;
  for (final s in ref) {
    final t = _tokens(s);
    if (t.isNotEmpty && _lost(t, gotWords).length / t.length > 0.1) {
      row.missingSteps.add(s);
    }
  }
}

// ---- the reader's own confidence, row by row (BUT-2484 part 5) -------------

List<String> _structuredLines(Recipe recipe) => [
  for (final i in recipe.core.structuredIngredients ?? const [])
    [
      if (i.amount != null) _num(i.amount!.toDouble()),
      if (i.unit != null) i.unit,
      i.name,
      if (i.note != null) i.note,
    ].join(' '),
];

class _Mark {
  _Mark(
    this.confidence, {
    required this.unread,
    required this.wrongText,
    required this.wrongReading,
  });
  final ParseConfidence confidence;
  final bool unread, wrongText, wrongReading;
}

/// Share of rows each rule would mark, and share of the wrong rows it catches.
String _markReport(List<_Mark> marks, int droppedRows) {
  final rules = <String, bool Function(_Mark)>{
    'oläst-detektorn': (m) => m.unread,
    'låg/misslyckad eller oläst': (m) => m.unread || m.confidence.needsReview,
    'allt utom hög, eller oläst': (m) =>
        m.unread || m.confidence != ParseConfidence.high,
  };
  final errors = <String, bool Function(_Mark)>{
    'radtexten fel': (m) => m.wrongText,
    'mängd/enhet/namn fel': (m) => m.wrongReading,
    'något av dem': (m) => m.wrongText || m.wrongReading,
  };
  String pct(int a, int b) =>
      b == 0 ? '-' : '${(100 * a / b).toStringAsFixed(1)} % ($a/$b)';
  final out = StringBuffer(
    'Rader: ${marks.length}. Facitrader utan apprad: $droppedRows.\n',
  );
  for (final level in ParseConfidence.values) {
    final at = marks.where((m) => m.confidence == level).toList();
    out.writeln(
      'Nivå ${level.name}: ${at.length} rader, fel läsning '
      '${pct(at.where((m) => m.wrongReading).length, at.length)}',
    );
  }
  for (final error in errors.entries) {
    final wrong = marks.where(error.value).toList();
    out.writeln('\nFel = ${error.key}: ${pct(wrong.length, marks.length)}');
    for (final rule in rules.entries) {
      out.writeln(
        '  ${rule.key}: märker ${pct(marks.where(rule.value).length, marks.length)}, '
        'fångar ${pct(wrong.where(rule.value).length, wrong.length)}',
      );
    }
  }
  return out.toString();
}

// ---- output ---------------------------------------------------------------

String _cell(Object? v) => '$v'.replaceAll(RegExp(r'[\t\r\n]+'), ' ');

void _writeTsv(String path, List<_Row> rows) {
  String yn(bool b) => b ? 'ja' : 'nej';
  final out = <String>[
    [
      'id',
      'url',
      'fall',
      'helt_ratt',
      'titel',
      'portioner',
      'ingredienser',
      'strukturerade_ingredienser',
      'steg',
      'tier',
      'metod',
      'kvalitet',
      'appen_gar_vidare_till',
      'felkod',
      'tid_ms',
      'ingr_facit',
      'ingr_appen',
      'stegtackning',
      'extra_text',
      'stegfacit',
      'portionsnot',
      'appens_titel',
      'saknade_ingredienser',
      'overblivna_rader',
      'saknade_strukturerade',
      'saknade_steg',
      'mangd_eller_enhet_forlorad',
    ].join('\t'),
  ];
  for (final r in rows) {
    final scored = !r.errorCase && r.error.isEmpty;
    out.add(
      [
        r.id,
        r.url,
        r.errorCase ? r.kind : 'recept',
        r.errorCase ? '' : yn(r.allRight),
        r.errorCase ? '' : yn(r.title),
        r.errorCase ? '' : yn(r.servings),
        r.errorCase ? '' : yn(r.ingredients),
        r.errorCase ? '' : yn(r.structured),
        r.errorCase ? '' : yn(r.steps),
        r.tier,
        r.method,
        r.quality?.toStringAsFixed(2) ?? '',
        r.appWouldReach,
        r.error,
        r.ms,
        scored ? r.wantIngredients : '',
        scored ? r.gotIngredients : '',
        scored ? r.coverage.toStringAsFixed(2) : '',
        scored ? r.extra.toStringAsFixed(2) : '',
        r.stepsRef,
        r.servingsNote,
        r.got,
        r.missingIngredients.join(' | '),
        r.extraIngredients.join(' | '),
        r.missingStructured.join(' | '),
        r.missingSteps.join(' | '),
        r.lostAmounts.join(' | '),
      ].map(_cell).join('\t'),
    );
  }
  File(path).writeAsStringSync('${out.join('\n')}\n');
}

void _writeSummary(String dir, List<_Row> rows) {
  final recipes = rows.where((r) => !r.errorCase).toList();
  final errors = rows.where((r) => r.errorCase).toList();
  String of(bool Function(_Row) test, [List<_Row>? in_]) {
    final set = in_ ?? recipes;
    return '${set.where(test).length} av ${set.length}';
  }

  final times = [for (final r in rows) r.ms]..sort();
  final md = StringBuffer()
    ..writeln('# Länkimport: utgångsläge (BUT-2484 del 0)')
    ..writeln()
    ..writeln('Skapad av `test/corpus/url_import_baseline_test.dart`.')
    ..writeln()
    ..writeln('## Svenska recept (${recipes.length})')
    ..writeln()
    ..writeln('| Mått | Rätt |')
    ..writeln('|---|---|')
    ..writeln('| **Helt rätt** | ${of((r) => r.allRight)} |')
    ..writeln('| Titel | ${of((r) => r.title)} |')
    ..writeln('| Portioner | ${of((r) => r.servings)} |')
    ..writeln('| Ingredienser (radtexten) | ${of((r) => r.ingredients)} |')
    ..writeln(
      '| Ingredienser (mängd, enhet, namn) | ${of((r) => r.structured)} |',
    )
    ..writeln('| Steg | ${of((r) => r.steps)} |')
    ..writeln(
      '| Helt rätt även på mängd, enhet, namn | '
      '${of((r) => r.allRight && r.structured)} |',
    )
    ..writeln()
    ..writeln(
      'Påhittade portioner (facit saknar): '
      '${recipes.where((r) => r.invented).map((r) => r.id).join(', ')}',
    )
    ..writeln()
    ..writeln(
      'Ingrediensrader totalt: ${recipes.fold(0, (a, r) => a + r.wantIngredients)} i facit, '
      '${recipes.fold(0, (a, r) => a + r.missingIngredients.length)} saknas i radtexten, '
      '${recipes.fold(0, (a, r) => a + r.missingStructured.length)} saknas strukturerat, '
      'varav ${recipes.fold(0, (a, r) => a + r.lostAmounts.length)} tappar mängd eller enhet.',
    )
    ..writeln()
    ..writeln(
      'Tid per sida utan hämtning (ms): median ${times[times.length ~/ 2]}, '
      '9 av 10 under ${times[(times.length * 9) ~/ 10]}, längst ${times.last}.',
    )
    ..writeln()
    ..writeln('## Per nivå')
    ..writeln()
    ..writeln('| Metod / nivå | Sidor | Helt rätt | Exempel |')
    ..writeln('|---|---|---|---|');
  final tiers = <String, List<_Row>>{};
  for (final r in recipes) {
    final name = r.error.isNotEmpty ? 'misslyckad' : '${r.method} / ${r.tier}';
    tiers.putIfAbsent(name, () => []).add(r);
  }
  for (final e in tiers.entries) {
    md.writeln(
      '| ${e.key} | ${e.value.length} | '
      '${e.value.where((r) => r.allRight).length} | '
      '${e.value.take(4).map((r) => r.id).join(', ')} |',
    );
  }

  final causes = <String, List<String>>{};
  void cause(String name, _Row r) =>
      causes.putIfAbsent(name, () => []).add(r.id);
  for (final r in recipes) {
    if (r.error.isNotEmpty) {
      cause('Inget recept alls (${r.error})', r);
      continue;
    }
    if (!r.title) cause('Fel titel', r);
    if (r.markup) cause('HTML-kod syns i texten', r);
    if (r.lostAmounts.isNotEmpty) {
      cause('Mängd eller enhet tappad i den strukturerade raden', r);
    }
    if (!r.servings) {
      cause(
        r.invented
            ? 'Portioner påhittade'
            : r.servingsNote.endsWith('null')
            ? 'Portioner saknas'
            : 'Fel portionstal',
        r,
      );
    }
    if (!r.ingredients) {
      cause(
        r.gotIngredients < r.wantIngredients
            ? 'Ingredienser: färre rader än facit'
            : r.gotIngredients > r.wantIngredients
            ? 'Ingredienser: fler rader än facit'
            : 'Ingredienser: rätt antal, rader avviker',
        r,
      );
    }
    if (r.ingredients && !r.structured) {
      cause('Raden rätt men mängd/enhet/namn feltolkade', r);
    }
    if (!r.steps) {
      cause(
        r.coverage < 0.9 ? 'Steg saknas (under 90 %)' : 'Steg: extra text',
        r,
      );
    }
  }
  final sorted = causes.entries.toList()
    ..sort((a, b) => b.value.length - a.value.length);
  md
    ..writeln()
    ..writeln('## Felorsaker (ett recept kan ha flera)')
    ..writeln()
    ..writeln('| Orsak | Antal | Id |')
    ..writeln('|---|---|---|');
  for (final e in sorted) {
    md.writeln('| ${e.key} | ${e.value.length} | ${e.value.join(', ')} |');
  }
  md
    ..writeln()
    ..writeln('## Felfall (inte recept eller oläsbar sida)')
    ..writeln()
    ..writeln('| Id | Fall | Appens svar |')
    ..writeln('|---|---|---|');
  for (final r in errors) {
    md.writeln(
      '| ${r.id} | ${r.kind} | '
      '${r.error.isEmpty ? 'gav ett recept (${r.method})' : r.error} |',
    );
  }
  md
    ..writeln()
    ..writeln('## Sidor som i appen går vidare till dold webbläsare eller AI')
    ..writeln();
  for (final reach in ['webview', 'webview+AI']) {
    md.writeln(
      '- $reach: '
      '${rows.where((r) => r.appWouldReach == reach).map((r) => r.id).join(', ')}',
    );
  }
  final notes = File('$dir/resultat-lankar-noter.md');
  if (notes.existsSync()) md.write('\n${notes.readAsStringSync()}');
  File('$dir/resultat-lankar.md').writeAsStringSync(md.toString());
}
