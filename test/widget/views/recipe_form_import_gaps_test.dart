/// BUT-2484 del 4: an import review marks what the import did not find and
/// offers Fota, Klistra in and Skriv själv. What is added fills that gap alone.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/recipe/recipe_form/portions_and_time_fields.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';

const _id = 'recipe-gaps';

Recipe _recipe({
  String title = 'Laxpudding',
  List<String> ingredients = const ['600 g potatis'],
  List<String> instructions = const ['Grädda.'],
  int? portions = 4,
}) {
  final built = RecipeFactory.build(
    id: _id,
    title: title,
    ingredients: ingredients,
    instructions: instructions,
    portions: portions ?? 4,
  );
  // The factory cannot leave servings out.
  return portions != null
      ? built
      : Recipe(
          core: RecipeCore(
            id: _id,
            title: title,
            description: built.description,
            ingredients: ingredients,
            instructions: instructions,
            mealType: built.mealType,
          ),
          type: RecipeType.personal,
        );
}

void main() {
  group('import gaps', () {
    String? clipboard;
    Object? photoArgs;
    PhotoGapOutcome? photoAnswer;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    setUp(() async {
      clipboard = null;
      photoArgs = null;
      photoAnswer = null;
      await TestServiceLocator.initialize();
      SharedPreferences.setMockInitialValues({});
      TestServiceLocator.registerMock<ParsedRecipeCache>(
        ParsedRecipeCache()..store(
          _id,
          ParsedRecipe.empty(
            metadata: ParseMetadata.cacheHit(
              source: ImportSource.url,
              parserVersion: '1.0.0',
            ),
          ),
        ),
      );
      TestServiceLocator.registerMock<AuthService>(
        MockFactory.createAuthService(
          isAuthenticated: true,
          userId: 'test-user-123',
        ),
      );
      TestServiceLocator.registerMock<PermissionService>(
        MockFactory.createPermissionService(currentUserId: 'test-user-123'),
      );
      TestServiceLocator.registerMock<SocialRecipeService>(
        MockFactory.createSocialRecipeService(),
      );
      TestServiceLocator.registerFactory<CollaborativeStatusViewModel>(
        () => CollaborativeStatusViewModel(),
      );
      TestServiceLocator.registerMock<ImageUploadService>(
        imageUploadServiceFromGetIt(),
      );
      final mockTagService = mocks.MockPersonalTagService();
      TestServiceLocator.registerMock<PersonalTagService>(mockTagService);
      TestServiceLocator.registerMock<OfflineService>(
        OfflineService(
          authRepository: TestServiceLocator.get<AuthRepository>(),
        ),
      );
      TestServiceLocator.registerFactory<PersonalTagViewModel>(
        () => PersonalTagViewModel(service: mockTagService),
      );
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    Future<void> pump(
      WidgetTester tester,
      Recipe recipe, {
      bool isTemplate = true,
      double textScale = 1,
      Size size = const Size(900, 6000),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {'text': clipboard ?? ''}
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: SkrivSjalvReceptView(
            initialRecipe: recipe,
            isTemplate: isTemplate,
          ),
          onGenerateRoute: (settings) {
            if (settings.name != Routes.photoImport) return null;
            photoArgs = settings.arguments;
            return MaterialPageRoute<Object?>(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.pop(context, photoAnswer),
                  child: const Text('answer'),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
    }

    RecipeFormViewModel vm(WidgetTester tester) =>
        Provider.of<RecipeFormViewModel>(
          tester.element(find.byType(TextFormField).first),
          listen: false,
        );

    List<String> rows(Iterable<String> lines) => [
      for (final line in lines)
        if (line.trim().isNotEmpty) line,
    ];

    // Every field a gap fill must leave alone, taken before the fill.
    Map<String, Object?> fields(WidgetTester tester) {
      final form = vm(tester);
      return {
        'title': form.title,
        'ingredients': rows(form.ingredients),
        'steps': rows(form.instructions),
        'portions': form.portions,
        'description': form.description,
        'mealType': form.mealType,
        'timeMinutes': form.timeMinutes,
        'sourceUrl': form.sourceUrl,
      };
    }

    // The picture's recipe differs from the one under review in every field.
    PhotoGapRead otherRecipeRead() => PhotoGapRead(
      recipe: _recipe(
        title: 'Annan titel',
        ingredients: const ['9 kg annat'],
        instructions: const ['Från bilden.'],
        portions: 12,
      ),
      text: 'Annan titel\n9 kg annat',
    );

    Finder box(ImportGap gap) => find.byKey(ValueKey('importGap.${gap.name}'));
    Finder way(ImportGap gap, String name) =>
        find.byKey(ValueKey('importGap.${gap.name}.$name'));

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> paste(
      WidgetTester tester,
      ImportGap gap,
      String text,
    ) async {
      clipboard = text;
      await tap(tester, way(gap, 'paste'));
      await tap(tester, find.byKey(const ValueKey('importGapAdd')));
    }

    testWidgets('zero servings is a gap until a number is added', (
      tester,
    ) async {
      await pump(tester, _recipe(portions: 0));
      expect(box(ImportGap.portions), findsOneWidget);
    });

    testWidgets('a full import shows no box', (tester) async {
      await pump(tester, _recipe());
      for (final gap in ImportGap.values) {
        expect(box(gap), findsNothing, reason: gap.name);
      }
    });

    testWidgets('a recipe that is not an import shows no box', (tester) async {
      TestServiceLocator.registerMock<ParsedRecipeCache>(ParsedRecipeCache());
      await pump(tester, _recipe(instructions: const []));
      expect(box(ImportGap.steps), findsNothing);
    });

    group('a photo fills its gap and nothing else', () {
      final cases = <ImportGap, (Recipe Function(), String, Object)>{
        ImportGap.title: (
          () => _recipe(title: 'Imported Recipe'),
          'title',
          'Annan titel',
        ),
        ImportGap.ingredients: (
          () => _recipe(ingredients: const []),
          'ingredients',
          ['9 kg annat'],
        ),
        ImportGap.steps: (
          () => _recipe(instructions: const []),
          'steps',
          ['Från bilden.'],
        ),
        ImportGap.portions: (() => _recipe(portions: null), 'portions', 12),
      };
      for (final MapEntry(key: gap, value: (recipe, field, filled))
          in cases.entries) {
        testWidgets(gap.name, (tester) async {
          photoAnswer = otherRecipeRead();
          await pump(tester, recipe());
          final before = fields(tester);

          await tap(tester, way(gap, 'photo'));
          await tap(tester, find.text('answer'));

          expect(fields(tester), {...before, field: filled});
          expect(box(gap), findsNothing);
        });
      }
    });

    testWidgets('a photo that states no servings makes none up', (
      tester,
    ) async {
      photoAnswer = PhotoGapRead(
        recipe: _recipe(portions: null),
        text: 'Laxpudding',
      );
      await pump(tester, _recipe(portions: null));
      await tap(tester, way(ImportGap.portions, 'photo'));
      await tap(tester, find.text('answer'));
      await tap(tester, find.byKey(const ValueKey('importGapAdd')));

      expect(vm(tester).portions, isNull);
      expect(find.text('Skriv ett antal mellan 1 och 100.'), findsOneWidget);
    });

    testWidgets('a picture that could not be used lets the user write in the '
        'gap', (tester) async {
      photoAnswer = const PhotoGapWriteIn();
      await pump(tester, _recipe(instructions: const []));
      await tap(tester, way(ImportGap.steps, 'photo'));
      await tap(tester, find.text('answer'));

      expect(
        find.widgetWithText(TextFormField, 'Instruktion 1'),
        findsOneWidget,
      );
      expect(rows(vm(tester).instructions), isEmpty);
    });

    testWidgets('a whole pasted recipe with both headings fills only the gap', (
      tester,
    ) async {
      await pump(tester, _recipe(instructions: const []));
      final before = fields(tester);

      await paste(
        tester,
        ImportGap.steps,
        'Potatislåda\nIngredienser:\n9 kg annat\nGör så här:\nUr texten.',
      );

      expect(fields(tester), {
        ...before,
        'steps': ['Ur texten.'],
      });
    });

    group('steps', () {
      testWidgets('the box stands where the list would, and pasted steps fill '
          'it and nothing else', (tester) async {
        await pump(tester, _recipe(instructions: const []));
        expect(box(ImportGap.steps), findsOneWidget);
        expect(find.text('Stegen saknas'), findsOneWidget);
        expect(
          find.text('Vi hittade ingredienserna men inga steg.'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(TextFormField, 'Instruktion 1'),
          findsNothing,
        );

        await paste(tester, ImportGap.steps, '1. Vispa.\n2. Grädda.');

        expect(rows(vm(tester).instructions), ['Vispa.', 'Grädda.']);
        expect(rows(vm(tester).ingredients), ['600 g potatis']);
        expect(vm(tester).title, 'Laxpudding');
        expect(vm(tester).portions, 4);
        expect(box(ImportGap.steps), findsNothing);
        expect(find.text('Stegen är tillagda'), findsOneWidget);
      });

      testWidgets('Skriv själv opens the list and puts the cursor in it; the '
          'box goes once there is a step', (tester) async {
        await pump(tester, _recipe(instructions: const []));
        await tap(tester, way(ImportGap.steps, 'write'));

        final field = find.widgetWithText(TextFormField, 'Instruktion 1');
        expect(field, findsOneWidget);
        expect(
          tester
              .widget<EditableText>(
                find.descendant(of: field, matching: find.byType(EditableText)),
              )
              .focusNode
              .hasFocus,
          isTrue,
        );
        expect(box(ImportGap.steps), findsOneWidget);

        await tester.enterText(field, 'Vispa.');
        await tester.pumpAndSettle();
        expect(box(ImportGap.steps), findsNothing);

        await tester.enterText(field, '');
        await tester.pumpAndSettle();
        expect(box(ImportGap.steps), findsOneWidget);
        expect(field, findsOneWidget);
      });

      testWidgets('a photo of the steps fills them alone', (tester) async {
        photoAnswer = PhotoGapRead(
          recipe: _recipe(
            title: 'Annan titel',
            ingredients: const ['9 kg annat'],
            instructions: const ['Från bilden.'],
          ),
          text: 'Från bilden.',
        );
        await pump(tester, _recipe(instructions: const []));
        await tap(tester, way(ImportGap.steps, 'photo'));
        await tap(tester, find.text('answer'));

        expect((photoArgs! as PhotoGapRouteArgs).gap, ImportGap.steps);
        expect(rows(vm(tester).instructions), ['Från bilden.']);
        expect(rows(vm(tester).ingredients), ['600 g potatis']);
        expect(vm(tester).title, 'Laxpudding');
      });

      testWidgets('going back from the photo screen changes nothing', (
        tester,
      ) async {
        await pump(tester, _recipe(instructions: const []));
        final before = fields(tester);
        await tap(tester, way(ImportGap.steps, 'photo'));
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();

        expect(fields(tester), before);
        expect(box(ImportGap.steps), findsOneWidget);
        expect(find.byKey(const ValueKey('importGapText')), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('a photo read without the steps offers its text to pick '
          'from', (tester) async {
        photoAnswer = const PhotoGapRead(recipe: null, text: 'Vispa.');
        await pump(tester, _recipe(instructions: const []));
        await tap(tester, way(ImportGap.steps, 'photo'));
        await tap(tester, find.text('answer'));

        expect(rows(vm(tester).instructions), isEmpty);
        await tap(tester, find.byKey(const ValueKey('importGapAdd')));
        expect(rows(vm(tester).instructions), ['Vispa.']);
      });

      testWidgets('a text with nothing for the gap says so and adds nothing', (
        tester,
      ) async {
        await pump(tester, _recipe(instructions: const []));
        await paste(tester, ImportGap.steps, '   ');

        expect(
          find.text('Vi hittade inga steg i texten.'),
          findsOneWidget,
        );
        expect(rows(vm(tester).instructions), isEmpty);
      });
    });

    group('ingredients', () {
      testWidgets('pasted rows fill the list and leave the rest', (
        tester,
      ) async {
        await pump(tester, _recipe(ingredients: const []));
        expect(find.text('Ingredienserna saknas'), findsOneWidget);
        expect(
          find.text('Vi hittade stegen men inga ingredienser.'),
          findsOneWidget,
        );

        await paste(tester, ImportGap.ingredients, '600 g potatis\n2 ägg');

        expect(rows(vm(tester).ingredients), ['600 g potatis', '2 ägg']);
        expect(rows(vm(tester).instructions), ['Grädda.']);
        expect(box(ImportGap.ingredients), findsNothing);
        expect(find.text('Ingredienserna är tillagda'), findsOneWidget);
      });
    });

    group('title', () {
      testWidgets('a placeholder title is emptied and filled from the box', (
        tester,
      ) async {
        await pump(tester, _recipe(title: 'Imported Recipe'));
        expect(vm(tester).title, isEmpty);
        expect(find.text('Imported Recipe'), findsNothing);
        expect(find.text('Titeln saknas'), findsOneWidget);

        await paste(tester, ImportGap.title, 'Mormors laxpudding\n600 g');

        expect(vm(tester).title, 'Mormors laxpudding');
        expect(
          find.widgetWithText(TextFormField, 'Mormors laxpudding'),
          findsOneWidget,
        );
        expect(rows(vm(tester).ingredients), ['600 g potatis']);
        expect(box(ImportGap.title), findsNothing);
      });
    });

    group('servings', () {
      testWidgets('stay empty until the user writes a number', (tester) async {
        await pump(tester, _recipe(portions: null));
        expect(find.text('Portioner saknas'), findsOneWidget);
        expect(vm(tester).portions, isNull);

        await tap(tester, way(ImportGap.portions, 'write'));
        await tap(tester, find.byKey(const ValueKey('importGapAdd')));
        expect(vm(tester).portions, isNull);
        expect(find.text('Skriv ett antal mellan 1 och 100.'), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('importGapText')),
            matching: find.byType(EditableText),
          ),
          '6',
        );
        await tap(tester, find.byKey(const ValueKey('importGapAdd')));

        expect(vm(tester).portions, 6);
        expect(box(ImportGap.portions), findsNothing);
        expect(rows(vm(tester).ingredients), ['600 g potatis']);
      });
    });

    group('unknown servings', () {
      const dontKnow = ValueKey('importGap.portions.dontKnow');

      testWidgets('"Vet inte" closes the box for good and leaves "Ger"', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pump(
          tester,
          _recipe(portions: null),
          size: const Size(900, 600),
        );
        expect(
          find.bySemanticsLabel(
            'Vet inte hur många portioner, stäng rutan',
          ),
          findsOneWidget,
        );
        handle.dispose();

        await tester.ensureVisible(find.byKey(dontKnow));
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(dontKnow));
        expect(box(ImportGap.portions), findsNothing);
        expect(vm(tester).portions, isNull);
        expect(find.text('Ger (valfritt)'), findsOneWidget);

        // Scrolled away and back, so the section is built anew.
        final scroll = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(box(ImportGap.portions), findsNothing);
      });

      for (final (way_, act) in [
        ('photo', 'read as a recipe'),
        ('paste', 'typed as text'),
      ]) {
        testWidgets('"20 bullar" $act fills "Ger"', (tester) async {
          photoAnswer = PhotoGapRead(
            recipe: _recipe(
              portions: null,
            ).copyWith(portions: null, yieldText: '20 bullar'),
            text: '',
          );
          await pump(tester, _recipe(portions: null));
          await tap(tester, way(ImportGap.portions, way_));
          if (way_ == 'photo') {
            await tap(tester, find.text('answer'));
          } else {
            await tester.enterText(
              find.descendant(
                of: find.byKey(const ValueKey('importGapText')),
                matching: find.byType(EditableText),
              ),
              '20 bullar',
            );
            await tap(tester, find.byKey(const ValueKey('importGapAdd')));
          }

          expect(vm(tester).yieldText, '20 bullar');
          expect(vm(tester).portions, isNull);
          expect(find.text('20 bullar'), findsOneWidget);
          expect(find.text('Tillagt under Ger'), findsOneWidget);
          expect(box(ImportGap.portions), findsNothing);
        });
      }

      testWidgets('writing what the recipe makes closes the box', (
        tester,
      ) async {
        await pump(tester, _recipe(portions: null));
        await tester.enterText(
          find.descendant(
            of: find.byKey(PortionsAndTimeFields.yieldKey),
            matching: find.byType(EditableText),
          ),
          '20 bullar',
        );
        await tester.pumpAndSettle();
        expect(box(ImportGap.portions), findsNothing);
      });

      testWidgets('the button fits 320 px at double text size', (tester) async {
        await pump(
          tester,
          _recipe(portions: null),
          textScale: 2,
          size: const Size(320, 6000),
        );
        expect(find.byKey(dontKnow), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('no other box has the button', (tester) async {
        await pump(tester, _recipe(instructions: const []));
        expect(box(ImportGap.steps), findsOneWidget);
        expect(
          find.byKey(const ValueKey('importGap.steps.dontKnow')),
          findsNothing,
        );
      });
    });

    testWidgets('each way names its gap to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, _recipe(instructions: const []));

      expect(find.bySemanticsLabel('Fota stegen'), findsOneWidget);
      expect(find.bySemanticsLabel('Klistra in stegen'), findsOneWidget);
      expect(find.bySemanticsLabel('Skriv stegen själv'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('large text on a narrow phone stacks the ways', (
      tester,
    ) async {
      await pump(
        tester,
        _recipe(instructions: const []),
        textScale: 2,
        size: const Size(320, 6000),
      );

      final photo = tester.getTopLeft(way(ImportGap.steps, 'photo'));
      final write = tester.getTopLeft(way(ImportGap.steps, 'write'));
      expect(write.dx, photo.dx);
      expect(write.dy, greaterThan(photo.dy));
      expect(tester.takeException(), isNull);
    });
  });
}
