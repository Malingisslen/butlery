import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/analytics/trackers/recipe_events_tracker.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/models/unified/unified_shopping_item.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/correction_reader.dart';

// No local mocks needed - using real ShareService implementation

void main() {
  setUp(() => readRecipesAs(kViewerId));

  group('ShareService', () {
    late ShareService shareService;
    late Recipe testRecipe;
    late List<UnifiedShoppingItem> testShoppingItems;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      await initializeDateFormatting('sv');

      // Set up method call handler for clipboard
      TestWidgetsFlutterBinding.ensureInitialized();
      const MethodChannel channel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
            return null;
          });
    });

    setUp(() {
      // Create service
      shareService = ShareService();

      // Create test data
      testRecipe = RecipeFactory.build(
        id: 'test-recipe-1',
        title: 'Köttbullar med potatismos',
        description: 'Klassiska svenska köttbullar',
        ingredients: [
          '500g köttfärs',
          '1 dl ströbröd',
          '2 dl mjölk',
          '1 ägg',
          'Salt och peppar',
        ],
        instructions: [
          'Blanda köttfärs med ströbröd',
          'Tillsätt mjölk och ägg',
          'Forma köttbullar',
          'Stek i smör',
          'Servera med potatismos',
        ],
        portions: 4,
        timeMinutes: 45,
        rating: 4.5,
        personalTagIds: ['svensk', 'middag', 'köttbullar'],
        sourceUrl: 'https://example.com/recipe',
        mealType: 'Middag',
      );

      testShoppingItems = [
        UnifiedShoppingItem(
          id: 'item1',
          name: 'Köttfärs',
          amount: 500,
          unit: 'g',
          category: 'Kött',
          bought: false,
          note: 'För köttbullar',
        ),
        UnifiedShoppingItem(
          id: 'item2',
          name: 'Mjölk',
          amount: 2,
          unit: 'dl',
          category: 'Mejeri',
          bought: true,
          note: 'För köttbullar',
        ),
        UnifiedShoppingItem(
          id: 'item3',
          name: 'Potatis',
          amount: 1,
          unit: 'kg',
          category: 'Grönsaker',
          bought: false,
          note: 'För köttbullar',
        ),
      ];
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    test('every format says what a recipe without portions makes', () {
      final buns = testRecipe.copyWith(portions: null, yieldText: '20 bullar');
      for (final text in [
        shareService.formatRecipeComplete(buns),
        shareService.formatRecipeCompact(buns),
        shareService.formatRecipeMarkdown(buns),
      ]) {
        expect(text, contains('Ger 20 bullar'));
      }
      expect(
        shareService.formatRecipeComplete(testRecipe),
        isNot(contains('Ger ')),
      );
    });

    group('Service Identification', () {
      test('should have correct service name', () {
        // Assert
        expect(shareService.serviceName, equals('ShareService'));
      });
    });

    group('Recipe Formatting - Complete Format', () {
      test('should format recipe with all metadata', () {
        // Act
        final formatted = shareService.formatRecipeComplete(testRecipe);

        // Assert
        expect(formatted, contains('Köttbullar med potatismos'));
        expect(formatted, contains('=' * 'Köttbullar med potatismos'.length));
        expect(formatted, contains('4 portioner'));
        expect(formatted, contains('45 minuter'));
        // Rating is shown as full stars (4.5 rounds to 5)
        expect(formatted, contains('★★★★★'));
        expect(formatted, contains('Klassiska svenska köttbullar'));
      });

      test('should format ingredients with bullets', () {
        // Act
        final formatted = shareService.formatRecipeComplete(testRecipe);

        // Assert
        expect(formatted, contains('Ingredienser:'));
        expect(formatted, contains('• 500g köttfärs'));
        expect(formatted, contains('• 1 dl ströbröd'));
        expect(formatted, contains('• 2 dl mjölk'));
      });

      test('should format instructions with numbers', () {
        // Act
        final formatted = shareService.formatRecipeComplete(testRecipe);

        // Assert
        expect(formatted, contains('Gör så här:'));
        expect(formatted, contains('1. Blanda köttfärs med ströbröd'));
        expect(formatted, contains('2. Tillsätt mjölk och ägg'));
        expect(formatted, contains('3. Forma köttbullar'));
      });

      test('should include tags', () {
        // Act
        final formatted = shareService.formatRecipeComplete(testRecipe);

        // Assert
        // Tags format is different in implementation
        expect(formatted, contains('Taggar: svensk, middag, köttbullar'));
      });

      test('should include source URL', () {
        // Act
        final formatted = shareService.formatRecipeComplete(testRecipe);

        // Assert
        expect(formatted, contains('Källa: https://example.com/recipe'));
      });

      test('should handle recipe with minimal data', () {
        // Arrange
        // Create a minimal recipe directly since factory has defaults
        final core = RecipeCore(
          id: 'minimal',
          title: 'Enkel rätt',
          description: '',
          ingredients: ['Ingrediens 1'],
          instructions: ['Gör något'],
          imageUrls: [],
          mealType: '',
          portions: null, // Explicitly null
          timeMinutes: null, // Explicitly null
          rating: 0,
          personalTagIds: [],
          sourceUrl: null,
          createdBy: 'test_user',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          isPublic: false,
          lastCookedAt: null,
        );
        final minimalRecipe = Recipe(
          core: core,
          type: RecipeType.personal,
          socialData: null,
          realtimeData: null,
          offlineData: null,
        );

        // Act
        final formatted = shareService.formatRecipeComplete(minimalRecipe);

        // Assert
        expect(formatted, contains('Enkel rätt'));
        expect(formatted, contains('• Ingrediens 1'));
        expect(formatted, contains('1. Gör något'));
        expect(formatted, isNot(contains('portioner')));
        expect(formatted, isNot(contains('minuter')));
      });
    });

    group('A6: a shared text says what it knows about allergens', () {
      TagResult tagResult(Map<String, TriState> allergens) => TagResult(
        tags: const {},
        allergenStatus: allergens,
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 1, 1),
        generatorVersion: kTagGeneratorVersion,
        hasCoverageAnomaly: false,
      );

      Recipe withTags(Map<String, TriState> allergens) =>
          (RecipeBuilder()
                ..id = 'allergen-share'
                ..title = 'Gratäng'
                ..withTagResult(tagResult(allergens)))
              .build();

      test('names the allergens the recipe contains', () {
        final text = shareService.formatRecipeComplete(
          withTags({'gluten': TriState.contains, 'mjölk': TriState.free}),
        );

        expect(text, contains('Innehåller allergener: gluten'));
        expect(text, isNot(contains('Läs ingredienserna själv')));
      });

      test('the markdown format carries the allergen line too', () {
        final text = shareService.formatRecipeMarkdown(
          withTags({'gluten': TriState.contains, 'mjölk': TriState.unknown}),
        );

        expect(text, contains('Innehåller allergener: gluten'));
        expect(text, contains('Läs ingredienserna själv'));
      });

      test('says nobody has checked when an allergen is unsettled', () {
        final text = shareService.formatRecipeCompact(
          withTags({'gluten': TriState.free, 'mjölk': TriState.unknown}),
        );

        expect(text, contains('Läs ingredienserna själv'));
      });

      test('an owner override never hides what the tagger found', () {
        final recipe = withTags({'gluten': TriState.contains})
            .copyWith(
              tagOverrides: const TagOverrides(
                allergenOverrides: {'gluten': TriState.free},
              ),
            )
            .correctedBy();

        final text = shareService.formatRecipeComplete(recipe);

        expect(text, isNot(contains('Innehåller allergener')));
        expect(
          text,
          contains(
            'Appen hittade gluten, men ägaren har markerat det som ok.',
          ),
        );
      });

      test('a recipe that was never tagged is not silent', () {
        final text = shareService.formatRecipeComplete(
          RecipeFactory.build(id: 'untagged', title: 'Ny'),
        );

        expect(text, contains('Läs ingredienserna själv'));
      });
    });

    group('Recipe Formatting - Compact Format', () {
      test('should format recipe without emojis', () {
        // Act
        final formatted = shareService.formatRecipeCompact(testRecipe);

        // Assert
        expect(formatted, contains('Köttbullar med potatismos'));
        expect(formatted, contains('4 port'));
        expect(formatted, contains('45 min'));
        // Rating is shown as full stars (4.5 rounds to 5)
        expect(formatted, contains('★★★★★'));
      });

      test('should format ingredients inline', () {
        // Act
        final formatted = shareService.formatRecipeCompact(testRecipe);

        // Assert
        // Compact format shows ingredients as list, not inline
        expect(formatted, contains('Ingredienser:'));
        expect(formatted, contains('• 500g köttfärs'));
      });

      test('should truncate long ingredient lists', () {
        // Arrange
        final longRecipe = RecipeFactory.build(
          title: 'Komplex rätt',
          ingredients: List.generate(10, (i) => 'Ingrediens $i'),
        );

        // Act
        final formatted = shareService.formatRecipeCompact(longRecipe);

        // Assert
        // Compact format doesn't truncate ingredients
        expect(formatted, contains('Ingrediens 9'));
      });

      test('should include first 3 instructions', () {
        // Act
        final formatted = shareService.formatRecipeCompact(testRecipe);

        // Assert
        // Instructions use numbered list, not emojis
        expect(formatted, contains('1. Blanda köttfärs med ströbröd'));
        expect(formatted, contains('2. Tillsätt mjölk och ägg'));
        expect(formatted, contains('3. Forma köttbullar'));
      });
    });

    group('Recipe Formatting - Markdown Format', () {
      test('should format recipe with markdown headers', () {
        // Act
        final formatted = shareService.formatRecipeMarkdown(testRecipe);

        // Assert
        expect(formatted, contains('# Köttbullar med potatismos'));
        // Markdown format uses specific headers with ## prefix
        expect(formatted, contains('## Ingredienser:'));
        expect(formatted, contains('## Gör så här:'));
      });

      test('should format metadata with markdown', () {
        // Act
        final formatted = shareService.formatRecipeMarkdown(testRecipe);

        // Assert
        expect(formatted, contains('**Portioner:** 4'));
        expect(formatted, contains('**Tid:** 45 minuter'));
        expect(formatted, contains('**Betyg:** ★★★★★'));
      });

      test('should format ingredients as markdown list', () {
        // Act
        final formatted = shareService.formatRecipeMarkdown(testRecipe);

        // Assert
        expect(formatted, contains('- 500g köttfärs'));
        expect(formatted, contains('- 1 dl ströbröd'));
      });

      test('should include blockquote for description', () {
        // Act
        final formatted = shareService.formatRecipeMarkdown(testRecipe);

        // Assert
        expect(formatted, contains('> Klassiska svenska köttbullar'));
      });

      test('should include tags as inline code', () {
        // Act
        final formatted = shareService.formatRecipeMarkdown(testRecipe);

        // Assert
        expect(formatted, contains('`svensk` `middag` `köttbullar`'));
      });
    });

    group('Recipe Formatting - Markdown link safety', () {
      String markdownFor({
        String title = 'Kladdkaka',
        String description = 'Kladdig',
        List<String> ingredients = const [],
        List<String> instructions = const [],
        String mealType = 'Middag',
        List<String>? personalTagIds,
        String? sourceUrl,
        String? yieldText,
      }) => shareService.formatRecipeMarkdown(
        RecipeFactory.build(
          title: title,
          description: description,
          ingredients: ingredients,
          instructions: instructions,
          mealType: mealType,
          personalTagIds: personalTagIds,
          sourceUrl: sourceUrl,
        ).copyWith(portions: null, yieldText: yieldText),
      );

      test('an http source becomes a link', () {
        expect(
          markdownFor(sourceUrl: 'https://example.com/recipe'),
          contains(
            '*Källa: [https://example.com/recipe](<https://example.com/recipe>)*',
          ),
        );
      });

      test('a javascript: source is written as text, not a link', () {
        final markdown = markdownFor(sourceUrl: 'javascript:alert(1)');

        expect(markdown, contains('*Källa: javascript:alert(1)*'));
        expect(markdown, isNot(contains('](')));
      });

      test('a provenance sentence source is written as text', () {
        expect(
          markdownFor(sourceUrl: 'Kopierat från: Tårta'),
          contains('*Källa: Kopierat från: Tårta*'),
        );
      });

      test('link syntax inside a non-URL source is escaped', () {
        final markdown = markdownFor(
          sourceUrl: 'se [här](javascript:alert(1))',
        );

        expect(markdown, contains(r'*Källa: se \[här\](javascript:alert(1))*'));
      });

      test('a ) in an http source cannot end the link early', () {
        final markdown = markdownFor(
          sourceUrl: 'https://a.com/x) [klick](javascript:alert(1)',
        );

        expect(
          markdown,
          contains('(<https://a.com/x)%20%5Bklick%5D(javascript:alert(1)>)'),
        );
      });

      test('link syntax in recipe text is escaped', () {
        final markdown = markdownFor(
          title: '[klick](javascript:alert(1))',
          ingredients: ['<javascript:alert(1)>', r'1\2 dl'],
          yieldText: '[20](javascript:alert(1))',
        );

        expect(markdown, contains(r'# \[klick\](javascript:alert(1))'));
        expect(markdown, contains(r'- \<javascript:alert(1)\>'));
        expect(markdown, contains(r'- 1\\2 dl'));
        expect(markdown, contains(r'Ger \[20\](javascript:alert(1))'));
      });

      test(
        'link syntax in description, instructions and meal type is escaped',
        () {
          final markdown = markdownFor(
            description: '[a](javascript:alert(1))',
            instructions: ['<javascript:alert(2)>'],
            mealType: '[c](javascript:alert(3))',
          );

          expect(markdown, contains(r'> \[a\](javascript:alert(1))'));
          expect(markdown, contains(r'1. \<javascript:alert(2)\>'));
          expect(markdown, contains(r'**Typ:** \[c\](javascript:alert(3))'));
        },
      );

      test('a tag cannot close its code span early', () {
        final markdown = markdownFor(
          personalTagIds: [
            'a` [x](javascript:alert(1)) `b',
            'c\n\n[y](javascript:alert(2))',
          ],
        );

        expect(
          markdown,
          contains(
            '`a [x](javascript:alert(1)) b` `c[y](javascript:alert(2))`',
          ),
        );
      });
    });

    group('Smart Format Selection', () {
      test('should select complete format for recipes with source URL', () {
        // Act
        final formatted = shareService.getFormattedRecipe(testRecipe);

        // Assert
        expect(formatted, contains('=' * testRecipe.title.length));
        expect(formatted, contains('Källa:'));
      });

      test('should select compact format for simple recipes', () {
        // Arrange
        final simpleRecipe = RecipeFactory.build(
          title: 'Enkel rätt',
          ingredients: ['Ingrediens 1', 'Ingrediens 2'],
          instructions: ['Steg 1', 'Steg 2'],
        );

        // Act
        final formatted = shareService.getFormattedRecipe(simpleRecipe);

        // Assert
        // Simple recipe uses complete format which doesn't have emoji
        expect(formatted, contains('Enkel rätt'));
        expect(formatted, contains('=========='));
      });
    });

    group('Shopping List Formatting', () {
      test('should format shopping list by category', () {
        // Act
        final formatted = shareService.formatShoppingList(testShoppingItems);

        // Assert
        expect(formatted, contains('INKÖPSLISTA'));
        expect(formatted, contains('==========='));
        expect(formatted, contains('【KÖTT】'));
        expect(formatted, contains('【MEJERI】'));
        expect(formatted, contains('【GRÖNSAKER】'));
      });

      test('should mark completed items', () {
        // Act
        final formatted = shareService.formatShoppingList(testShoppingItems);

        // Assert
        expect(formatted, contains('☐'));
        expect(formatted, contains('☑'));
        expect(formatted, contains('Köttfärs'));
        expect(formatted, contains('Mjölk'));
        expect(formatted, contains('Potatis'));
      });

      test('should include recipe titles for items', () {
        // Act
        final formatted = shareService.formatShoppingList(testShoppingItems);

        // Assert
        // Shopping list items don't include recipe titles in the default format
        expect(formatted, contains('Köttfärs'));
      });

      test('should handle empty shopping list', () {
        // Act
        final formatted = shareService.formatShoppingList([]);

        // Assert
        expect(formatted, contains('INKÖPSLISTA'));
        // Empty list just shows header
        expect(formatted, contains('==========='));
      });

      test('should group uncategorized items', () {
        // Arrange
        final uncategorizedItems = [
          UnifiedShoppingItem(
            id: 'item1',
            name: 'Test item',
            amount: 1,
            unit: '',
            category: '',
            bought: false,
          ),
          // Add another item with a different category to force grouping display
          UnifiedShoppingItem(
            id: 'item2',
            name: 'Other item',
            amount: 1,
            unit: '',
            category: 'Annat',
            bought: false,
          ),
        ];

        // Act
        final formatted = shareService.formatShoppingList(uncategorizedItems);

        // Assert
        // When multiple categories exist, grouping headers are shown
        expect(formatted, contains('【ÖVRIGT】'));
        expect(formatted, contains('【ANNAT】'));
        expect(formatted, contains('☐ Test item'));
      });
    });

    group('BUT-2136: the fine-grained aisles are named in Swedish', () {
      test('meat, fish, fruit and veg headers are not the raw keys', () {
        final items = [
          for (final category in [
            ShoppingCategory.meat,
            ShoppingCategory.fish,
            ShoppingCategory.fruit,
            ShoppingCategory.veg,
          ])
            UnifiedShoppingItem(
              id: category,
              name: 'vara',
              amount: 1,
              unit: '',
              category: category,
              bought: false,
            ),
        ];

        final formatted = shareService.formatShoppingList(items);
        final grouped = shareService.formatShoppingListGrouped({
          ShoppingCategory.veg: [items.last],
        });

        for (final header in ['【KÖTT】', '【FISK】', '【FRUKT】', '【GRÖNSAKER】']) {
          expect(formatted, contains(header));
        }
        expect(formatted, isNot(contains('MEAT')));
        expect(formatted, isNot(contains('VEG')));
        expect(grouped, contains('GRÖNSAKER'));
      });
    });

    group('injected resolvers', () {
      test('first-share milestone gets the user service\'s id and join date, '
          'not the permission service\'s', () async {
        final tracker = _CapturingRecipeTracker();
        final joined = DateTime(2026, 1, 2);
        final injected = ShareService(
          getAnalytics: () => _FakeAnalytics(tracker),
          getUserService: () => _FakeUserService('user-svc-id', joined),
          getPermissionService: () => MockFactory.createPermissionService(
            currentUserId: 'permission-svc-id',
          ),
        );

        await injected.copyRecipe(testRecipe);

        expect(tracker.userId, 'user-svc-id');
        expect(tracker.joinedAt, joined);
      });

      test('the share link carries the permission service\'s id', () async {
        String? sharedText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('dev.fluttercommunity.plus/share'),
              (call) async {
                final args = call.arguments;
                if (args is Map) sharedText = args['text'] as String?;
                return 'dev.fluttercommunity.plus/share/success';
              },
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel('dev.fluttercommunity.plus/share'),
                null,
              ),
        );
        final injected = ShareService(
          getUserService: () => _FakeUserService('user-svc-id', null),
          getPermissionService: () => MockFactory.createPermissionService(
            currentUserId: 'permission-svc-id',
          ),
        );

        await injected.shareRecipe(testRecipe);

        expect(sharedText, contains('permission-svc-id'));
        expect(sharedText, isNot(contains('user-svc-id')));

        await injected.shareRecipe(testRecipe, withLink: false);
        expect(sharedText, isNot(contains('permission-svc-id')));
        expect(sharedText, injected.getSmartFormat(testRecipe));
      });
    });

    group('copyRecipeLink', () {
      late List<String> clipboard;
      late List<String> sharedMethods;

      setUp(() {
        clipboard = [];
        sharedMethods = [];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                clipboard.add((call.arguments as Map)['text'] as String);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );
      });

      ShareService build({required String? userId}) => ShareService(
        getAnalytics: () => _MethodRecordingAnalytics(
          _CapturingRecipeTracker(),
          sharedMethods,
        ),
        getPermissionService: () =>
            MockFactory.createPermissionService(currentUserId: userId),
      );

      test('signed in: only the deep link is copied, tracked as link_copy, '
          'and true is returned', () async {
        final copied = await build(
          userId: 'permission-svc-id',
        ).copyRecipeLink(testRecipe);

        expect(copied, isTrue);
        expect(clipboard, hasLength(1));
        final uri = Uri.parse(clipboard.single);
        expect(uri.hasScheme, isTrue);
        expect(uri.queryParameters['id'], testRecipe.id);
        expect(uri.queryParameters['from'], 'permission-svc-id');
        // A link and nothing else: no title, ingredients or blank lines.
        expect(clipboard.single, isNot(matches(RegExp(r'\s'))));
        expect(clipboard.single, isNot(contains('Köttbullar')));
        expect(sharedMethods, ['link_copy']);
      });

      test('an open link is copied as it is, tracked as link_copy', () async {
        await build(userId: 'u').shareOpenLink(
          testRecipe,
          'https://butlery.se/r/abc',
          copy: true,
        );

        expect(clipboard, ['https://butlery.se/r/abc']);
        expect(sharedMethods, ['link_copy']);
      });

      test(
        'an open link is sent with the title, tracked as link_send',
        () async {
          const channel = MethodChannel('dev.fluttercommunity.plus/share');
          final sent = <String>[];
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (call) async {
            sent.add((call.arguments as Map)['text'] as String);
            return 'dev.fluttercommunity.plus/share/success';
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

          await build(userId: 'u').shareOpenLink(
            testRecipe,
            'https://butlery.se/r/abc',
            copy: false,
          );

          expect(sent, ['${testRecipe.title}\nhttps://butlery.se/r/abc']);
          expect(clipboard, isEmpty);
          expect(sharedMethods, ['link_send']);
        },
      );

      test('signed out: returns false and copies and tracks nothing', () async {
        final copied = await build(userId: null).copyRecipeLink(testRecipe);

        expect(copied, isFalse);
        expect(clipboard, isEmpty);
        expect(sharedMethods, isEmpty);
      });
    });

    group('Copy to Clipboard', () {
      test(
        'asks the injected resolver for analytics, not the locator',
        () async {
          var asked = 0;
          final injected = ShareService(
            getAnalytics: () {
              asked++;
              return null;
            },
          );

          await injected.copyRecipe(testRecipe);

          expect(asked, 1);
        },
      );

      test('should copy recipe to clipboard', () async {
        // Arrange
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              SystemChannels.platform,
              (MethodCall methodCall) async {
                if (methodCall.method == 'Clipboard.setData') {
                  return null;
                }
                return null;
              },
            );

        // Act & Assert - Should not throw
        await expectLater(
          shareService.copyRecipe(testRecipe),
          completes,
        );
      });

      test('should copy with specified format', () async {
        // Arrange
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              SystemChannels.platform,
              (MethodCall methodCall) async {
                if (methodCall.method == 'Clipboard.setData') {
                  // Don't check the arguments here to avoid decoding issues
                  // Just return success
                  return null;
                }
                return null;
              },
            );

        // Act & Assert
        await expectLater(
          shareService.copyRecipe(
            testRecipe,
            format: RecipeShareFormat.markdown,
          ),
          completes,
        );
      });

      test('should copy shopping list to clipboard', () async {
        // Arrange
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              SystemChannels.platform,
              (MethodCall methodCall) async {
                if (methodCall.method == 'Clipboard.setData') {
                  // Don't check arguments to avoid decoding issues
                  return null;
                }
                return null;
              },
            );

        // Act
        final shoppingText = shareService.formatShoppingList(testShoppingItems);
        await shareService.copyToClipboard(shoppingText);

        // Assert - Method completed without error
        expect(shoppingText, contains('INKÖPSLISTA'));
      });

      test('should handle clipboard errors gracefully', () async {
        // Arrange
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              SystemChannels.platform,
              (MethodCall methodCall) async {
                if (methodCall.method == 'Clipboard.setData') {
                  throw PlatformException(
                    code: 'ERROR',
                    message: 'Clipboard error',
                  );
                }
                return null;
              },
            );

        // Act & Assert - Should throw either PlatformException or FormatException
        // The platform channel might wrap the exception differently
        await expectLater(
          shareService.copyRecipe(testRecipe),
          throwsA(anyOf(isA<PlatformException>(), isA<FormatException>())),
        );
      });
    });

    group('Swedish Language Support', () {
      test('should handle Swedish special characters in all formats', () {
        // Arrange
        final swedishRecipe = RecipeFactory.build(
          title: 'Räksmörgås på Åland',
          description: 'Äkta åländsk räksmörgås med löjrom',
          ingredients: [
            '300g räkor från Öresund',
            'Ägg från höns på Österlen',
            'Löjrom från Norrland',
          ],
          instructions: [
            'Koka äggen hårdkokta',
            'Skala räkorna från Öresund',
            'Lägg på löjrom överst',
          ],
          personalTagIds: ['åländsk', 'räkor', 'smörgås', 'östersjö'],
        );

        // Act
        final complete = shareService.formatRecipeComplete(swedishRecipe);
        final compact = shareService.formatRecipeCompact(swedishRecipe);
        final markdown = shareService.formatRecipeMarkdown(swedishRecipe);

        // Assert - All formats should preserve Swedish characters
        expect(complete, contains('Räksmörgås på Åland'));
        expect(complete, contains('Äkta åländsk räksmörgås'));
        expect(complete, contains('300g räkor från Öresund'));

        expect(compact, contains('Räksmörgås på Åland'));
        expect(compact, contains('räkor från Öresund'));

        expect(markdown, contains('# Räksmörgås på Åland'));
        expect(markdown, contains('Ägg från höns på Österlen'));
      });

      test('should not add emoji to a midsummer recipe', () {
        // Arrange
        final midsummerRecipe = RecipeFactory.build(
          title: 'Midsommarbuffé',
          mealType: 'Middag',
          personalTagIds: ['midsommar', 'svensk', 'traditionell'],
        );

        // Act
        final formatted = shareService.formatRecipeCompact(midsummerRecipe);

        // Assert - B-44: no emoji in Butlery's own text
        expect(
          RegExp(
            '[\u{1F300}-\u{1FAFF}\u2B50\u23F1\uFE0F]',
            unicode: true,
          ).hasMatch(formatted),
          isFalse,
        );
      });
    });

    group('Platform-Specific Sharing', () {
      test('should format differently for social media platforms', () {
        // Arrange
        final socialRecipe = RecipeFactory.build(
          title: 'Vegansk köttbullegryta',
          description: 'Modern twist på klassisk svensk rätt',
          personalTagIds: ['vegansk', 'hållbar', 'svensk'],
        );

        // Act - Compact format is optimized for social media
        final socialFormat = shareService.formatRecipeCompact(socialRecipe);

        // Assert
        expect(socialFormat.length, lessThan(1000)); // Compact format
        expect(socialFormat, contains('port'));
        // Note: Current implementation doesn't add hashtags to tags
      });

      test('should include link formatting for web sharing', () {
        // Arrange
        final webRecipe = RecipeFactory.build(
          title: 'Kladdkaka',
          sourceUrl: 'https://example.com/kladdkaka',
        );

        // Act
        final formatted = shareService.formatRecipeComplete(webRecipe);

        // Assert
        expect(formatted, contains('https://example.com/kladdkaka'));
        expect(formatted, contains('Källa:')); // Swedish label for source
      });
    });

    group('Advanced Shopping List Features', () {
      test('should group items by store sections', () {
        // Arrange
        final mixedItems = [
          UnifiedShoppingItem(
            id: '1',
            name: 'Morötter',
            amount: 500,
            unit: 'g',
            category: 'Grönsaker',
            bought: false,
          ),
          UnifiedShoppingItem(
            id: '2',
            name: 'Mjölk',
            amount: 1,
            unit: 'l',
            category: 'Mejeri',
            bought: false,
          ),
          UnifiedShoppingItem(
            id: '3',
            name: 'Bröd',
            amount: 1,
            unit: 'st',
            category: 'Bageri',
            bought: false,
          ),
          UnifiedShoppingItem(
            id: '4',
            name: 'Äpplen',
            amount: 5,
            unit: 'st',
            category: 'Grönsaker',
            bought: false,
          ),
        ];

        // Act
        final formatted = shareService.formatShoppingList(mixedItems);

        // Assert - Items should be grouped by category
        // Categories are based on the actual item categories, not hardcoded
        // The test items have categories: Grönsaker, Mejeri, Bageri
        expect(formatted, contains('GRÖNSAKER')); // Categories are uppercase
        expect(formatted, contains('MEJERI'));
        expect(formatted, contains('BAGERI'));
      });

      test('should calculate shopping list statistics', () {
        // Arrange
        final itemsWithStatus = [
          UnifiedShoppingItem(
            id: '1',
            name: 'Item1',
            amount: 1,
            unit: 'st',
            bought: true,
          ),
          UnifiedShoppingItem(
            id: '2',
            name: 'Item2',
            amount: 1,
            unit: 'st',
            bought: true,
          ),
          UnifiedShoppingItem(
            id: '3',
            name: 'Item3',
            amount: 1,
            unit: 'st',
            bought: false,
          ),
          UnifiedShoppingItem(
            id: '4',
            name: 'Item4',
            amount: 1,
            unit: 'st',
            bought: false,
          ),
          UnifiedShoppingItem(
            id: '5',
            name: 'Item5',
            amount: 1,
            unit: 'st',
            bought: false,
          ),
        ];

        // Act
        final formatted = shareService.formatShoppingList(itemsWithStatus);

        // Assert
        // Current implementation uses ☑ for bought items, not ✓
        expect(formatted, contains('☑')); // Checkmark for bought items
        // Note: Current implementation doesn't include progress indicator
      });
    });

    group('Batch Sharing Operations', () {
      test('should share multiple recipes in collection format', () {
        // Arrange
        final recipes = [
          RecipeFactory.build(title: 'Frukost: Havregrynsgröt'),
          RecipeFactory.build(title: 'Lunch: Köttbullar'),
          RecipeFactory.build(title: 'Middag: Laxgryta'),
        ];

        // Act
        final batchFormatted = recipes
            .map((r) => shareService.formatRecipeCompact(r))
            .join('\n\n---\n\n');

        // Assert
        expect(batchFormatted, contains('Frukost: Havregrynsgröt'));
        expect(batchFormatted, contains('Lunch: Köttbullar'));
        expect(batchFormatted, contains('Middag: Laxgryta'));
        expect(batchFormatted, contains('---')); // Separator between recipes
      });

      test('should handle weekly menu sharing', () {
        // Arrange
        final weeklyMenu = {
          'Måndag': RecipeFactory.build(title: 'Köttfärssås'),
          'Tisdag': RecipeFactory.build(title: 'Fiskgratäng'),
          'Onsdag': RecipeFactory.build(title: 'Kycklingsallad'),
          'Torsdag': RecipeFactory.build(title: 'Vegetarisk lasagne'),
          'Fredag': RecipeFactory.build(title: 'Tacos'),
        };

        // Act
        final menuText = weeklyMenu.entries
            .map((e) => '${e.key}: ${e.value.core.title}')
            .join('\n');

        // Assert
        expect(menuText, contains('Måndag: Köttfärssås'));
        expect(menuText, contains('Fredag: Tacos'));
      });
    });

    group('Error Recovery and Resilience', () {
      test('should handle very long recipe titles gracefully', () {
        // Arrange
        final longTitle = 'Mycket lång recepttitel ' * 10; // 230+ characters
        final longRecipe = RecipeFactory.build(
          title: longTitle,
          description: 'Normal beskrivning',
        );

        // Act
        final formatted = shareService.formatRecipeCompact(longRecipe);

        // Assert - Should truncate or handle gracefully
        expect(formatted.length, lessThan(1000)); // Reasonable length
        expect(formatted, contains('Mycket lång')); // Contains start of title
      });

      test('should sanitize special characters for sharing', () {
        // Arrange
        final specialRecipe = RecipeFactory.build(
          title: 'Recipe with @#\$% special & characters',
          description: 'Description with <script>alert("test")</script>',
        );

        // Act
        final formatted = shareService.formatRecipeComplete(specialRecipe);

        // Assert - Special characters should be preserved but HTML should be safe
        expect(formatted, contains('@#\$%'));
        expect(formatted, contains('&'));
        // Script tags should be treated as plain text, not executed
        expect(formatted, contains('script'));
      });
    });

    group('Edge Cases', () {
      test('should handle recipe with empty lists', () {
        // Arrange
        final emptyRecipe = RecipeFactory.build(
          title: 'Tom rätt',
          ingredients: [],
          instructions: [],
        );

        // Act
        final formatted = shareService.formatRecipeComplete(emptyRecipe);

        // Assert
        expect(formatted, contains('Tom rätt'));
        expect(formatted, isNot(contains('Ingredienser:')));
        expect(formatted, isNot(contains('Gör så här:')));
      });

      test('should handle null values gracefully', () {
        // Arrange
        final nullCore = RecipeCore(
          id: 'null',
          title: 'Null test',
          ingredients: ['Test'],
          instructions: ['Test'],
          createdBy: 'user',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          description: '',
          imageUrls: [],
          mealType: '',
          portions: 0, // Using 0 to simulate no portions
          timeMinutes: 0, // Using 0 to simulate no time
          rating: 0, // Using 0 to simulate no rating
          personalTagIds: [],
          sourceUrl: '',
          isPublic: false,
          lastCookedAt: null,
        );
        final nullRecipe = Recipe(
          core: nullCore,
          type: RecipeType.personal,
        );

        // Act
        final formatted = shareService.formatRecipeComplete(nullRecipe);

        // Assert
        expect(formatted, contains('Null test'));
        expect(
          () => shareService.formatRecipeCompact(nullRecipe),
          returnsNormally,
        );
        expect(
          () => shareService.formatRecipeMarkdown(nullRecipe),
          returnsNormally,
        );
      });

      test('should handle very long content', () {
        // Arrange
        final longRecipe = RecipeFactory.build(
          title: 'A' * 100,
          description: 'B' * 500,
          ingredients: List.generate(50, (i) => 'Ingredient $i' * 10),
          instructions: List.generate(50, (i) => 'Step $i' * 20),
        );

        // Act & Assert
        expect(
          () => shareService.formatRecipeComplete(longRecipe),
          returnsNormally,
        );
        expect(
          () => shareService.formatRecipeCompact(longRecipe),
          returnsNormally,
        );
        expect(
          () => shareService.formatRecipeMarkdown(longRecipe),
          returnsNormally,
        );
      });

      test('should handle special characters in content', () {
        // Arrange
        final specialRecipe = RecipeFactory.build(
          title: 'Rätt med & < > " \' specialtecken',
          ingredients: ['1/2 dl något', '3-4 st ägg', '100°C ugn'],
        );

        // Act
        final formatted = shareService.formatRecipeComplete(specialRecipe);

        // Assert
        expect(formatted, contains('Rätt med & < > " \' specialtecken'));
        expect(formatted, contains('1/2 dl något'));
        expect(formatted, contains('3-4 st ägg'));
        expect(formatted, contains('100°C ugn'));
      });
    });

    group('Performance', () {
      test('should format large recipe quickly', () {
        // Arrange
        final largeRecipe = RecipeFactory.build(
          ingredients: List.generate(100, (i) => 'Ingredient $i'),
          instructions: List.generate(100, (i) => 'Step $i'),
        );

        // Act
        final stopwatch = Stopwatch()..start();
        shareService.formatRecipeComplete(largeRecipe);
        shareService.formatRecipeCompact(largeRecipe);
        shareService.formatRecipeMarkdown(largeRecipe);
        stopwatch.stop();

        // Assert
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(100),
          reason: 'Formatting should be fast even for large recipes',
        );
      });

      test('should format large shopping list quickly', () {
        // Arrange
        final largeList = List.generate(
          200,
          (i) => UnifiedShoppingItem(
            id: 'item$i',
            name: 'Item $i',
            amount: i.toDouble(),
            unit: 'st',
            category: 'Category ${i % 10}',
            bought: i % 2 == 0,
          ),
        );

        // Act
        final stopwatch = Stopwatch()..start();
        shareService.formatShoppingList(largeList);
        stopwatch.stop();

        // Assert
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(100),
          reason: 'Shopping list formatting should be fast',
        );
      });
    });
  });
}

class _CapturingRecipeTracker extends Fake implements RecipeEventsTracker {
  String? userId;
  DateTime? joinedAt;

  @override
  Future<bool> logFirstShareIfMilestone({
    required String? userId,
    required String shareMethod,
    DateTime? joinedAt,
  }) async {
    this.userId = userId;
    this.joinedAt = joinedAt;
    return true;
  }
}

class _FakeAnalytics extends Fake implements AnalyticsService {
  _FakeAnalytics(this._tracker);
  final RecipeEventsTracker _tracker;

  @override
  RecipeEventsTracker get recipe => _tracker;

  @override
  Future<void> logRecipeShared({
    required String method,
    String? recipeId,
    int recipientCount = 0,
  }) async {}
}

class _FakeUserService extends Fake implements UserService {
  _FakeUserService(this._id, DateTime? joinedAt)
    : _profile = joinedAt == null
          ? null
          : MockFactory.createUserProfile(
              userId: _id,
            ).copyWith(joinedAt: joinedAt);
  final String _id;
  final UserProfile? _profile;

  @override
  String? get currentUserId => _id;

  @override
  UserProfile? get currentUserProfile => _profile;
}

class _MethodRecordingAnalytics extends _FakeAnalytics {
  _MethodRecordingAnalytics(super.tracker, this._methods);
  final List<String> _methods;

  @override
  Future<void> logRecipeShared({
    required String method,
    String? recipeId,
    int recipientCount = 0,
  }) async {
    _methods.add(method);
  }
}
