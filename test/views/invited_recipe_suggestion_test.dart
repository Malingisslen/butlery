// BUT-2660: the recipe editor on a recipe the user is invited to. It suggests
// a photo, a source and tags beside the text (FO-12, FO-13), refuses a tag
// about an allergen or a diet, and closes when the invitation ends.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_suggestion_draft.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/widgets/recipe/recipe_form/suggestion_fields.dart';
import 'package:butlery/widgets/recipe/related_recipes_editor.dart';
import 'package:butlery/widgets/tagging/personal_tag_selector.dart';

import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/factories/mock_factory.dart';
import '../infrastructure/helpers/image_upload_service_from_get_it.dart';
import '../infrastructure/helpers/widget_test_app.dart';
import '../infrastructure/mocks/production_mocks.dart' as mocks;
import '../test_support/base_unit_test.dart';
import '../test_support/invited_recipes.dart';

class _MockRealtimeSyncService extends Mock implements RealtimeSyncService {}

class _MockSuggestions extends Mock implements RecipeSuggestionService {}

class _MockStorage extends Mock implements StorageService {}

class _MockPicker extends Mock implements ImagePickerService {}

/// A picked file without real disk reads; null bytes cannot be read.
class _MemoryFile extends Fake implements File {
  _MemoryFile(this.bytes);

  final Uint8List? bytes;

  @override
  String get path => 'a.png';

  @override
  Future<Uint8List> readAsBytes() async =>
      bytes ?? (throw const FileSystemException('unreadable'));
}

class _Recipes extends mocks.MockUnifiedRecipeService {
  final states = StreamController<RecipeServiceState>.broadcast();

  @override
  Stream<RecipeServiceState> get stateStream => states.stream;
}

const _me = 'test-user-123';
const _uploaded = 'https://firebasestorage.example/suggestion_1.jpg';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

final _sent = RecipeSuggestion(
  id: 's1',
  recipeId: 'r1',
  ownerId: 'anna',
  suggesterId: _me,
  suggestion: const {},
  status: RecipeSuggestionStatus.pending,
  createdAt: DateTime.utc(2026, 12, 20),
  expiresAt: DateTime.utc(2026, 12, 27),
);

Recipe _invited({List<String> images = const []}) {
  final base = invitedRecipe('r1', title: 'Annas gryta');
  return base.copyWith(
    description: 'Mustig',
    ingredients: const ['2 dl grädde', '1 lök'],
    structuredIngredients: const [
      RecipeIngredient(name: '2 dl grädde', raw: '2 dl grädde', section: 'Sås'),
      RecipeIngredient(name: '1 lök', raw: '1 lök'),
    ],
    instructions: const ['Hacka', 'Koka'],
    portions: 4,
    timeMinutes: 30,
    imageUrls: images,
    sourceUrl: 'https://recept.example/gryta',
    tagResult: TagResult(
      tags: const {'gryta', 'mjölk'},
      allergenStatus: const {},
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime(2026),
      generatorVersion: '2.4.10',
    ),
    tagOverrides: const TagOverrides(addedTags: {'fredag'}),
  );
}

void main() {
  final l10n = AppLocalizationsSv();
  late mocks.MockPersonalRecipeOperations personal;
  late _MockSuggestions suggestions;
  late _MockStorage storage;
  late _Recipes recipes;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(_invited());
    registerFallbackValue(Uint8List(0));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.initialize();
    TestServiceLocator.registerMock<AuthService>(
      MockFactory.createAuthService(isAuthenticated: true, userId: _me),
    );
    TestServiceLocator.registerMock<PermissionService>(
      MockFactory.createPermissionService(currentUserId: _me),
    );
    TestServiceLocator.registerMock<SocialRecipeService>(
      MockFactory.createSocialRecipeService(),
    );
    TestServiceLocator.registerFactory<CollaborativeStatusViewModel>(
      CollaborativeStatusViewModel.new,
    );
    TestServiceLocator.registerMock<ImageUploadService>(
      imageUploadServiceFromGetIt(),
    );
    final tags = mocks.MockPersonalTagService();
    TestServiceLocator.registerMock<PersonalTagService>(tags);
    TestServiceLocator.registerMock<OfflineService>(
      OfflineService(authRepository: TestServiceLocator.get<AuthRepository>()),
    );
    TestServiceLocator.registerFactory<PersonalTagViewModel>(
      () => PersonalTagViewModel(service: tags),
    );

    personal = mocks.MockPersonalRecipeOperations();
    when(
      () => personal.addUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.success());
    recipes = _Recipes()
      ..setRecipeState(isInitialized: true, personalOperations: personal);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);

    final sync = _MockRealtimeSyncService();
    when(
      () => sync.conflictStream,
    ).thenAnswer((_) => const Stream<ConflictEvent>.empty());
    TestServiceLocator.registerMock<RealtimeSyncService>(sync);

    storage = _MockStorage();
    when(
      () => storage.uploadImageBytes(
        any(),
        any(),
        any(),
        prefix: any(named: 'prefix'),
      ),
    ).thenAnswer((_) async => _uploaded);
    when(() => storage.deleteImage(any())).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<StorageService>(storage);

    suggestions = _MockSuggestions();
    when(
      () => suggestions.suggestEdit(
        edited: any(named: 'edited'),
        ownerId: any(named: 'ownerId'),
        suggesterId: any(named: 'suggesterId'),
        original: any(named: 'original'),
      ),
    ).thenAnswer((call) async {
      // As the service does: an unchanged recipe is not sent.
      final changes = RecipeSuggestionChanges.between(
        call.namedArguments[#original] as Recipe,
        call.namedArguments[#edited] as Recipe,
      );
      if (changes.isEmpty) throw const RecipeSuggestionEmpty();
      return _sent;
    });
    TestServiceLocator.registerMock<RecipeSuggestionService>(suggestions);
  });

  tearDown(() async {
    await recipes.states.close();
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(BaseUnitTest.teardownUnit);

  Future<void> openEditor(WidgetTester tester, Recipe recipe) async {
    // Tall enough that the whole (lazy) form is built.
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    recipes.setLibraryRecipes([recipe]);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EditRecipeView(recipe: recipe),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapSend(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('recipe-form-save')));
    await tester.pumpAndSettle();
  }

  RecipeSuggestionChanges sentChanges() {
    final args = verify(
      () => suggestions.suggestEdit(
        edited: captureAny(named: 'edited'),
        ownerId: 'anna',
        suggesterId: _me,
        original: captureAny(named: 'original'),
      ),
    ).captured.cast<Recipe>();
    final edited = args.firstWhere((r) => !identical(r, args.last));
    return RecipeSuggestionChanges.between(args.last, edited);
  }

  Finder field(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(TextFormField),
  );

  Future<void> addTag(WidgetTester tester, String tag) async {
    if (find
        .byKey(const ValueKey('suggestion-tag-new'))
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('suggestion-tag-new')));
      await tester.pumpAndSettle();
    }
    await tester.enterText(field('suggestion-tag-input'), tag);
    await tester.tap(find.byKey(const ValueKey('suggestion-tag-add')));
    await tester.pumpAndSettle();
  }

  testWidgets('shows who decides, and offers photo, source and tags but not '
      'what is the owner\'s or the reader\'s own', (tester) async {
    await openEditor(tester, _invited());

    expect(find.text('Du föreslår en ändring'), findsOneWidget);
    expect(find.text('Anna väljer om den tas in.'), findsOneWidget);
    expect(find.text('Föreslå en bild'), findsOneWidget);
    expect(
      find.text(
        'Näringsvärdena räknas om när ingredienser eller portioner ändras.',
      ),
      findsOneWidget,
    );
    expect(find.text('Källa'), findsOneWidget);
    expect(find.text('https://recept.example/gryta'), findsOneWidget);
    expect(find.byKey(const ValueKey('suggestion-tag-gryta')), findsOneWidget);
    expect(find.byKey(const ValueKey('suggestion-tag-fredag')), findsOneWidget);
    // Allergens and diets are not tags here.
    expect(find.byKey(const ValueKey('suggestion-tag-mjölk')), findsNothing);

    expect(find.text(l10n.recipeSuggestionCoversText), findsNothing);
    expect(find.byType(PersonalTagSelector), findsNothing);
    expect(find.text(l10n.recipeRating), findsNothing);
    expect(find.byType(RelatedRecipesEditor), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an untouched form is not a suggestion', (tester) async {
    await openEditor(tester, _invited());
    await tapSend(tester);

    expect(find.byType(EditRecipeView), findsOneWidget);
    expect(
      find.textContaining('Du har inte ändrat något i receptet.'),
      findsOneWidget,
    );
    expect(find.text(l10n.commonRetry), findsNothing);
  });

  testWidgets('sends what was changed, and only that', (tester) async {
    await openEditor(tester, _invited());
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Annas gryta'),
      'Annas goda gryta',
    );
    await tester.enterText(field('suggestion-source'), '');
    await addTag(tester, 'Snabbt');
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('suggestion-tag-gryta')),
        matching: find.byTooltip('Ta bort Gryta'),
      ),
    );
    await tester.pumpAndSettle();
    await tapSend(tester);

    final changes = sentChanges();
    expect(changes.fields, {'title', 'sourceUrl'});
    expect(changes.tagsAdded, ['snabbt']);
    expect(changes.tagsRemoved, ['gryta']);
    expect(find.text(l10n.recipeSuggestionSent), findsOneWidget);
    verifyNever(() => personal.updateUnifiedRecipe(any()));
    verifyNever(() => personal.addUnifiedRecipe(any()));
  });

  testWidgets('a tag about an allergen or a diet is refused in words', (
    tester,
  ) async {
    await openEditor(tester, _invited());
    for (final tag in ['Glutenfri', 'vegansk', 'utan mjölk']) {
      await addTag(tester, tag);
      expect(
        find.text('Taggar om allergener och kost kan bara ägaren ändra.'),
        findsOneWidget,
        reason: tag,
      );
    }
    // Left in the field, it stops the sending instead of being dropped.
    await tapSend(tester);
    expect(find.byType(EditRecipeView), findsOneWidget);
    verifyNever(
      () => suggestions.suggestEdit(
        edited: any(named: 'edited'),
        ownerId: any(named: 'ownerId'),
        suggesterId: any(named: 'suggesterId'),
        original: any(named: 'original'),
      ),
    );
  });

  group('a photo', () {
    late File file;

    setUp(() {
      file = File('${Directory.systemTemp.createTempSync('sugg').path}/a.png')
        ..writeAsBytesSync(_png);
    });

    tearDown(() => file.parent.deleteSync(recursive: true));

    RecipeSuggestionDraft draft(WidgetTester tester) => tester
        .widget<SuggestionPhotoField>(find.byType(SuggestionPhotoField))
        .suggestion;

    Future<void> pick(WidgetTester tester) async {
      await tester.runAsync(() => draft(tester).pickPhoto(file));
      await tester.pumpAndSettle();
    }

    testWidgets('is uploaded as a suggestion before it is sent', (
      tester,
    ) async {
      await openEditor(tester, _invited());
      await pick(tester);
      expect(find.text('Föreslå en bild'), findsNothing);
      await tapSend(tester);

      verify(
        () => storage.uploadImageBytes(any(), _me, any(), prefix: 'suggestion'),
      ).called(1);
      expect(sentChanges().fields, {'imageUrls'});
      verifyNever(() => storage.deleteImage(any()));
    });

    testWidgets('that cannot be uploaded stops the sending, and the form '
        'keeps it', (tester) async {
      when(
        () => storage.uploadImageBytes(
          any(),
          any(),
          any(),
          prefix: any(named: 'prefix'),
        ),
      ).thenThrow(StateError('offline'));
      await openEditor(tester, _invited());
      await pick(tester);
      await tapSend(tester);

      expect(
        find.textContaining(
          'Bilden kunde inte skickas, så förslaget är inte skickat.',
        ),
        findsOneWidget,
      );
      expect(draft(tester).photo, isNotNull);
      expect(find.text(l10n.commonRetry), findsOneWidget);
      verifyNever(
        () => suggestions.suggestEdit(
          edited: any(named: 'edited'),
          ownerId: any(named: 'ownerId'),
          suggesterId: any(named: 'suggesterId'),
          original: any(named: 'original'),
        ),
      );
    });

    testWidgets('is taken back when the suggestion is not kept', (
      tester,
    ) async {
      when(
        () => suggestions.suggestEdit(
          edited: any(named: 'edited'),
          ownerId: any(named: 'ownerId'),
          suggesterId: any(named: 'suggesterId'),
          original: any(named: 'original'),
        ),
      ).thenThrow(StateError('offline'));
      await openEditor(tester, _invited());
      await pick(tester);
      await tapSend(tester);

      verify(() => storage.deleteImage(_uploaded)).called(1);
      expect(
        find.textContaining(l10n.recipeSuggestionSendFailed),
        findsOneWidget,
      );
    });

    testWidgets('is picked from the gallery and shown; a file that cannot be '
        'read is said and leaves the one before', (tester) async {
      final picker = _MockPicker();
      File picked = _MemoryFile(_png);
      when(
        () => picker.pickImageWithOutcome(
          ImageSource.gallery,
          rationale: any(named: 'rationale'),
          enableCrop: true,
        ),
      ).thenAnswer(
        (_) async => ImagePickOutcome(
          permission: OsPermissionOutcome.granted,
          files: [picked],
        ),
      );
      TestServiceLocator.registerMock<ImagePickerService>(picker);
      await openEditor(tester, _invited());

      Future<void> choose() async {
        await tester.tap(find.byKey(const ValueKey('suggestion-photo-pick')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.commonSelectFromGallery));
        await tester.pumpAndSettle();
      }

      picked = _MemoryFile(null);
      await choose();
      expect(
        find.textContaining(l10n.recipeSuggestionPhotoFailed),
        findsOneWidget,
      );
      expect(draft(tester).photo, isNull);

      picked = _MemoryFile(_png);
      await choose();
      expect(draft(tester).photo, _png);
      expect(
        find.byKey(const ValueKey('suggestion-photo-remove')),
        findsOneWidget,
      );
    });

    testWidgets('counts as an unsaved change', (tester) async {
      await openEditor(tester, _invited());
      await pick(tester);
      expect(draft(tester).hasChanges, isTrue);
      await tester.tap(find.byKey(const ValueKey('suggestion-photo-remove')));
      await tester.pumpAndSettle();
      expect(draft(tester).hasChanges, isFalse);
      expect(find.text('Föreslå en bild'), findsOneWidget);
    });

    testWidgets('is not offered on a recipe that has five', (tester) async {
      await openEditor(
        tester,
        _invited(images: [for (var i = 0; i < 5; i++) 'https://a.example/$i']),
      );
      expect(find.text('Föreslå en bild'), findsNothing);
    });
  });

  group('the invitation ends with the form open', () {
    Future<void> end(WidgetTester tester) async {
      // The real stream starts with what the library holds.
      recipes.states.add(const RecipeStateData(recipes: []));
      await tester.pumpAndSettle();
      recipes.setLibraryRecipes(const []);
      recipes.states.add(const RecipeStateData(recipes: []));
      await tester.pumpAndSettle();
    }

    testWidgets('nothing written: it closes and says why', (tester) async {
      await openEditor(tester, _invited());
      recipes.states.add(const RecipeStateData(recipes: []));
      await tester.pumpAndSettle();
      expect(find.byType(EditRecipeView), findsOneWidget);

      await end(tester);
      expect(find.byType(EditRecipeView), findsNothing);
      expect(
        find.text(
          'Du är inte längre inbjuden till receptet, så det går inte att '
          'föreslå ändringar.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('only a tag added: that too is offered as a copy', (
      tester,
    ) async {
      await openEditor(tester, _invited());
      await addTag(tester, 'snabbt');
      await end(tester);

      expect(
        find.byKey(const ValueKey('role-lowered-save-copy')),
        findsOneWidget,
      );
    });

    testWidgets('something written: it is offered as a copy of one\'s own', (
      tester,
    ) async {
      await openEditor(tester, _invited());
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Annas gryta'),
        'Min gryta',
      );
      await tester.pumpAndSettle();
      await end(tester);

      expect(
        find.text('Du är inte längre inbjuden till receptet'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Förslaget kan inte skickas längre. Du kan spara det du har skrivit '
          'som en egen kopia.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('role-lowered-save-copy')));
      await tester.pumpAndSettle();
      final copy =
          verify(() => personal.addUnifiedRecipe(captureAny())).captured.single
              as Recipe;
      expect(copy.id, isNot('r1'));
      expect(copy.title, 'Min gryta');
      expect(copy.invitation, isNull);
    });
  });
}
