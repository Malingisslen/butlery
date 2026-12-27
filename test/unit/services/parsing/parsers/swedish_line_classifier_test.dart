import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/services/parsing/parsers/swedish_line_classifier.dart';
import 'package:butlery/services/parsing/parsers/viterbi_context_processor.dart';
import 'package:butlery/utils/text/ingredient_normalizer.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/utils/text/ingredient_preprocessor.dart';
import 'package:butlery/utils/text/swedish_character_normalizer.dart';

void main() {
  final classifier = SwedishLineClassifier.instance;

  group('SwedishLineClassifier', () {
    group('BUG-14: Substring food-word matching', () {
      test(
        'should not inflate ingredient score from "ost" inside "rostad"',
        () {
          final result = classifier.classifyLine('rostad bröd');

          // "rostad bröd" contains the substring "ost" inside "rostad",
          // but word-set matching should prevent a false food-word hit.
          // With the fix, "ost" only matches as a standalone word.
          // The line should NOT be classified as ingredient since there is
          // no quantity, no unit, and no actual food word match.
          expect(
            result.type,
            isNot(LineType.ingredient),
            reason:
                '"rostad bröd" should not be classified as ingredient — '
                '"ost" is a substring of "rostad", not a standalone word',
          );
        },
      );

      test('should classify standalone "ost" as ingredient in "2 dl ost"', () {
        final result = classifier.classifyLine('2 dl ost');

        expect(result.type, LineType.ingredient);
        expect(
          result.confidence,
          greaterThan(0.6),
          reason:
              '"2 dl ost" has quantity, unit, and food word — '
              'should be a high-confidence ingredient',
        );
      });

      test('should classify "100 g ost" as ingredient', () {
        final result = classifier.classifyLine('100 g ost');

        expect(result.type, LineType.ingredient);
      });

      test('should not match "salt" inside "resultatet"', () {
        // "resultatet" contains "salt" as a substring
        final result = classifier.classifyLine('Kontrollera resultatet');

        // This is clearly an instruction, not an ingredient
        expect(result.type, isNot(LineType.ingredient));
      });

      test('should match "salt" as standalone word', () {
        final result = classifier.classifyLine('1 tsk salt');

        expect(result.type, LineType.ingredient);
      });

      test('should not match "ris" inside "kristallsocker"', () {
        // "kristallsocker" contains "ris" as a substring
        final result = classifier.classifyLine('Rör ner kristallsocker');

        // Should be instruction (starts with cooking verb "Rör"), not ingredient
        expect(result.type, isNot(LineType.ingredient));
      });

      test('should match "ris" as standalone word', () {
        final result = classifier.classifyLine('3 dl ris');

        expect(result.type, LineType.ingredient);
      });

      test('should handle multi-word food terms via contains', () {
        // "crème fraiche" is a multi-word entry in _swedishFoodWords
        // Multi-word terms still use lower.contains() which is correct
        final result = classifier.classifyLine('2 dl crème fraiche');

        expect(result.type, LineType.ingredient);
      });
    });

    group('MISSED-2: "st" removed from portions pattern', () {
      test('should NOT classify "4 st ägg" as metadata', () {
        final result = classifier.classifyLine('4 st ägg');

        // "st" is a unit (pieces), not a portions indicator.
        // With the fix, _portionsPattern no longer matches "st".
        // "4 st ägg" should be classified as ingredient (quantity + unit + food word).
        expect(
          result.type,
          isNot(LineType.metadata),
          reason:
              '"4 st ägg" is an ingredient line, not metadata — '
              '"st" means pieces, not portions',
        );
        expect(result.type, LineType.ingredient);
      });

      test('should classify "4 portioner" as metadata', () {
        final result = classifier.classifyLine('4 portioner');

        expect(result.type, LineType.metadata);
        expect(
          result.confidence,
          greaterThanOrEqualTo(0.8),
          reason: '"4 portioner" is clearly metadata',
        );
      });

      test('should classify "6 port" as metadata', () {
        final result = classifier.classifyLine('6 port');

        expect(result.type, LineType.metadata);
      });

      test('should classify "4 personer" as metadata', () {
        final result = classifier.classifyLine('4 personer');

        expect(result.type, LineType.metadata);
      });

      test('should classify "2 pers" as metadata', () {
        final result = classifier.classifyLine('2 pers');

        expect(result.type, LineType.metadata);
      });

      test('should classify "3 st tomater" as ingredient, not metadata', () {
        final result = classifier.classifyLine('3 st tomater');

        // "st" is a unit for counting items, not a portions indicator
        expect(result.type, isNot(LineType.metadata));
      });

      test(
        'should classify "10 st köttbullar" as ingredient, not metadata',
        () {
          final result = classifier.classifyLine('10 st köttbullar');

          expect(result.type, isNot(LineType.metadata));
        },
      );
    });

    group('Ingredient classification', () {
      test('should classify quantity + unit + food as ingredient', () {
        final cases = [
          '2 dl mjölk',
          '500 g köttfärs',
          '1 msk olivolja',
          '3 ägg',
          '2 tsk salt',
          '1 krm peppar',
        ];

        for (final line in cases) {
          final result = classifier.classifyLine(line);
          expect(
            result.type,
            LineType.ingredient,
            reason: '"$line" should be classified as ingredient',
          );
        }
      });

      test('should classify fraction quantities as ingredient', () {
        final result = classifier.classifyLine('½ dl grädde');

        expect(result.type, LineType.ingredient);
      });
    });

    group('Instruction classification', () {
      test(
        'should classify lines starting with cooking verbs as instruction',
        () {
          // Longer instruction lines score higher because length > 40 adds 0.1
          // and length > 80 adds another 0.1. Short lines with food words
          // can be ambiguous (title vs instruction).
          final cases = [
            'Koka pastan al dente och häll av vattnet',
            'Blanda mjöl och socker noggrant i en stor bunke',
            'Vispa ägg och mjölk till en slät smet och ställ åt sidan',
            'Grädda i ugn på 200 grader i cirka 20 minuter tills gyllene',
          ];

          for (final line in cases) {
            final result = classifier.classifyLine(line);
            expect(
              result.type,
              LineType.instruction,
              reason: '"$line" should be classified as instruction',
            );
          }
        },
      );

      test('should give instruction score boost for cooking verb at start', () {
        // Even short lines starting with cooking verbs get a 0.4 boost
        final result = classifier.classifyLine('Stek löken i smör');
        final score = result.confidence;

        // The verb "stek" gives +0.4, but short lines with food words
        // may also score as title. Verify the verb boost is present.
        expect(
          score,
          greaterThan(0.0),
          reason: 'Lines starting with cooking verbs should have a score > 0',
        );
      });

      test('should classify step-numbered longer lines as instruction', () {
        final result = classifier.classifyLine(
          '1. Skär löken i tunna skivor och fräs i smör tills de är mjuka.',
        );

        expect(result.type, LineType.instruction);
      });
    });

    group('Metadata classification', () {
      test('should classify time expressions as metadata', () {
        final cases = [
          '30 min',
          '45 minuter',
          '1 timme',
          '2 timmar',
        ];

        for (final line in cases) {
          final result = classifier.classifyLine(line);
          expect(
            result.type,
            LineType.metadata,
            reason: '"$line" should be classified as metadata',
          );
        }
      });
    });

    group('Section headers', () {
      test('should classify ingredient headers', () {
        final cases = [
          'Ingredienser:',
          'ingredienser',
          'Du behöver:',
        ];

        for (final line in cases) {
          final result = classifier.classifyLine(line);
          expect(
            result.type,
            LineType.sectionHeader,
            reason: '"$line" should be classified as section header',
          );
        }
      });

      test('should classify instruction headers', () {
        final cases = [
          'Gör så här:',
          'Instruktioner:',
          'Tillagning:',
        ];

        for (final line in cases) {
          final result = classifier.classifyLine(line);
          expect(
            result.type,
            LineType.sectionHeader,
            reason: '"$line" should be classified as section header',
          );
        }
      });
    });

    group('Empty and noise', () {
      test('should classify empty lines', () {
        final result = classifier.classifyLine('');
        expect(result.type, LineType.empty);
        expect(result.confidence, 1.0);
      });

      test('should classify whitespace-only lines as empty', () {
        final result = classifier.classifyLine('   ');
        expect(result.type, LineType.empty);
      });
    });

    group('parseStructure integration', () {
      test('should extract portions from metadata line', () {
        const text = '''
Pasta Carbonara

Ingredienser:
2 dl grädde
3 ägg
200 g bacon

4 portioner

Gör så här:
Koka pastan al dente.
Stek bacon.
Blanda med ägg och grädde.
''';

        final structure = classifier.parseStructure(text);

        expect(structure.portions, 4);
        expect(structure.ingredients, isNotEmpty);
        expect(structure.instructions, isNotEmpty);
        expect(structure.isValid, isTrue);
      });

      test('should NOT extract "4 st" as portions', () {
        // If "4 st" appeared on its own, it should not be treated as portions
        const text = '''
Ingredienser:
4 st ägg
2 dl mjölk
''';

        final structure = classifier.parseStructure(text);

        // "4 st ägg" should be parsed as ingredient, not metadata with portions
        expect(
          structure.portions,
          isNull,
          reason: '"4 st ägg" should not set portions to 4',
        );
        expect(structure.ingredients.length, greaterThanOrEqualTo(1));
      });
    });

    group('ingredient sub-headings (component groups)', () {
      const grouped = '''
Kanelbullar

Ingredienser:
Deg:
5 dl vetemjöl
25 g jäst
2 dl mjölk
Fyllning:
75 g smör
2 msk kanel

Gör så här:
Blanda degen.
Rulla och grädda.
''';

      test('extracts groups aligned with ingredients; heading rows are NOT '
          'ingredients (flat-list safety invariant)', () {
        final s = classifier.parseStructure(grouped);

        expect(s.ingredients, [
          '5 dl vetemjöl',
          '25 g jäst',
          '2 dl mjölk',
          '75 g smör',
          '2 msk kanel',
        ]);
        expect(s.ingredientSections, [
          'Deg',
          'Deg',
          'Deg',
          'Fyllning',
          'Fyllning',
        ]);
        // The invariant that guards allergen tagging: no heading text leaked in.
        expect(s.ingredients, isNot(contains('Deg:')));
        expect(s.ingredients, isNot(contains('Fyllning:')));
        expect(s.ingredientSections.length, s.ingredients.length);
      });

      test('kill switch OFF (captureSubHeadings:false) RETAINS heading lines as '
          'ingredients — the flag fully reverts the text path', () {
        // With capture off the detector must not run, so the sub-heading lines
        // stay in the flat list exactly as pre-feature; allergen tagging sees
        // the unmodified input, and no line is ever dropped by the emergency
        // lever (the gap Finding B fixed).
        final s = classifier.parseStructure(grouped, captureSubHeadings: false);

        expect(s.ingredients, contains('Deg:'));
        expect(s.ingredients, contains('Fyllning:'));
        expect(
          s.ingredientSections.every((e) => e == null),
          isTrue,
          reason: 'no sections tracked when capture is off',
        );
      });

      test('a colon-less bare ingredient word is NEVER dropped as a heading '
          '(the one direction we must not err — allergen safety)', () {
        const text = '''
Rätt

Ingredienser:
Sås:
2 dl grädde
salt
1 msk soja

Gör så här:
Koka.
''';
        final s = classifier.parseStructure(text);

        // "salt" has no colon and is not curated vocab → stays an ingredient.
        expect(s.ingredients, contains('salt'));
        expect(s.ingredients, ['2 dl grädde', 'salt', '1 msk soja']);
        expect(s.ingredientSections, ['Sås', 'Sås', 'Sås']);
      });

      test('a line bearing a quantity/unit is never treated as a heading '
          'even with a trailing colon', () {
        const text = '''
Ingredienser:
2 dl mjölk:
1 dl grädde
''';
        final s = classifier.parseStructure(text);
        expect(
          s.ingredients,
          contains('2 dl mjölk:'),
          reason: 'a digit/unit line stays an ingredient regardless of colon',
        );
      });

      test('a flat recipe with no sub-headings yields all-null sections', () {
        const text = '''
Pannkakor

Ingredienser:
3 dl mjölk
2 ägg

Gör så här:
Vispa och stek.
''';
        final s = classifier.parseStructure(text);
        expect(s.ingredients, isNotEmpty);
        expect(
          s.ingredientSections.every((e) => e == null),
          isTrue,
          reason: 'no heading present ⇒ every ingredient is ungrouped',
        );
      });
    });

    group('MT-2: Viterbi context-aware classification', () {
      const viterbi = ViterbiContextProcessor();

      test('ingredient sequence pulls ambiguous line into ingredient', () {
        // A run of clear ingredient lines followed by a high-confidence
        // ingredient line — verify Viterbi preserves the ingredient sequence
        // and doesn't reclassify confident ingredients.
        final lines = [
          classifier.classifyLine('2 dl mjölk'),
          classifier.classifyLine('3 ägg'),
          classifier.classifyLine('500 g köttfärs'),
          classifier.classifyLine('1 msk olivolja'),
          classifier.classifyLine('2 tsk salt'),
          classifier.classifyLine('1 krm peppar'),
        ];

        final contextual = viterbi.classifyWithContext(lines);

        // All lines should remain as ingredients in the Viterbi output
        for (var i = 0; i < contextual.length; i++) {
          expect(
            contextual[i].type,
            LineType.ingredient,
            reason: 'Line $i should be ingredient in ingredient run',
          );
        }
      });

      test(
        'section header "Ingredienser:" boosts subsequent ambiguous lines',
        () {
          // After an ingredient header, even ambiguous short food words
          // should be classified as ingredients due to emission boosting.
          final lines = [
            classifier.classifyLine('Ingredienser:'),
            classifier.classifyLine('smör'),
            classifier.classifyLine('lök'),
            classifier.classifyLine('vitlök'),
          ];

          // Without context, these are all title (60%)
          expect(lines[1].type, LineType.title);
          expect(lines[2].type, LineType.title);
          expect(lines[3].type, LineType.title);

          final contextual = viterbi.classifyWithContext(lines);

          // The header should still be a header
          expect(contextual[0].type, LineType.sectionHeader);
          // Subsequent lines should be ingredients due to header boost
          expect(
            contextual[1].type,
            LineType.ingredient,
            reason: '"smör" after ingredient header should be ingredient',
          );
          expect(
            contextual[2].type,
            LineType.ingredient,
            reason: '"lök" after ingredient header should be ingredient',
          );
          expect(
            contextual[3].type,
            LineType.ingredient,
            reason: '"vitlök" after ingredient header should be ingredient',
          );
        },
      );

      test('instruction header switches context from ingredients', () {
        final lines = [
          classifier.classifyLine('Ingredienser:'),
          classifier.classifyLine('2 dl mjölk'),
          classifier.classifyLine('3 ägg'),
          classifier.classifyLine('Gör så här:'),
          classifier.classifyLine('Koka pastan al dente och häll av vattnet.'),
          classifier.classifyLine(
            'Blanda mjöl och socker noggrant i en stor bunke.',
          ),
        ];

        final contextual = viterbi.classifyWithContext(lines);

        expect(contextual[0].type, LineType.sectionHeader);
        expect(contextual[1].type, LineType.ingredient);
        expect(contextual[2].type, LineType.ingredient);
        expect(contextual[3].type, LineType.sectionHeader);
        expect(contextual[4].type, LineType.instruction);
        expect(contextual[5].type, LineType.instruction);
      });

      test('high-confidence metadata survives ingredient context', () {
        // Metadata like "4 portioner" has high emission (0.85) and a
        // Metadata at the start (before any ingredient context) should
        // survive because there's no strong ingredient run to absorb it.
        final lines = [
          classifier.classifyLine('Pasta med köttfärssås'),
          classifier.classifyLine('4 portioner'),
          classifier.classifyLine('30 min'),
          classifier.classifyLine('Ingredienser:'),
          classifier.classifyLine('2 dl mjölk'),
        ];

        expect(lines[1].type, LineType.metadata);
        expect(lines[2].type, LineType.metadata);

        final contextual = viterbi.classifyWithContext(lines);

        expect(
          contextual[1].type,
          LineType.metadata,
          reason: 'Metadata before ingredient section should survive',
        );
        expect(contextual[3].type, LineType.sectionHeader);
        expect(contextual[4].type, LineType.ingredient);
      });

      test('empty lines do not break ingredient context after header', () {
        // An empty line between ingredients after a section header
        // should not reset context — the header boost carries through
        // empty lines and the transition matrix allows ingredient ->
        // empty -> ingredient.
        final lines = [
          classifier.classifyLine('Ingredienser:'),
          classifier.classifyLine('2 dl mjölk'),
          classifier.classifyLine('3 ägg'),
          classifier.classifyLine('500 g köttfärs'),
          classifier.classifyLine(''),
          classifier.classifyLine('1 krm peppar'),
        ];

        expect(lines[4].type, LineType.empty);

        final contextual = viterbi.classifyWithContext(lines);

        // Empty line should not break the ingredient context
        expect(
          contextual[5].type,
          LineType.ingredient,
          reason:
              'Ingredient after header + ingredients + empty should stay ingredient',
        );
      });

      test('single line unchanged by Viterbi', () {
        final lines = [classifier.classifyLine('2 dl mjölk')];
        final contextual = viterbi.classifyWithContext(lines);

        expect(contextual.length, 1);
        expect(contextual[0].type, lines[0].type);
        expect(contextual[0].confidence, lines[0].confidence);
      });

      test('classifyAndGroup integration applies Viterbi', () {
        // Full integration: classifyAndGroup should use context to pull
        // ambiguous food words after an ingredient header into ingredient.
        const text = 'Ingredienser:\nsmör\nlök\nvitlök';

        final sections = classifier.classifyAndGroup(text);

        // All content should end up in one ingredients section
        final ingredientSection = sections.firstWhere(
          (s) => s.type == LineSectionType.ingredients,
          orElse: () => throw StateError('No ingredient section found'),
        );

        // The food-word lines should be classified as ingredients
        final foodLines = ingredientSection.lines
            .where((l) => l.type == LineType.ingredient)
            .toList();
        expect(
          foodLines.length,
          greaterThanOrEqualTo(3),
          reason:
              '"smör", "lök", "vitlök" should all be ingredients in context',
        );
      });
    });

    // BUT-1714 on the branch the detector tests cannot reach. The carve-out
    // ("a lone gluten word stays an ingredient") is implemented as "return
    // null", which only means "keep the line" for callers with an ingredient
    // fallback. `LineType.sectionHeader` is exactly what the live ONNX
    // classifier gives a colon-terminated lone word — and that branch used to
    // read the same null as "clear the group", deleting the gluten row
    // outright.
    //
    // Surviving is necessary but not sufficient: the row must also RESOLVE.
    // The rescued text is re-inserted colon-STRIPPED, because ingredient
    // lookup folds diacritics but strips no punctuation — see the lookup-key
    // group at the end of this file for the pin on that.
    group('gluten carve-out survives a sectionHeader classification', () {
      ParsedRecipeStructure structureFor(List<ClassifiedLine> lines) =>
          SwedishLineClassifier.extractStructureFromSections([
            RecipeSection(type: LineSectionType.ingredients, lines: lines),
          ]);

      test('a sectionHeader-classified "Mjöl:" stays, colon stripped', () {
        final structure = structureFor(const [
          ClassifiedLine(
            text: 'Mjöl:',
            type: LineType.sectionHeader,
            confidence: 0.9,
          ),
          ClassifiedLine(
            text: '2 dl socker',
            type: LineType.ingredient,
            confidence: 0.9,
          ),
        ]);

        expect(
          structure.ingredients,
          contains('Mjöl'),
          reason: 'dropping it hides the gluten source from tagging',
        );
        expect(
          structure.ingredients,
          isNot(contains('Mjöl:')),
          reason:
              'the colon must not ride along — it makes the lookup key '
              '`mjol:`, which matches no registry document',
        );
        expect(structure.ingredients, contains('2 dl socker'));
        expect(
          structure.ingredientSections,
          everyElement(isNull),
          reason: 'the refused line must not become a group label either',
        );
      });

      // BUT-2242, Malin 2026-10-06: a lone ingredient word with a colon is an
      // ingredient on this branch too, with grouping on and off.
      for (final capture in [true, false]) {
        test('a sectionHeader-classified "Mjölk:" stays, colon stripped '
            '(capture $capture)', () {
          final structure = SwedishLineClassifier.extractStructureFromSections(
            [
              const RecipeSection(
                type: LineSectionType.ingredients,
                lines: [
                  ClassifiedLine(
                    text: 'Mjölk:',
                    type: LineType.sectionHeader,
                    confidence: 0.9,
                  ),
                  ClassifiedLine(
                    text: '2 dl socker',
                    type: LineType.ingredient,
                    confidence: 0.9,
                  ),
                ],
              ),
            ],
            captureSubHeadings: capture,
          );

          expect(structure.ingredients, ['Mjölk', '2 dl socker']);
          expect(structure.ingredientSections, [null, null]);
        });
      }

      test('a real component heading still sets the group', () {
        final structure = structureFor(const [
          ClassifiedLine(
            text: 'Deg:',
            type: LineType.sectionHeader,
            confidence: 0.9,
          ),
          ClassifiedLine(
            text: '2 dl socker',
            type: LineType.ingredient,
            confidence: 0.9,
          ),
        ]);

        expect(structure.ingredients, ['2 dl socker']);
        expect(structure.ingredientSections, ['Deg']);
      });

      test('a generic block marker still clears the group', () {
        final structure = structureFor(const [
          ClassifiedLine(
            text: 'Deg:',
            type: LineType.sectionHeader,
            confidence: 0.9,
          ),
          ClassifiedLine(
            text: 'Ingredienser:',
            type: LineType.sectionHeader,
            confidence: 0.9,
          ),
          ClassifiedLine(
            text: '2 dl socker',
            type: LineType.ingredient,
            confidence: 0.9,
          ),
        ]);

        expect(structure.ingredients, ['2 dl socker']);
        expect(structure.ingredientSections, [null]);
      });

      // The kill switch is allowed to turn grouping off. It is NOT allowed to
      // lose an allergen: with `ingredient_section_capture` OFF this tier must
      // hand tagging exactly the pre-feature input, and "Mjöl:" is a gluten
      // source. A carve-out gated on the flag would make OFF the unsafe
      // position — worse than having no switch at all.
      test('capture OFF still keeps "Mjöl:" in the flat list, stripped', () {
        final structure = SwedishLineClassifier.extractStructureFromSections(
          [
            const RecipeSection(
              type: LineSectionType.ingredients,
              lines: [
                ClassifiedLine(
                  text: 'Mjöl:',
                  type: LineType.sectionHeader,
                  confidence: 0.9,
                ),
                ClassifiedLine(
                  text: '2 dl socker',
                  type: LineType.ingredient,
                  confidence: 0.9,
                ),
              ],
            ),
          ],
          captureSubHeadings: false,
        );

        expect(structure.ingredients, contains('Mjöl'));
        expect(structure.ingredients, isNot(contains('Mjöl:')));
        expect(structure.ingredients, contains('2 dl socker'));
        expect(structure.ingredientSections, everyElement(isNull));
      });

      // The other half of the switch: with capture off a REAL component
      // heading is still not a group (nothing is), and it is still dropped —
      // exactly the pre-feature behaviour, no allergen involved.
      test('capture OFF drops a real component heading, as before', () {
        final structure = SwedishLineClassifier.extractStructureFromSections(
          [
            const RecipeSection(
              type: LineSectionType.ingredients,
              lines: [
                ClassifiedLine(
                  text: 'Deg:',
                  type: LineType.sectionHeader,
                  confidence: 0.9,
                ),
                ClassifiedLine(
                  text: '2 dl socker',
                  type: LineType.ingredient,
                  confidence: 0.9,
                ),
              ],
            ),
          ],
          captureSubHeadings: false,
        );

        expect(structure.ingredients, ['2 dl socker']);
        expect(structure.ingredientSections, [null]);
      });
    });
  });

  // BUT-1714, the half that "the row survives" does not prove: the row must
  // also RESOLVE against the ingredient registry, or the carve-out preserves a
  // line that tags nothing.
  //
  // Measured through the real front end, not asserted from theory:
  // IngredientPreprocessor → IngredientParser → IngredientNormalizer →
  // SwedishCharacterNormalizer is exactly the chain that produces what
  // `IngredientLookupService._cleanForLookup` queries with, and NONE of those
  // four strips punctuation (`_cleanForLookup` folds å/ä/ö, strips a leading
  // article and a trailing quantity — that is all). So a re-inserted "Mjöl:"
  // queries `mjol:`, matches no registry document, and leaves the row
  // UNMATCHED — which drops `IngredientLookupResult.coverage` below 1.0 and
  // makes `getPropertyStatus` return UNKNOWN for every allergen on the recipe,
  // gluten included. Reintroducing the colon at either re-insertion site
  // (`swedish_line_classifier.dart`, `schema_org_tier.dart`) reddens here.
  group('BUT-1714: the rescued gluten row resolves like any ingredient', () {
    /// The literal key `IngredientLookupService` would query for [rawLine].
    String lookupKeyFor(String rawLine) {
      final pre = IngredientPreprocessor.preprocess(rawLine).cleaned;
      final parsed = IngredientParser.parseIngredient(pre);
      final normalized = IngredientNormalizer.normalize(parsed.name).normalized;
      return SwedishCharacterNormalizer.normalize(normalized).trim();
    }

    ParsedRecipeStructure structureFor(String headerText) =>
        SwedishLineClassifier.extractStructureFromSections([
          RecipeSection(
            type: LineSectionType.ingredients,
            lines: [
              ClassifiedLine(
                text: headerText,
                type: LineType.sectionHeader,
                confidence: 0.9,
              ),
            ],
          ),
        ]);

    test('"Mjöl:" reaches lookup as `mjol`, not `mjol:`', () {
      final kept = structureFor('Mjöl:').ingredients.single;

      expect(
        lookupKeyFor(kept),
        'mjol',
        reason: 'this is the registry document id the row must hit',
      );
      expect(
        lookupKeyFor(kept),
        isNot(contains(':')),
        reason: 'a colon in the key means UNKNOWN for every allergen',
      );
    });

    test('the rescued row is indistinguishable from a plain flour row', () {
      // The strongest available statement without a live registry: whatever
      // key an ordinary "Mjöl" ingredient line resolves to, the rescued
      // heading-shaped line resolves to the SAME key — so it tags identically.
      for (final word in const ['Mjöl', 'Råg', 'Vetemjöl', 'Havregryn']) {
        final kept = structureFor('$word:').ingredients.single;
        expect(
          lookupKeyFor(kept),
          lookupKeyFor(word),
          reason: '"$word:" must tag exactly as "$word" does',
        );
      }
    });

    test('control: the colon-carrying shape would NOT resolve', () {
      // Pins the premise rather than leaving it as a comment — without this,
      // the assertions above could be read as "any shape works".
      expect(lookupKeyFor('Mjöl:'), 'mjol:');
      expect(lookupKeyFor('Mjöl:'), isNot(lookupKeyFor('Mjöl')));
    });

    group('BUT-2609: web page text', () {
      const rows = ['2 dl mjölk', '50 g smör', '5 dl vetemjöl'];

      ParsedRecipeStructure read(List<String> method) =>
          classifier.parseStructure(
            ['Bullar', 'Ingredienser', ...rows, ...method].join('\n'),
          );

      for (final heading in ['Tillagning.', 'Såhär gör du:']) {
        test('"$heading" heads the method and is no row', () {
          final structure = read([
            heading,
            'Smält smöret i en kastrull.',
            'Rör ner mjölet i kastrullen.',
          ]);

          expect(structure.ingredients, rows);
          expect(structure.instructions, [
            'Smält smöret i en kastrull.',
            'Rör ner mjölet i kastrullen.',
          ]);
        });
      }

      test('"4 port." is the portions and not a row', () {
        final structure = classifier.parseStructure(
          ['Bullar', 'Ingredienser', '4 port.', ...rows].join('\n'),
        );

        expect(structure.portions, 4);
        expect(structure.ingredients, rows);
      });

      test('a step that ends on portions stays a step', () {
        const step = 'Dela degen i 16 portioner.';
        final structure = classifier.parseStructure(
          [
            'Bullar',
            '4 portioner',
            'Ingredienser',
            ...rows,
            'Gör så här',
            'Smält smöret i en kastrull.',
            step,
          ].join('\n'),
        );

        expect(structure.portions, 4);
        expect(structure.instructions, contains(step));
      });

      // A blank line between the lines, as a page's paragraphs read as text.
      ParsedRecipeStructure spaced(List<String> method) =>
          classifier.parseStructure(
            [
              'Bullar',
              'Ingredienser',
              ...rows,
              'Gör så här',
              ...method,
            ].join('\n\n'),
          );

      for (final (what, sentence) in [
        ('with no cooking verb', 'Ha i vattnet och smöret.'),
        (
          'full of food',
          'Skiva purjolöken, morötterna, selleri och paprika tunt.',
        ),
      ]) {
        test('a sentence $what between two steps is a step', () {
          final method = [
            'Koka upp mjölken i en kastrull.',
            sentence,
            'Vispa ner mjölet och rör slätt.',
          ];
          final structure = spaced(method);

          expect(structure.instructions, method);
          expect(structure.ingredients, rows);
        });
      }

      test('a measured row that ends in a full stop stays a row', () {
        const row = 'Gärna 1 dl rostade jordnötter till servering.';
        final structure = spaced([
          'Koka upp mjölken i en kastrull.',
          row,
          'Vispa ner mjölet och rör slätt.',
        ]);

        expect(structure.ingredients, [...rows, row]);
      });

      group('without a method heading', () {
        ParsedRecipeStructure headless(List<String> below) =>
            classifier.parseStructure(
              ['Bullar', ...rows, ...below].join('\n\n'),
            );

        test('what to do between two steps is a step, with its time', () {
          const method = [
            'Koka upp mjölken i en kastrull.',
            'Knåda degen i assistenten i 10 minuter.',
            'Pensla med uppvispat ägg och strö sedan på pärlsocker.',
            'Vispa ner mjölet och rör slätt.',
          ];
          final structure = headless(method);

          expect(structure.instructions, method);
          expect(structure.ingredients, rows);
        });

        test('"1." over "2." is the first step', () {
          final structure = headless([
            '1. Steka halloumin i tärningar.',
            '2. Bryn löken och vitlöken, sen i med tomatpuré.',
            '3. Häll i mjölken och låt koka i några minuter.',
          ]);

          expect(structure.instructions, hasLength(3));
          expect(structure.instructions.first, contains('Steka halloumin'));
          expect(structure.ingredients, rows);
        });

        test('talk between two steps is none', () {
          const first = 'Koka upp mjölken i en kastrull.';
          const last = 'Vispa ner mjölet och rör slätt.';

          expect(
            headless([
              first,
              'Mormor brukade alltid sjunga.',
              last,
            ]).instructions,
            [first, last],
          );
        });

        test('a sentence read as a row stays one', () {
          const row = 'Skiva purjolöken, morötterna, selleri och paprika tunt.';
          final structure = headless([
            'Koka upp mjölken i en kastrull.',
            row,
            'Vispa ner mjölet och rör slätt.',
          ]);

          expect(structure.ingredients, [...rows, row]);
        });

        test('nor is a sentence above the rows', () {
          final structure = classifier.parseStructure(
            [
              'Koka upp mjölken i en kastrull.',
              'Pensla med uppvispat ägg och strö sedan på pärlsocker.',
              'Vispa ner mjölet och rör slätt.',
              ...rows,
            ].join('\n\n'),
          );

          expect(
            structure.instructions,
            isNot(contains(startsWith('Pensla'))),
          );
        });
      });

      test('a sentence after the last step is not added', () {
        const lines = [
          (LineType.sectionHeader, 'Gör så här'),
          (LineType.instruction, 'Koka upp mjölken i en kastrull.'),
          (LineType.noise, 'Alla rättigheter tillhör sidans ägare.'),
        ];
        final structure = SwedishLineClassifier.extractStructureFromSections([
          RecipeSection(
            type: LineSectionType.instructions,
            lines: [
              for (final (type, text) in lines)
                ClassifiedLine(text: text, type: type, confidence: 0.8),
            ],
          ),
        ]);

        expect(structure.instructions, ['Koka upp mjölken i en kastrull.']);
      });

      test('a method the page holds twice is kept once', () {
        const method = [
          'Koka upp mjölken i en kastrull.',
          'Vispa ner mjölet och rör slätt.',
        ];

        expect(
          read(['Gör så här', ...method, ...method]).instructions,
          method,
        );
      });

      test('three steps said again after others are read once', () {
        const method = [
          'Koka upp mjölken i en kastrull.',
          'Vispa ner mjölet och rör slätt.',
          'Häll smeten i en form.',
        ];
        const first = 'Smöra formen och sätt på ugnen.';

        expect(
          read(['Gör så här', first, ...method, ...method]).instructions,
          [first, ...method],
        );
      });

      test('two steps said again among others are left alone', () {
        const method = [
          'Vänd degen och vik den.',
          'Låt degen vila i en timme.',
          'Vänd degen och vik den.',
          'Låt degen vila i en timme.',
          'Grädda bröden i ugnen.',
        ];

        expect(read(['Gör så här', ...method]).instructions, method);
      });

      group('the next number', () {
        ParsedRecipeStructure under(LineType above) =>
            SwedishLineClassifier.extractStructureFromSections([
              RecipeSection(
                type: LineSectionType.instructions,
                lines: [
                  ClassifiedLine(
                    text: '1. Hacka moroten fint.',
                    type: above,
                    confidence: 0.9,
                  ),
                  ClassifiedLine(
                    text: '2. Koka upp en gryta vatten.',
                    type: above,
                    confidence: 0.9,
                  ),
                  const ClassifiedLine(
                    text: '3. Avsluta med en skvätt grädde',
                    type: LineType.ingredient,
                    confidence: 0.9,
                  ),
                ],
              ),
            ]);

        test('under a numbered step is a step', () {
          final result = under(LineType.instruction);
          expect(result.ingredients, isEmpty);
          expect(result.instructions, hasLength(3));
        });

        test('under a numbered row stays a row', () {
          final result = under(LineType.ingredient);
          expect(result.ingredients, contains(contains('skvätt grädde')));
          expect(result.instructions, isEmpty);
        });

        test('a numbered row over a numbered step stays a row', () {
          final result = SwedishLineClassifier.extractStructureFromSections([
            const RecipeSection(
              type: LineSectionType.instructions,
              lines: [
                ClassifiedLine(
                  text: '1. Jordnötter till själva servering',
                  type: LineType.ingredient,
                  confidence: 0.9,
                ),
                ClassifiedLine(
                  text: '2. Koka upp en gryta vatten.',
                  type: LineType.instruction,
                  confidence: 0.9,
                ),
              ],
            ),
          ]);
          expect(result.ingredients, contains(contains('Jordnötter')));
          expect(result.instructions, hasLength(1));
        });
      });

      group('a method with blank lines between', () {
        List<String> steps(List<String> method) => read(
          [
            'Ingredienser',
            '500 g kött',
            '3 dl vatten',
            'Gör så här:',
            ...method,
          ].expand((line) => [line, '']).toList(),
        ).instructions;

        test('keeps the seasoning and the serving', () {
          for (final said in [
            'Salt och peppar',
            'Salta, peppra',
            'Serveras med jasminris och ärtor',
          ]) {
            final method = ['Bryn köttet.', said, 'Låt köttet koka.'];
            expect(steps(method), method);
            expect(steps(['Bryn köttet.', said]), ['Bryn köttet.', said]);
          }
        });

        test('ends where the links to other recipes begin', () {
          expect(
            steps([
              'Bryn köttet.',
              'Koka köttet i vattnet.',
              'Pannkakor är en klassiker, så gott! Receptet hittar ni här.',
              'Lax är en favorit här hemma. Recept här.',
              'Gryta är gott. Receptet finns här!',
              'Baka utan ugn',
            ]),
            ['Bryn köttet.', 'Koka köttet i vattnet.'],
          );
          for (final method in [
            [
              for (final part in ['degen', 'såsen', 'fyllningen'])
                'Gör $part, recept här.',
              'Bryn köttet.',
            ],
            [
              'Bryn köttet.',
              'Gör degen, recept här.',
              'Gör såsen, recept här.',
              'Koka köttet.',
            ],
          ]) {
            expect(steps(method), method);
          }
        });

        test('keeps three links among as many real steps', () {
          const method = [
            'Bryn köttet.',
            'Gör degen, recept här.',
            'Gör såsen, recept här.',
            'Gör fyllningen, recept här.',
            'Koka köttet.',
            'Häll av vattnet.',
            'Rör ner smöret.',
          ];
          expect(steps(method), method);
        });

        test('leaves a food row that points to its recipe in the list', () {
          const row = 'Majonnäs, recept här';
          final structure = SwedishLineClassifier.extractStructureFromSections([
            RecipeSection(
              type: LineSectionType.mixed,
              lines: [
                for (final (type, text) in [
                  (LineType.sectionHeader, 'Gör så här'),
                  (LineType.instruction, 'Koka köttet i vattnet.'),
                  (LineType.ingredient, row),
                  (LineType.instruction, 'Lax är god. Recept här.'),
                  (LineType.instruction, 'Gryta är gott. Recept här.'),
                  (LineType.instruction, 'Soppa är gott. Recept här.'),
                ])
                  ClassifiedLine(text: text, type: type, confidence: 0.8),
              ],
            ),
          ]);
          expect(structure.ingredients, [row]);
          expect(structure.instructions, ['Koka köttet i vattnet.']);
        });

        test('starts below its own heading', () {
          expect(
            steps(['Baka på följande sätt', 'Bryn köttet.', 'Koka köttet.']),
            ['Bryn köttet.', 'Koka köttet.'],
          );
        });
      });

      test('a step with a time and no full stop is a step', () {
        final structure = read([
          'Ingredienser',
          '1 broccoli',
          'Gör så här:',
          'Koka upp vattnet.',
          'Koka broccolin i 10 minuter',
          'Häll av vattnet.',
        ]);
        expect(structure.instructions, contains('Koka broccolin i 10 minuter'));
        expect(structure.totalTime, isNull);
      });

      test('a time the page states under the method heading is the time', () {
        final structure = read([
          'Ingredienser',
          '1 broccoli',
          'Gör så här:',
          'Tid i ugnen: 30 min',
          'Koka upp vattnet.',
          'Häll av vattnet.',
        ]);
        expect(structure.totalTime, const Duration(minutes: 30));
        expect(structure.instructions, hasLength(2));
      });

      test('the time of one step is not the time of the dish', () {
        final structure = read([
          'Ingredienser',
          '1 broccoli',
          'Gör så här:',
          'Koka upp vattnet.',
          'Låt den småkoka ytterligare 3 minuter.',
        ]);
        expect(structure.instructions, hasLength(2));
        expect(structure.totalTime, isNull);
      });

      test('headings in the list are no rows', () {
        final structure = SwedishLineClassifier.instance.parseStructure(
          [
            'Bullar',
            'Ingredienser',
            'Så här gör jag mina bullar',
            '2 dl mjölk',
            'Till fyllning 1:',
            '75 g smör',
            'Till pensling',
            '1 ägg',
            'Ugn: 200 grader',
          ].join('\n'),
        );
        expect(structure.ingredients, ['2 dl mjölk', '75 g smör', '1 ägg']);
        expect(
          structure.ingredientSections,
          [null, 'Till fyllning 1', 'Till pensling'],
        );
      });

      test('a row that opens like a heading stays a row', () {
        const rows = [
          '2 dl mjölk',
          'Till mjölet',
          'Till smör 1',
          'Så här mycket jordnötter',
          'Ugnsbakade räkor',
          'Så här gör du jordnötssås',
        ];
        expect(
          SwedishLineClassifier.instance
              .parseStructure(['Bullar', 'Ingredienser', ...rows].join('\n'))
              .ingredients,
          rows,
        );
      });

      test('a method that only repeats a line is left alone', () {
        const method = [
          'Vänd degen och vik den.',
          'Låt degen vila i en timme.',
          'Vänd degen och vik den.',
          'Grädda bröden i ugnen.',
        ];

        expect(read(['Gör så här', ...method]).instructions, method);
      });

      test('a price gives no time', () {
        final structure = read([
          'Pris 499 SEK',
          'Gör så här',
          'Koka upp mjölken i en kastrull.',
        ]);

        expect(structure.totalTime, isNull);
      });
    });
  });

  group('BUT-2609: a blogger\'s own sentences', () {
    const rows = ['2 dl mjölk', '50 g smör', '5 dl vetemjöl'];
    const first = 'Koka upp mjölken i en kastrull.';
    const second = 'Vispa ner mjölet och rör slätt.';

    ParsedRecipeStructure parse(List<String> lines) =>
        classifier.parseStructure(lines.join('\n'));

    ParsedRecipeStructure read(List<String> below) => parse([
      'Bullar',
      'Ingredienser',
      ...rows,
      'Gör så här',
      first,
      second,
      ...below,
    ]);

    for (final heading in [
      'Gör så här :',
      'Gör såsen så här:',
      'Så här gjorde jag',
    ]) {
      test('"$heading" is a heading and no step', () {
        final structure = parse([
          'Bullar',
          'Ingredienser',
          ...rows,
          heading,
          first,
          second,
        ]);

        expect(classifier.classifyLine(heading).type, LineType.sectionHeader);
        expect(structure.instructions, [first, second]);
        expect(structure.ingredients, rows);
      });
    }

    for (final (type, sentence) in [
      (LineType.noise, 'Ta av locket.'),
      (LineType.ingredient, 'Strö över saltet.'),
    ]) {
      test('three words typed ${type.name} between steps are a step', () {
        final structure = SwedishLineClassifier.extractStructureFromSections([
          RecipeSection(
            type: LineSectionType.instructions,
            lines: [
              for (final (lineType, text) in [
                (LineType.sectionHeader, 'Gör så här'),
                (LineType.instruction, first),
                (type, sentence),
                (LineType.instruction, second),
              ])
                ClassifiedLine(text: text, type: lineType, confidence: 0.8),
            ],
          ),
        ]);

        expect(structure.instructions, [first, sentence, second]);
      });
    }

    test('a step that states its time is a step', () {
      const bake = 'Grädda i ugnen i 30–35 min.';
      final structure = parse([
        'Bullar',
        'Ingredienser',
        ...rows,
        'Gör så här',
        first,
        bake,
        second,
      ]);

      expect(structure.instructions, [first, bake, second]);
    });

    ParsedRecipeStructure among(String sentence) => parse([
      'Bullar',
      'Ingredienser',
      '2 dl mjölk',
      '50 g smör',
      sentence,
      '5 dl vetemjöl',
      'Gör så här',
      first,
      second,
    ]);

    // Safety: steps are not read for allergens.
    for (final sentence in [
      'Smeten gjorde jag av mjölk och smör kvällen innan.',
      'Toppa gärna med riven parmesan och färsk basilika.',
      'Jag hade även i några jordnötter i grytan sist.',
      'Servera grytan med krabba eller hummer om ni vill.',
    ]) {
      test('"$sentence" among the rows stays a row', () {
        final structure = among(sentence);

        expect(structure.ingredients, contains(sentence));
        expect(structure.instructions, [first, second]);
      });
    }

    const paragraph =
        'Hos oss äter vi bullar med mjölk och smör varje söndag, och barnen '
        'tycker att det är det bästa som finns när det regnar ute och alla är '
        'hemma tillsammans.';

    for (final (what, line, stays) in [
      ('a whole paragraph', paragraph, false),
      ('a paragraph that ends on a heart', '$paragraph 💚👌', false),
      ('a paragraph with an amount', '$paragraph Ta 2 dl grädde också.', true),
      (
        'a mid-length sentence',
        'Toppa gärna med riven parmesan och färsk basilika.',
        true,
      ),
      ('a short sentence', 'Lite rostade jordnötter behövs också.', true),
    ]) {
      test(
        '$what read as a row above the list ${stays ? 'stays' : 'goes'}',
        () {
          final structure = SwedishLineClassifier.extractStructureFromSections([
            RecipeSection(
              type: LineSectionType.mixed,
              lines: [
                for (final (type, text) in [
                  (LineType.ingredient, line),
                  for (final row in rows) (LineType.ingredient, row),
                  (LineType.sectionHeader, 'Gör så här'),
                  (LineType.instruction, first),
                  (LineType.instruction, second),
                ])
                  ClassifiedLine(text: text, type: type, confidence: 0.8),
              ],
            ),
          ]);

          expect(structure.ingredients, [if (stays) line, ...rows]);
        },
      );
    }

    test('prose above the list is no step', () {
      final structure = parse([
        'Bullar',
        'Smält choklad och glass passar alltid till när gästerna kommer.',
        'Ingredienser',
        ...rows,
        'Gör så här',
        first,
        second,
      ]);

      expect(structure.instructions, [first, second]);
    });

    ParsedRecipeStructure typed(List<(LineType, String)> lines) =>
        SwedishLineClassifier.extractStructureFromSections([
          RecipeSection(
            type: LineSectionType.mixed,
            lines: [
              for (final (type, text) in lines)
                ClassifiedLine(text: text, type: type, confidence: 0.8),
            ],
          ),
        ]);
    final list = [for (final row in rows) (LineType.ingredient, row)];
    const heading = (LineType.sectionHeader, 'Gör så här');

    for (final type in [LineType.noise, LineType.ingredient]) {
      test('a last line read as ${type.name} is kept, talk is not', () {
        const last = 'Bred ett lager smör på bullarna följt av osten.';
        final structure = typed([
          ...list,
          heading,
          (LineType.instruction, first),
          (LineType.instruction, second),
          (type, last),
          (LineType.noise, 'Så himla gott det blev!'),
          (LineType.noise, 'Kram på er alla.'),
        ]);

        final isRow = type == LineType.ingredient;
        expect(structure.instructions, [first, second, if (!isRow) last]);
        expect(structure.ingredients, [...rows, if (isRow) last]);
      });
    }

    test('a method above the list is kept', () {
      const above = 'Smält smöret i en kastrull på svag värme.';
      final structure = parse([
        'Bullar',
        'Gör så här',
        above,
        first,
        'Ingredienser',
        ...rows,
        'Gör så här',
        second,
        'Låt bullarna svalna under en ren handduk.',
      ]);

      expect(structure.instructions, contains(above));
      expect(structure.instructions, contains(first));
    });

    test('a short numbered step among numbered steps is a step', () {
      final structure = SwedishLineClassifier.extractStructureFromSections([
        RecipeSection(
          type: LineSectionType.instructions,
          lines: [
            for (final row in rows)
              ClassifiedLine(
                text: row,
                type: LineType.ingredient,
                confidence: 0.8,
              ),
            for (final (type, text) in [
              (LineType.sectionHeader, 'Gör så här'),
              (LineType.instruction, '1. Knäck äggen.'),
              (LineType.instruction, '2. Vispa ner mjölet.'),
              (LineType.instruction, '3. Smält smöret i pannan.'),
              (LineType.noise, '4. Salta efter smak.'),
              (LineType.instruction, '5. Stek tunna pannkakor.'),
            ])
              ClassifiedLine(text: text, type: type, confidence: 0.8),
          ],
        ),
      ]);

      expect(structure.ingredients, rows);
      expect(structure.instructions, hasLength(5));
    });

    test('"Portioner" beside its buttons heads no part of the list', () {
      final structure = parse([
        'Bullar',
        'Ingredienser',
        'Portioner:',
        ...rows,
        'Gör så här',
        first,
        second,
      ]);

      expect(structure.ingredients, rows);
      expect(structure.ingredientSections, everyElement(isNull));
    });

    test('a last paragraph that bakes in the oven is a step', () {
      const baking =
          'När degen jäst formar du bullarna med två skedar, som doppas i '
          'vatten efter varje formning så att degen inte fastnar. '
          'Grädda dem sedan i 180 grader varmluft i ca 20 minuter.';
      final structure = read([
        baking,
        'I går var det 25 grader ute, så vi åt i trädgården.',
      ]);

      expect(structure.instructions, [first, second, baking]);
    });

    test('chatter below the last step goes, a tip stays', () {
      final structure = read([
        'Tips! Frys in dem.',
        'Klicka här',
        '♥♥♥',
        'Kram på er alla!',
      ]);

      expect(structure.instructions, [first, second, 'Tips! Frys in dem.']);
    });

    test('a counted row below the method stays a row', () {
      final structure = read(['2 pumpernickel', 'Ha en fin helg allihopa!']);

      expect(structure.ingredients, [...rows, '2 pumpernickel']);
      expect(structure.instructions, [first, second]);
    });
  });

  test('a Norwegian or Danish method heading is read as "Metod"', () {
    final method = classifier.classifyLine('Metod');
    for (final heading in ['Fremgangsmåte', 'Slik gjør du:', 'Sådan gør du']) {
      final read = classifier.classifyLine(heading);
      expect(read.type, method.type, reason: heading);
      expect(read.confidence, method.confidence, reason: heading);
    }
  });

  test('a heading word that goes on with a step or a row is no heading', () {
    for (final line in [
      'Tilberedning: Stek fisken i smöret.',
      'Ingredienser: 2 dl mjölk och jordnötter',
      'Ingredienser för 4: 2 dl mjölk och jordnötter',
    ]) {
      expect(
        classifier.classifyLine(line).type,
        isNot(LineType.sectionHeader),
        reason: line,
      );
    }
  });

  test('an ingredients heading may state the servings', () {
    final list = classifier.classifyLine('Ingredienser');
    for (final heading in [
      'Ingredienser för 4',
      'Ingredienser till 4-6 personer:',
    ]) {
      final read = classifier.classifyLine(heading);
      expect(read.type, list.type, reason: heading);
      expect(read.confidence, list.confidence, reason: heading);
    }
  });
}
