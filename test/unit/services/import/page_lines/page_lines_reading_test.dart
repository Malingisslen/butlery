/// The page-line reading (BUT-2609) from the page's lines to the recipe: the
/// AI only points, no food goes missing unseen, and doubt never reads as
/// free from an allergen. Every page here is written for the test.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/page_lines/page_lines_reading.dart';
import 'package:butlery/services/import/page_lines/page_noise_lines.dart';
import 'package:butlery/services/import/page_lines/pointed_recipe.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import 'registry_allergens.dart';

typedef _Answer = FutureOr<PageLinesResponse> Function(PageLinesRequest);

class _Llm extends Fake implements LlmEnhancementService {
  _Llm(this.first, [this.second]);

  final _Answer first;
  final _Answer? second;
  final asked = <PageLinesRequest>[];
  bool off = false;
  bool available = true;

  @override
  bool get isSwitchedOff => off;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<PageLinesResponse> askAboutPageLines(PageLinesRequest request) async {
    asked.add(request);
    if (!request.isSecondQuestion) return first(request);
    return second == null
        ? throw const LlmException('nere', code: 'unavailable')
        : second!(request);
  }
}

PageLinesResponse _recipe(
  List<PointedGroup> groups, {
  List<PointedRow> steps = const [],
  int unplaced = 0,
  int? portions,
  int? minutes,
  int? yieldLine,
  List<int> title = const [0],
}) => PageLinesResponse(
  success: true,
  estimatedCost: 0.002,
  recipe: PointedRecipe(
    title: title,
    groups: groups,
    steps: steps,
    unplacedIngredients: unplaced,
    portions: portions,
    minutes: minutes,
    yieldLine: yieldLine,
  ),
);

_Answer _verdict(Map<int, SkippedKind> kinds, {SkippedKind? rest}) =>
    (request) => PageLinesResponse(
      success: true,
      estimatedCost: 0.001,
      skipped: {
        for (final i in request.asked!)
          i: kinds[i] ?? rest ?? SkippedKind.recipe,
      },
    );

PointedGroup _rows(List<int> lines, {int? head}) => PointedGroup(head, [
  for (final i in lines) PointedRow([i]),
]);

late AllergenReader _allergensOf;
late TaggingService _tagger;

const _url = 'https://recept.example/kaka';

Future<PageLinesOutcome> _read(
  List<String> page,
  _Llm? llm, {
  Recipe? ruled,
  AiNotRead? whyNoAi,
  bool saidNo = false,
  Duration within = const Duration(seconds: 40),
  bool rulesFail = false,
}) =>
    PageLinesReading(
      llmEnhancement: () => llm,
      whyNoAi: () async => whyNoAi,
      saidNo: () async => saidNo,
      allergensOf: _allergensOf,
    ).read(
      lines: page,
      pageTitle: 'Bloggens namn',
      url: _url,
      strategyName: 'URL Import',
      byRules: () async => rulesFail ? throw StateError('nere') : ruled,
      within: within,
    );

Recipe _byRules({
  String title = 'Reglernas titel',
  String description = '',
  List<String> ingredients = const [],
  List<String> steps = const [],
  int? portions,
}) => Recipe.personal(
  title: title,
  description: description,
  mealType: 'Middag',
  ingredients: ingredients,
  instructions: steps,
  portions: portions,
);

const _pancakes = [
  'Pannkakor med sylt',
  'Ingredienser',
  '3 ägg',
  '6 dl mjölk',
  '3 dl vetemjöl',
  'Gör så här',
  'Vispa ihop smeten.',
  'Stek i smör.',
  'Skriv ut receptet',
];

const _longLine =
    'Det var en lång dag vid sjön med hela familjen samlad och solen sken från '
    'morgon till kväll, och då tog vi 1 dl jordnötter till kakan.';

const _menu =
    'Ämnen 9 Ägg 12 ost 24 Fisk 3 lax 7 räkor 8 senap 4 soja 6 sesam '
    '5 selleri';

void main() {
  setUpAll(() async {
    final registry = await registryAllergens();
    _allergensOf = registry.allergensOf;
    _tagger = registry.tagger;
  });

  test(
    'the words are the page\'s own, with groups, portions and time',
    () async {
      final llm = _Llm(
        (_) => _recipe(
          [
            _rows([2, 3, 4]),
          ],
          steps: const [
            PointedRow([6]),
            PointedRow([7]),
          ],
          portions: 4,
          minutes: 30,
        ),
      );

      final outcome = await _read(_pancakes, llm);
      final recipe = outcome.result!.recipe!;

      expect(recipe.title, 'Pannkakor med sylt');
      expect(recipe.ingredients, ['3 ägg', '6 dl mjölk', '3 dl vetemjöl']);
      expect(recipe.instructions, ['Vispa ihop smeten.', 'Stek i smör.']);
      expect(recipe.portions, 4);
      expect(recipe.timeMinutes, 30);
      expect(recipe.hasMissingParts, isFalse);
      // Nothing was left out, so nothing more was asked or paid for.
      expect(llm.asked, hasLength(1));
      expect(outcome.reachedAi, isTrue);
      expect(outcome.llmUse, {'usedLlm': true, 'llmCost': 0.002});
    },
  );

  test('what the AI did not find is filled in from the rules', () async {
    final outcome = await _read(
      _pancakes,
      _Llm(
        (_) => _recipe([
          _rows([2, 3, 4]),
        ], title: const []),
      ),
      ruled: _byRules(steps: ['Vispa ihop smeten.'], portions: 6),
    );

    final recipe = outcome.result!.recipe!;
    expect(recipe.title, 'Reglernas titel');
    expect(recipe.instructions, ['Vispa ihop smeten.']);
    expect(recipe.portions, 6);
  });

  group('a food the AI left out', () {
    // One dough and two bakes of it.
    const page = [
      'Vetebullar på två sätt',
      'Deg',
      '5 dl mjölk',
      '50 g jäst',
      '14 dl vetemjöl',
      'Bullar med kanel',
      '100 g smör',
      '2 msk kanel',
      'Kransar med mandel',
      '200 g mandelmassa',
      '1 ägg',
      'Så här bakar du',
      'Blanda degen och låt den jäsa.',
    ];
    PageLinesResponse firstBakeOnly(PageLinesRequest _) => _recipe(
      [
        _rows([2, 3, 4], head: 1),
        _rows([6, 7], head: 5),
      ],
      steps: const [
        PointedRow([12]),
      ],
    );

    test('is asked about and put in where it stands', () async {
      final llm = _Llm(
        firstBakeOnly,
        _verdict(const {8: SkippedKind.other}),
      );

      final outcome = await _read(page, llm);

      expect(llm.asked.last.asked, containsAll([9, 10]));
      expect(llm.asked.last.chosen, [2, 3, 4, 6, 7]);
      final recipe = outcome.result!.recipe!;
      expect(recipe.ingredients, [
        '5 dl mjölk',
        '50 g jäst',
        '14 dl vetemjöl',
        '100 g smör',
        '2 msk kanel',
        '200 g mandelmassa',
        '1 ägg',
      ]);
      expect(recipe.hasMissingParts, isFalse);
      expect(outcome.cost, closeTo(0.003, 1e-9));
    });

    test('comes along when the second question gets no answer', () async {
      final outcome = await _read(page, _Llm(firstBakeOnly));

      expect(
        outcome.result!.recipe!.ingredients,
        containsAll(['200 g mandelmassa', '1 ägg']),
      );
    });

    test(
      'is left out on a no, and then nothing reads as free from it',
      () async {
        final outcome = await _read(
          page,
          _Llm(firstBakeOnly, _verdict(const {}, rest: SkippedKind.other)),
        );

        final recipe = outcome.result!.recipe!;
        expect(recipe.ingredients, hasLength(5));
        expect(recipe.hasMissingParts, isTrue);
      },
    );

    test('is not asked about once the import was cancelled', () async {
      final cancel = ImportCancel();
      final llm = _Llm((request) {
        cancel.cancel();
        return firstBakeOnly(request);
      }, _verdict(const {}));

      await cancel.run(() => _read(page, llm));

      expect(llm.asked, hasLength(1));
    });
  });

  test('a food without an amount in the list is not lost, whatever word it '
      'is', () async {
    const page = [
      'Tomatsoppa',
      '1 kg tomater',
      'färsk basilika',
      'krutonger av surdeg',
      '2 dl grädde',
      'Koka soppan i en timme.',
    ];
    final outcome = await _read(
      page,
      _Llm(
        (_) => _recipe(
          [
            _rows([1, 4]),
          ],
          steps: const [
            PointedRow([5]),
          ],
        ),
      ),
    );

    expect(outcome.result!.recipe!.ingredients, [
      '1 kg tomater',
      'färsk basilika',
      'krutonger av surdeg',
      '2 dl grädde',
    ]);
  });

  test('an amount and its food on two lines are one row, picked by the AI or '
      'not', () async {
    const page = [
      'Kaksmet i tabell',
      '3 dl',
      'vetemjöl',
      '2',
      'ägg',
      '100 g',
      'smör',
      'Rör ihop allt.',
    ];
    final outcome = await _read(
      page,
      _Llm(
        (_) => _recipe([
          const PointedGroup(null, [
            PointedRow([1, 2]),
            PointedRow([3, 4]),
          ]),
        ]),
      ),
    );

    expect(outcome.result!.recipe!.ingredients, [
      '3 dl vetemjöl',
      '2 ägg',
      '100 g smör',
    ]);
  });

  group('two foods on one line', () {
    const page = [
      'Snabb röra',
      '2 ägg, 3 dl mjölk',
      '1 krm salt',
      'Vispa.',
    ];

    test('the one the AI did not quote is asked about by itself', () async {
      final llm = _Llm(
        (_) => _recipe([
          const PointedGroup(null, [
            PointedRow(
              [1],
              [
                PointedQuote('2 ägg', [1]),
              ],
            ),
            PointedRow([2]),
          ]),
        ]),
      );

      final outcome = await _read(page, llm);

      expect(llm.asked.last.asked, [1]);
      expect(
        outcome.result!.recipe!.ingredients,
        unorderedEquals(['2 ägg', '3 dl mjölk', '1 krm salt']),
      );
    });
  });

  group('a quote the page does not have word for word', () {
    PageLinesResponse quoted(String quote) => _recipe([
      PointedGroup(null, [
        const PointedRow([1]),
        PointedRow(const [2], [PointedQuote(quote, const [])]),
      ]),
    ]);

    test('is taken as the page writes it', () async {
      const longLine =
          'Koka 2 dl av det goda riset i vatten först och låt det sedan svälla '
          'länge på svag värme medan du dukar fram och kokar kaffe till alla.';
      final outcome = await _read(
        const ['Risgrynsgröt', '8 dl mjölk', longLine],
        _Llm((_) => quoted('2 dl ris')),
      );

      final recipe = outcome.result!.recipe!;
      expect(recipe.ingredients, contains('2 dl av det goda riset'));
      expect(recipe.hasMissingParts, isFalse);
    });

    test('is never shown, and a food in doubt is never free', () async {
      const page = ['Paj', '8 dl mjölk', 'En rejäl näve av hemligheten'];
      final outcome = await _read(page, _Llm((_) => quoted('1 dl nötter')));

      final recipe = outcome.result!.recipe!;
      expect(recipe.ingredients.join(), isNot(contains('nötter')));
      expect(recipe.ingredients, contains('En rejäl näve av hemligheten'));
      expect(recipe.hasMissingParts, isTrue);
    });
  });

  test(
    'an ingredient the server could not place leaves nothing free',
    () async {
      final outcome = await _read(
        _pancakes,
        _Llm(
          (_) => _recipe([
            _rows([2, 3, 4]),
          ], unplaced: 1),
        ),
      );

      expect(outcome.result!.recipe!.hasMissingParts, isTrue);
    },
  );

  test('a heading with no rows that is food is a row', () async {
    const page = ['Knäckig brittle', 'Smör', '2 dl socker', 'Smält ihop.'];
    final outcome = await _read(
      page,
      _Llm(
        (_) => _recipe([
          const PointedGroup(1, []),
          _rows([2]),
        ]),
      ),
    );

    expect(outcome.result!.recipe!.ingredients, contains('Smör'));
  });

  test(
    'a part named after what its rows hold adds no row of its own',
    () async {
      const page = [
        'Köttfärslimpa med sås',
        'Köttfärslimpa',
        '500 g blandfärs',
        '1 ägg',
        'Gräddsås',
        '2 dl grädde',
        'Sätt ugnen på 200 grader.',
      ];
      final outcome = await _read(
        page,
        _Llm(
          (_) => _recipe([
            _rows([2, 3], head: 1),
            _rows([5], head: 4),
          ]),
        ),
      );

      final recipe = outcome.result!.recipe!;
      expect(recipe.ingredients, ['500 g blandfärs', '1 ägg', '2 dl grädde']);
      expect(recipe.structuredIngredients.last.section, 'Gräddsås');
    },
  );

  group('the rest of the page', () {
    // A page of recipe cards, a shop link, a comment and a tag list.
    final page = [
      'Morotssoppa',
      '500 g morötter',
      '1 gul lök',
      '1 l vatten',
      'Koka och mixa.',
      'Köp stavmixer för 499 kr',
      '3 svar till ”Morotssoppa”',
      'Hur länge håller soppan?',
      'Bröd (12)',
      'Fisk (31)',
      'Ost (8)',
      'Ägg (4)',
      'Jag tog 2 dl grädde i och det blev toppen!',
      for (var i = 0; i < 50; i++) '${i + 1} dl jordnötter',
    ];

    test('other recipes are not mixed in, and nothing is then free', () async {
      final llm = _Llm(
        (_) => _recipe(
          [
            _rows([1, 2, 3]),
          ],
          steps: const [
            PointedRow([4]),
          ],
        ),
      );

      final outcome = await _read(page, llm);

      final recipe = outcome.result!.recipe!;
      expect(recipe.ingredients, ['500 g morötter', '1 gul lök', '1 l vatten']);
      expect(recipe.hasMissingParts, isTrue);
      expect(llm.asked, hasLength(1));
    });

    test(
      'tags, questions and counts of comments are not asked about',
      () async {
        final llm = _Llm(
          (_) => _recipe(
            [
              _rows([1, 2, 3]),
            ],
            steps: const [
              PointedRow([4]),
            ],
          ),
        );

        final outcome = await _read(page.sublist(0, 12), llm);

        expect(llm.asked, hasLength(1));
        expect(outcome.result!.recipe!.hasMissingParts, isFalse);
      },
    );

    test('what one piece of the dish weighs is not asked about', () async {
      Future<int> questions(String title, String step) async {
        final llm = _Llm(
          (_) => _recipe(
            [
              _rows([1, 2]),
            ],
            steps: const [
              PointedRow([3]),
            ],
          ),
          _verdict(const {3: SkippedKind.recipe}),
        );
        await _read([title, '1 dl ströbröd', '1 krm salt', step], llm);
        return llm.asked.length;
      }

      const dish = 'Köttbullar med gräddsås';
      for (final step in [
        'Forma små köttbullar på cirka 40 gram styck.',
        'Forma köttbullar, 40-50 g vardera, och stek dem.',
      ]) {
        expect(await questions(dish, step), 1, reason: step);
      }
      // An amount that goes in, another food, and a page about something else.
      for (final (title, step) in [
        (dish, 'Lägg i 500 gram köttbullar i såsen.'),
        (dish, 'Lägg till lax på 150 gram styck.'),
        ('Pasta med tomatsås', 'Forma köttbullar på 40 gram styck.'),
        // A food of the title that goes on each of something.
        ('Pasta med pesto', 'Toppa tallrikarna med pesto, 2 msk vardera.'),
        ('Pizza med pesto', 'Fördela pesto, 50 g vardera.'),
        ('Tårta med vaniljkräm', 'Bred på vaniljkräm, 2 dl vardera.'),
        ('Tårta med marsipan', 'Forma marsipan, 20 g vardera.'),
        ('Pesto', 'Fördela pesto, 50 g vardera.'),
      ]) {
        expect(await questions(title, step), 2, reason: '$title: $step');
      }
    });

    test('each condition for what a piece of the dish weighs is needed', () {
      bool weighs(String title, String measured, String line) =>
          PageNoiseLines.weighsDish(
            measured,
            line,
            PointedReading.of(
              const PointedRecipe(title: [0], groups: [], steps: []),
              [title],
            ),
          );

      const dish = 'Köttbullar med gräddsås';
      const said = '40 gram köttbullar';
      for (final (title, measured, line) in [
        (dish, said, 'Forma köttbullar på 40 gram styck.'),
        (dish, said, 'Rulla små runda köttbullar, 40 gram vardera.'),
        ('Pancakes', '40 g pancakes', 'Shape the pancakes, 40 g each.'),
      ]) {
        expect(weighs(title, measured, line), isTrue, reason: line);
      }
      for (final (title, measured, line) in [
        // An amount that goes in.
        (dish, said, 'Forma köttbullar av 40 gram färs.'),
        // Not shaped, or something else is.
        (dish, said, 'Lägg i köttbullar, 40 gram styck.'),
        (dish, said, 'Rulla ut och bred köttbullar, 40 gram styck.'),
        // Not a weight.
        (dish, '2 msk köttbullar', 'Forma köttbullar, 2 msk vardera.'),
        // Not the dish, or only what goes with it.
        (dish, '150 gram lax', 'Forma lax på 150 gram styck.'),
        ('Pasta med köttbullar', said, 'Forma köttbullar på 40 gram styck.'),
      ]) {
        expect(weighs(title, measured, line), isFalse, reason: line);
      }
    });

    test('a comment\'s amount is asked about, and a no keeps it out', () async {
      const page = [
        'Morotssoppa',
        '500 g morötter',
        '1 l vatten',
        'Koka och mixa.',
        'Kommentarer',
        'Tack för receptet',
        '2 dl vispgrädde',
      ];
      final llm = _Llm(
        (_) => _recipe(
          [
            _rows([1, 2]),
          ],
          steps: const [
            PointedRow([3]),
          ],
        ),
        _verdict(const {6: SkippedKind.other}),
      );

      final outcome = await _read(page, llm);

      expect(llm.asked.last.asked, [6]);
      final recipe = outcome.result!.recipe!;
      expect(recipe.ingredients, ['500 g morötter', '1 l vatten']);
      expect(recipe.hasMissingParts, isTrue);
    });

    test('the same list twice on the page is one list', () async {
      final llm = _Llm(
        (_) => _recipe(
          [
            _rows([1, 2, 3]),
          ],
          steps: const [
            PointedRow([4]),
          ],
        ),
      );
      const list = ['500 g morötter', '1 gul lök', '1 l vatten'];

      final outcome = await _read([
        'Morotssoppa',
        ...list,
        'Koka och mixa.',
        'Om oss',
        'Följ bloggen',
        ...list,
      ], llm);

      expect(outcome.result!.recipe!.ingredients, list);
    });
  });

  test('a measured allergen only the method has is asked about', () async {
    const page = [
      'Enkel gryta',
      '500 g kyckling',
      '1 gul lök',
      'Fräs allt, häll i 2 dl grädde och låt puttra i 20 minuter.',
    ];
    final outcome = await _read(
      page,
      _Llm(
        (_) => _recipe(
          [
            _rows([1, 2]),
          ],
          steps: const [
            PointedRow([3]),
          ],
        ),
      ),
    );

    expect(outcome.result!.recipe!.ingredients, contains('2 dl grädde'));
  });

  group('no answer', () {
    test('a page the server would refuse is never sent', () async {
      final llm = _Llm((_) => fail('ska inte frågas'));
      final outcome = await _read(List.filled(900, 'a' * 60), llm);

      expect(outcome.result, isNull);
      expect(outcome.reachedAi, isFalse);
      expect(llm.asked, isEmpty);
    });

    for (final (code, reached) in [
      (LlmException.pageRefusedCode, false),
      (LlmException.costCeilingCode, false),
      (LlmException.guestImportLimitCode, false),
      ('invalid-argument', false),
      ('deadline-exceeded', true),
      ('unavailable', true),
    ]) {
      test('$code says nothing, and was ${reached ? '' : 'not '}paid '
          'for', () async {
        final outcome = await _read(
          _pancakes,
          _Llm((_) => throw LlmException('fel', code: code)),
        );

        expect(outcome.result, isNull);
        expect(outcome.reachedAi, reached);
        expect(outcome.consentMissing, isFalse);
      });
    }

    test('an answer that is no recipe is paid for all the same', () async {
      final outcome = await _read(
        _pancakes,
        _Llm(
          (_) => const PageLinesResponse(success: false, estimatedCost: 0.002),
        ),
      );

      expect(outcome.result, isNull);
      expect(outcome.llmUse, {'usedLlm': true, 'llmCost': 0.002});
    });

    test('one that takes too long is let go', () async {
      final outcome = await _read(
        _pancakes,
        _Llm((_) => Completer<PageLinesResponse>().future),
        within: const Duration(seconds: 2),
      );

      expect(outcome.result, isNull);
      expect(outcome.reachedAi, isTrue);
    });

    test('AI switched off, out of tries or offline is not asked', () async {
      final off = _Llm((_) => fail('ska inte frågas'))..off = true;
      final empty = _Llm((_) => fail('ska inte frågas'))..available = false;
      for (final (llm, why) in [
        (off, null),
        (empty, null),
        (null, null),
        (_Llm((_) => fail('ska inte frågas')), AiNotRead.unavailable),
      ]) {
        final outcome = await _read(_pancakes, llm, whyNoAi: why);
        expect(outcome.result, isNull);
        expect(outcome.consentMissing, isFalse);
        expect(outcome.reachedAi, isFalse);
      }
    });
  });

  group('without consent', () {
    test('nothing is sent, and the user is asked once', () async {
      final llm = _Llm((_) => fail('ska inte frågas'));
      for (final saidNo in [false, true]) {
        final outcome = await _read(
          _pancakes,
          llm,
          whyNoAi: AiNotRead.consentMissing,
          saidNo: saidNo,
        );
        expect(outcome.consentMissing, isTrue);
        expect(outcome.asksConsent, !saidNo);
        expect(outcome.reachedAi, isFalse);
      }
    });

    test('the server\'s own refusal counts the same', () async {
      final outcome = await _read(
        _pancakes,
        _Llm(
          (_) => throw const LlmException(
            'x',
            code: LlmException.aiConsentRequiredCode,
          ),
        ),
      );
      expect(outcome.asksConsent, isTrue);
      expect(outcome.reachedAi, isFalse);
    });
  });

  group('a measured food is never dropped as page noise', () {
    const sentences = <String, String>{
      // Control: no noise rule matches it.
      'a plain sentence': 'Toppa kakan med 1 dl jordnötter',
      'a servings sentence': 'Till 4 portioner behöver du även 1 dl jordnötter',
      'a serving suggestion': 'Servera till 4 personer med 1 dl jordnötter',
      'a line opening on the title': 'Kaka med sylt toppas med 1 dl jordnötter',
      'a question': 'Vill du ha mer crunch? Ta 1 dl jordnötter',
      'a line too long to be a row':
          'Vi brukar göra den här kakan på sommaren när barnen är lediga och '
          'då toppar vi den alltid med 1 dl jordnötter innan den bärs ut',
      'a food many words after its amount':
          'Toppa med 1 dl av de allra finaste rostade och osaltade jordnötter',
      'the amount after its food': 'Till 4 personer: jordnötter (1 dl)',
      'a food named before it is measured':
          'Vill du ha jordnötter? Rosta då jordnötterna och ta 1 dl jordnötter',
      'a unit written out': 'Vill du ha mer? Ta två matskedar jordnötter',
      'a count': 'Vill du ha mer? Ta 10 jordnötter',
    };

    for (final entry in sentences.entries) {
      test(entry.key, () async {
        final outcome = await _read(
          [
            'Kaka med sylt',
            '2 dl mjöl',
            '1 dl sylt',
            entry.value,
            'Blanda allt.',
          ],
          _Llm(
            (_) => _recipe(
              [
                _rows([1, 2]),
              ],
              steps: const [
                PointedRow([4]),
              ],
            ),
            _verdict(const {}),
          ),
        );
        final recipe = outcome.result!.recipe!;
        final kept = recipe.ingredients.any(
          (row) => row.toString().contains('jordnötter'),
        );

        // Either the food is among the rows, or the recipe says it may lack
        // one; otherwise it can read "fri från jordnötter".
        expect(kept || recipe.hasMissingParts, isTrue, reason: entry.value);
      });
    }

    for (final (answer, second, rows, isInDoubt) in [
      ('a yes makes it a row', _verdict(const {}), 3, false),
      (
        'a no leaves nothing free from it',
        _verdict(const {}, rest: SkippedKind.other),
        2,
        true,
      ),
      ('without an answer it is in doubt and no row', null, 2, true),
    ]) {
      test('a long line far from the list is asked about: $answer', () async {
        final llm = _Llm(
          (_) => _recipe(
            [
              _rows([1, 2]),
            ],
            steps: const [
              PointedRow([3]),
            ],
          ),
          second,
        );
        final outcome = await _read(
          [
            'Kaka med sylt',
            '2 dl mjöl',
            '1 dl sylt',
            'Blanda allt.',
            for (var i = 0; i < 10; i++) 'Mer om sommaren hos oss',
            _longLine,
          ],
          llm,
        );

        expect(llm.asked.last.asked, [14]);
        final recipe = outcome.result!.recipe!;
        expect(recipe.ingredients, hasLength(rows));
        expect(recipe.hasMissingParts, isInDoubt);
      });
    }

    test('a comment that measures a food does not stand in for its row, and '
        'adds no second one', () async {
      final llm = _Llm(
        (_) => _recipe([
          _rows([14, 15]),
        ]),
      );
      final outcome = await _read(
        [
          'Kaka med sylt',
          _longLine,
          for (var i = 0; i < 12; i++) 'Mer om sommaren hos oss',
          '2 dl mjöl',
          '1 dl sylt',
          '1 dl jordnötter',
        ],
        llm,
      );

      expect(llm.asked.last.asked, [1, 16]);
      final recipe = outcome.result!.recipe!;
      expect(recipe.ingredients, [
        '2 dl mjöl',
        '1 dl sylt',
        '1 dl jordnötter',
      ]);
      expect(recipe.hasMissingParts, isFalse);
    });

    test('numbers that measure no food are not asked about', () async {
      final llm = _Llm(
        (_) => _recipe([
          _rows([1, 2]),
        ]),
      );
      final outcome = await _read(
        const [
          'Kaka med sylt',
          '2 dl mjöl',
          '1 dl sylt',
          '',
          '',
          'Till 4 personer, gärna med jordnötter',
          'Rosta jordnötter i 10 minuter på 200 grader',
          '12 svar till Kaka med jordnötter',
          'Publicerad 3 maj 2024 i Jordnötter',
          _menu,
        ],
        llm,
      );

      expect(llm.asked, hasLength(1));
      expect(outcome.result!.recipe!.hasMissingParts, isFalse);
    });
  });

  group('never "free from" what was left out:', () {
    const between = ['a', 'b', 'c', 'd', 'e', 'f'];
    for (final (what, page, steps, verdict, allergen) in [
      (
        'an English row the AI calls other',
        ['Cake', '2 eggs', '1 cup sugar', 'Frosting', '1 cup flour', 'x', 'y'],
        const <int>[],
        SkippedKind.other,
        'gluten',
      ),
      (
        'an English food only the method measures',
        [
          'Cake', '2 eggs', '1 cup sugar', 'Method', ...between, //
          'Whisk in 1 cup flour and bake.',
        ],
        const [10],
        null,
        'gluten',
      ),
      (
        'a Swedish food only the method measures',
        [
          'Kaka', '2 ägg', '1 dl socker', 'Gör så här', ...between, //
          'Rör ner 2 dl kesella och grädda.',
        ],
        const [10],
        null,
        'mjölk',
      ),
      (
        'a Swedish row the AI calls other',
        ['Kaka', '2 ägg', '1 dl socker', 'Topping', '2 dl kesella', 'x'],
        const <int>[],
        SkippedKind.other,
        'mjölk',
      ),
      (
        'a vague amount in the method',
        [
          'Kaka', '2 ägg', '1 dl socker', 'Gör så här', ...between, //
          'Vänd ner en näve jordnötter och grädda.',
        ],
        const [10],
        null,
        'jordnötter',
      ),
    ]) {
      test(what, () async {
        final outcome = await _read(
          page,
          _Llm(
            (_) => _recipe(
              [
                _rows([1, 2]),
              ],
              steps: [
                for (final i in steps) PointedRow([i]),
              ],
            ),
            verdict == null ? null : _verdict(const {}, rest: verdict),
          ),
        );

        final recipe = outcome.result!.recipe!;
        final tagged = recipe.copyWith(
          tagResult: await _tagger.readTags(recipe),
        );
        expect(
          AllergenVerdict.forAllergen(tagged, allergen).effective,
          isNot(TriState.free),
        );
      });
    }
  });

  group('a measured food only a step names, which the AI refuses:', () {
    for (final (step, milk) in const [
      ('Toppa med 1 dl riven ost om du vill.', TriState.free),
      ('Toppa gärna med 1 dl riven ost.', TriState.free),
      ('Toppa med 1 dl riven ost.', TriState.unknown),
      ('Servera med 1 dl grädde.', TriState.unknown),
      ('Servera med 1 dl grädde. Strö över.', TriState.unknown),
      ('Servera med bröd och ost.', TriState.free),
    ]) {
      test(step, () async {
        final outcome = await _read(
          ['Gryta', '500 g potatis', '1 gul lök', '1 krm salt', step],
          _Llm(
            (_) => _recipe(
              [
                _rows([1, 2, 3]),
              ],
              steps: const [
                PointedRow([4]),
              ],
            ),
            _verdict(const {}, rest: SkippedKind.other),
          ),
        );
        final recipe = outcome.result!.recipe!;
        expect(recipe.ingredients, hasLength(3));
        final tagged = recipe.copyWith(
          tagResult: await _tagger.readTags(recipe),
        );
        expect(AllergenVerdict.forAllergen(tagged, 'mjölk').effective, milk);
      });
    }
  });

  test('a food named by several words is one row', () async {
    for (final food in ['Kalles kaviar', 'cream cheese']) {
      final outcome = await _read(
        ['Kaka', '2 ägg', '1 dl socker', 'Rör ner 2 dl $food och grädda.'],
        _Llm(
          (_) => _recipe(
            [
              _rows([1, 2]),
            ],
            steps: const [
              PointedRow([3]),
            ],
          ),
        ),
      );

      expect(
        outcome.result!.recipe!.ingredients,
        unorderedEquals(['2 ägg', '1 dl socker', '2 dl $food']),
      );
    }
  });

  test('rules that fail cost the reading nothing', () async {
    final outcome = await _read(
      _pancakes,
      _Llm(
        (_) => _recipe([
          _rows([2, 3, 4]),
        ]),
      ),
      rulesFail: true,
    );

    expect(outcome.result!.recipe!.ingredients, hasLength(3));
  });

  group('an allergen mentioned without an amount (BUT-2609)', () {
    for (final (what, page, rows, steps, title, ruled, allergen) in [
      (
        'Swedish step mentions mandelflarn without amount',
        [
          'Kycklinggryta',
          '500 g kyckling',
          '1 gul lök',
          '2 dl grädde',
          '1 krm salt',
          'Koka ihop grytan.',
          'Strö över rostade mandelflarn.',
        ],
        const [1, 2, 3, 4],
        const [5, 6],
        const [0],
        null,
        'nötter',
      ),
      (
        'English step mentions almond flakes without amount',
        [
          'Chicken stew',
          '500 g chicken',
          '1 onion',
          '200 ml cream',
          '5 g salt',
          'Simmer until done.',
          'Scatter almond flakes over it.',
        ],
        const [1, 2, 3, 4],
        const [5, 6],
        const [0],
        null,
        'nötter',
      ),
      (
        'Swedish title mentions mandelflarn without amount',
        ['Lax med mandelflarn', '500 g kyckling', '2 dl grädde', 'Koka ihop.'],
        const [1, 2],
        const [3],
        const [0],
        null,
        'nötter',
      ),
      (
        'English title fallback from rules mentions almond flakes',
        ['Dinner', '500 g chicken', '200 ml cream', 'Simmer.'],
        const [1, 2],
        const [3],
        const <int>[],
        _byRules(title: 'Salmon with almond flakes'),
        'nötter',
      ),
      (
        'Swedish description from rules mentions mandelflarn',
        ['Kycklinggryta', '500 g kyckling', '2 dl grädde', 'Koka ihop.'],
        const [1, 2],
        const [3],
        const [0],
        _byRules(description: 'Toppa med rostade mandelflarn.'),
        'nötter',
      ),
      (
        'English step fallback from rules mentions almond flakes',
        ['Chicken stew', '500 g chicken', '200 ml cream'],
        const [1, 2],
        const <int>[],
        const [0],
        _byRules(steps: ['Scatter almond flakes over the rice.']),
        'nötter',
      ),
      (
        'Swedish step misspells mozzarella (BUT-2844)',
        ['Risgryta', '4 dl ris', '1 gul lök', 'Koka.', 'Rör ner mozarellan.'],
        const [1, 2],
        const [3, 4],
        const [0],
        null,
        'mjölk',
      ),
      (
        'English step misspells shrimp (BUT-2844)',
        ['Rice stew', '300 g rice', '1 onion', 'Boil.', 'Stir in the shirmp.'],
        const [1, 2],
        const [3, 4],
        const [0],
        null,
        'kräftdjur',
      ),
    ]) {
      test(what, () async {
        final llm = _Llm(
          (_) => _recipe(
            [_rows(rows)],
            steps: [
              for (final i in steps) PointedRow([i]),
            ],
            title: title,
          ),
        );
        final outcome = await _read(page, llm, ruled: ruled);
        final recipe = outcome.result!.recipe!;

        expect(recipe.ingredients, [for (final i in rows) page[i]]);
        expect(recipe.core.embeddedParts, const [EmbeddedPart.unreadFood]);
        expect(recipe.hasMissingParts, isTrue);
        expect(llm.asked, hasLength(1));

        // Prove the ingredient rows alone would read FREE (full coverage, no
        // nuts), while the recipe without EmbeddedPart.unreadFood is also held
        // back by TaggingService's rule-path mention guard.
        final rowsOnly = Recipe(
          core: recipe.core.copyWith(
            title: '',
            description: '',
            instructions: const [],
            embeddedParts: const [],
          ),
          type: recipe.type,
        );
        final rowsTagged = rowsOnly.copyWith(
          tagResult: await _tagger.readTags(rowsOnly),
        );
        expect(
          AllergenVerdict.forAllergen(rowsTagged, allergen).effective,
          TriState.free,
        );
        final withoutUnread = Recipe(
          core: recipe.core.copyWith(embeddedParts: const []),
          type: recipe.type,
        );
        final ruleTagged = withoutUnread.copyWith(
          tagResult: await _tagger.readTags(withoutUnread),
        );
        expect(
          AllergenVerdict.forAllergen(ruleTagged, allergen).effective,
          TriState.unknown,
        );

        final tagged = recipe.copyWith(
          tagResult: await _tagger.readTags(recipe),
        );
        expect(
          AllergenVerdict.forAllergen(tagged, allergen).effective,
          TriState.unknown,
        );
        expect(
          AllergenVerdict.forAllergen(tagged, 'trädnötter').effective,
          TriState.unknown,
        );
        if (allergen != 'nötter') return;
        expect(
          AllergenVerdict.forAllergen(tagged, 'mjölk').effective,
          TriState.contains,
        );
      });
    }

    test('unquoted allergen text on a pointed step line still holds back '
        'free-from', () async {
      const page = [
        'Kycklinggryta',
        '500 g kyckling',
        '2 dl grädde',
        'Koka ihop grytan. Strö över rostade mandelflarn.',
      ];
      final llm = _Llm(
        (_) => _recipe(
          [
            _rows([1, 2]),
          ],
          steps: const [
            PointedRow(
              [3],
              [
                PointedQuote('Koka ihop grytan.', [3]),
              ],
            ),
          ],
        ),
      );

      final outcome = await _read(page, llm);
      final recipe = outcome.result!.recipe!;
      final tagged = recipe.copyWith(tagResult: await _tagger.readTags(recipe));

      expect(recipe.ingredients, ['500 g kyckling', '2 dl grädde']);
      expect(recipe.core.embeddedParts, const [EmbeddedPart.unreadFood]);
      expect(
        AllergenVerdict.forAllergen(tagged, 'nötter').effective,
        TriState.unknown,
      );
    });

    test('non-allergen and already-accounted mentions keep free-from '
        'verdicts', () async {
      for (final (page, rows, steps, description, nutExpected) in [
        (
          const [
            'Kycklinggryta',
            '500 g kyckling',
            '1 gul lök',
            '1 krm salt',
            'Rör ner kokt ris, kokosmjölk och färsk persilja.',
          ],
          const [1, 2, 3],
          const [4],
          'En enkel vardagsgryta.',
          TriState.free,
        ),
        (
          const [
            'Chicken stew',
            '500 g chicken',
            '1 onion',
            '5 g salt',
            'Stir in steamed rice, coconut milk and fresh parsley.',
          ],
          const [1, 2, 3],
          const [4],
          'A simple weeknight dinner.',
          TriState.free,
        ),
        (
          const [
            'Kycklinggryta',
            '500 g kyckling',
            '50 g mandel',
            '1 krm salt',
            'Strö över rostade mandelflarn.',
          ],
          const [1, 2, 3],
          const [4],
          '',
          TriState.contains,
        ),
        (
          const [
            'Chicken stew',
            '500 g chicken',
            '50 g almonds',
            '5 g salt',
            'Scatter almond flakes over it.',
          ],
          const [1, 2, 3],
          const [4],
          '',
          TriState.contains,
        ),
      ]) {
        final outcome = await _read(
          page,
          _Llm(
            (_) => _recipe(
              [_rows(rows)],
              steps: [
                for (final i in steps) PointedRow([i]),
              ],
            ),
          ),
          ruled: _byRules(description: description),
        );
        final recipe = outcome.result!.recipe!;
        final tagged = recipe.copyWith(
          tagResult: await _tagger.readTags(recipe),
        );

        expect(recipe.hasMissingParts, isFalse, reason: page.join(' | '));
        expect(
          AllergenVerdict.forAllergen(tagged, 'nötter').effective,
          nutExpected,
          reason:
              '${page.join(' | ')} unknown=${tagged.tagResult?.unknownIngredients} cov=${tagged.tagResult?.coverage}',
        );
      }
    });
  });
}
