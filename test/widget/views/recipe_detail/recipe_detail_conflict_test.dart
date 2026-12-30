// A conflict on your own recipe, in recipe detail (P5-U27).
//
// The waiting row and its sheet carry the conflict, scoped by the recipe's
// id. PQ-02 = A: a shared recipe gets the same view.
//
// Harness copied from test/widget/views/recipe_detail_read_only_test.dart.

library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/models/realtime/overwritten_version.dart';
import 'package:butlery/services/realtime/overwritten_version_service.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

// Minimal CookSnapService fake — gallery only needs its stream.
class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

class _MockRealtimeSyncService extends Mock implements RealtimeSyncService {}

class _MockOverwrittenVersionService extends Mock
    implements OverwrittenVersionService {}

class _MockRecipeSuggestionService extends Mock
    implements RecipeSuggestionService {}

RecipeSuggestion _suggestion(
  String recipeId, {
  required String ownerId,
  required String suggesterId,
  RecipeSuggestionStatus status = RecipeSuggestionStatus.pending,
}) => RecipeSuggestion(
  id: 'suggestion-$recipeId-$suggesterId',
  recipeId: recipeId,
  ownerId: ownerId,
  suggesterId: suggesterId,
  suggestion: const {},
  status: status,
  createdAt: DateTime.now().toUtc(),
  expiresAt: DateTime.now().toUtc().add(RecipeSuggestion.keptFor),
);

OverwrittenVersion _kept(String recipeId) => OverwrittenVersion(
  id: 'kept-$recipeId',
  ownerId: _testUserId,
  entity: ConflictEntity.recipeOwn,
  resourceType: RealtimeResourceType.recipe,
  resourceId: recipeId,
  version: const {},
  overwrittenBy: _friendUserId,
  overwrittenByName: 'Per',
  overwrittenAt: DateTime.now().toUtc(),
  expiresAt: DateTime.now().toUtc().add(OverwrittenVersion.keptFor),
);

class _FakeResource extends Fake implements RealtimeResource {
  _FakeResource([this.lastEditedByDisplayName = 'Per']);

  @override
  final String lastEditedByDisplayName;
}

ConflictEvent _event(String docId) => ConflictEvent(
  collectionPath: 'recipes',
  docId: docId,
  localValue: _FakeResource(),
  remoteValue: _FakeResource('Per'),
  chosenStrategy: ConflictResolutionStrategy.remoteWon,
  entity: ConflictEntity.recipeOwn,
  occurredAt: DateTime(2026, 9, 23),
);

const _testUserId = 'test-user-123';
const _friendUserId = 'friend-user-456';

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockUserService userService;
  late MockSocialRecipeViewModel socialVm;
  late Recipe ownedRecipe;
  late Recipe friendRecipe;
  late StreamController<ConflictEvent> conflicts;
  late _MockOverwrittenVersionService overwritten;
  late List<OverwrittenVersion> keptVersions;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
    registerFallbackValue(ConflictEntity.recipeOwn);
    // Mocktail requires a fallback value for any() matchers on SocialRequest.
    registerFallbackValue(
      SocialRequest(
        id: 'fallback',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: 'from',
        toUserId: 'to',
      ),
    );
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();

    // An owned recipe: favorite toggle is visible (readOnly defaults to false).
    ownedRecipe = RecipeFactory.build(
      id: 'recipe-owned-1',
      title: 'Ägda Pannkakor',
      createdBy: _testUserId,
      ingredients: ['mjöl', 'mjölk', 'ägg'],
      instructions: ['Blanda.', 'Stek.'],
    );

    // A friend's recipe: createdBy differs from test user → showForkInAppBar
    // returns true so test-recipe-detail-save-copy appears; readOnly:true hides
    // the favorite toggle.
    friendRecipe = RecipeFactory.build(
      id: 'recipe-friend-1',
      title: 'Vännens Pasta',
      createdBy: _friendUserId,
      ingredients: ['pasta', 'tomatsås', 'ost'],
      instructions: ['Koka pasta.', 'Häll på sås.'],
    );

    recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(
      recipes: [ownedRecipe, friendRecipe],
      isInitialized: true,
    );
    when(
      () => recipeService.toggleFavorite(any(), any()),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );

    userService = MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);

    socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.initialize()).thenAnswer((_) async {});
    when(() => socialVm.refreshComments(any())).thenAnswer((_) async {});
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(socialVm);

    final offlineService = MockOfflineService();
    when(() => offlineService.isOnline).thenReturn(true);
    when(() => offlineService.addListener(any())).thenReturn(null);
    when(() => offlineService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offlineService);

    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());

    final realtime = _MockRealtimeSyncService();
    when(() => realtime.conflictStream).thenAnswer((_) => conflicts.stream);
    TestServiceLocator.registerMock<RealtimeSyncService>(realtime);

    keptVersions = const [];
    overwritten = _MockOverwrittenVersionService();
    when(
      () => overwritten.watch(
        entity: any(named: 'entity'),
        resourceId: any(named: 'resourceId'),
      ),
    ).thenAnswer((inv) {
      final id = inv.namedArguments[#resourceId] as String?;
      return Stream.value([
        for (final v in keptVersions)
          if (v.resourceId == id) v,
      ]);
    });
    TestServiceLocator.registerMock<OverwrittenVersionService>(overwritten);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Widget localize(Widget home, {ThemeData? theme}) {
    return MaterialApp(
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: theme ?? AppTheme.lightTheme,
      home: home,
    );
  }

  Future<void> pumpView(
    WidgetTester tester,
    Widget view, {
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(localize(view, theme: theme));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  // P5-U26b: Återställ in the owner's overflow menu, only while a version of
  // this recipe is kept (PQ-01 = A).
  group('RecipeDetailView — Återställ (P5-U26b)', () {
    const restoreRow = ValueKey('test-recipe-detail-restore-version');

    Future<void> openMore(WidgetTester tester) async {
      // The menu's existing rows (edit, add to menu, ...) are plain Rows and
      // overflow under the test font's wide glyphs; that is not this unit's
      // row, which is Flexible. Only that layout report is set aside here.
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          return;
        }
        previous?.call(details);
      };
      addTearDown(() => FlutterError.onError = previous);
      await tester.tap(find.byIcon(ButleryIcons.moreVertical));
      await tester.pumpAndSettle();
    }

    testWidgets('a kept version of this recipe adds the row', (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      keptVersions = [_kept(ownedRecipe.id)];
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      verifyNever(
        () => overwritten.watch(
          entity: any(named: 'entity'),
          resourceId: any(named: 'resourceId'),
        ),
      );
      await openMore(tester);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(RecipeDetailView)),
      );
      expect(find.byKey(restoreRow), findsOneWidget);
      expect(find.text(l10n.overwrittenRestoreAction), findsOneWidget);
      verify(
        () => overwritten.watch(
          entity: ConflictEntity.recipeOwn,
          resourceId: ownedRecipe.id,
        ),
      ).called(1);
    });

    testWidgets('nothing kept, no row', (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      keptVersions = [_kept(friendRecipe.id)];
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      await openMore(tester);

      expect(find.byKey(restoreRow), findsNothing);
    });

    testWidgets("someone else's recipe never gets the row", (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      keptVersions = [_kept(friendRecipe.id)];
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );
      await openMore(tester);

      expect(find.byKey(restoreRow), findsNothing);
      verifyNever(
        () => overwritten.watch(
          entity: any(named: 'entity'),
          resourceId: any(named: 'resourceId'),
        ),
      );
    });
  });

  Future<void> openWaitingSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(RecipeWaitingRow.rowKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('RecipeDetailView — conflict (P5-U27)', () {
    testWidgets('a conflict on this recipe is a row in the waiting sheet', (
      tester,
    ) async {
      // Created on the test's clock so its events are delivered by pump.
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      expect(tester.takeException(), isNull);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(RecipeDetailView)),
      );
      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);

      conflicts.add(_event(ownedRecipe.id));
      await tester.pump();
      await tester.pump();

      expect(find.text(l10n.recipeWaitingRow(1)), findsOneWidget);
      await openWaitingSheet(tester);
      expect(find.text(l10n.recipeWaitingSheetTitle), findsOneWidget);
      expect(find.text(l10n.recipeWaitingConflict('Per')), findsOneWidget);
      expect(find.text(l10n.recipeWaitingSee), findsOneWidget);
    });

    testWidgets('a conflict on another recipe leaves this page alone', (
      tester,
    ) async {
      // Created on the test's clock so its events are delivered by pump.
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));

      conflicts.add(_event(friendRecipe.id));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });

    testWidgets('a shared recipe of someone else gets the same row '
        '(PQ-02 = A)', (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(RecipeDetailView)),
      );

      conflicts.add(_event(friendRecipe.id));
      await tester.pump();
      await tester.pump();

      await openWaitingSheet(tester);
      expect(find.text(l10n.recipeWaitingConflict('Per')), findsOneWidget);
    });
  });

  // P5-U27b: someone else's shared recipe. The owner's version stays and the
  // edit is a suggestion behind "Se ditt förslag" for 7 days
  group('RecipeDetailView — suggestions (P5-U27b)', () {
    late _MockRecipeSuggestionService suggestions;
    late List<RecipeSuggestion> mine;
    late List<RecipeSuggestion> toMe;

    setUp(() {
      mine = const [];
      toMe = const [];
      suggestions = _MockRecipeSuggestionService();
      when(
        () => suggestions.watchMine(any()),
      ).thenAnswer(
        (inv) => Stream.value([
          for (final s in mine)
            if (s.recipeId == inv.positionalArguments.first) s,
        ]),
      );
      when(
        () => suggestions.watchPendingToMe(any()),
      ).thenAnswer(
        (inv) => Stream.value([
          for (final s in toMe)
            if (s.recipeId == inv.positionalArguments.first) s,
        ]),
      );
      TestServiceLocator.registerMock<RecipeSuggestionService>(suggestions);
    });

    testWidgets(
      'a kept suggestion turns the conflict row into "Se ditt förslag"',
      (
        tester,
      ) async {
        conflicts = StreamController<ConflictEvent>.broadcast();
        addTearDown(conflicts.close);
        await pumpView(
          tester,
          RecipeDetailView(recipe: friendRecipe, readOnly: true),
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(RecipeDetailView)),
        );

        conflicts.add(
          ConflictEvent(
            collectionPath: 'recipes',
            docId: friendRecipe.id,
            localValue: _FakeResource('Mia'),
            remoteValue: _FakeResource('Per'),
            chosenStrategy: ConflictResolutionStrategy.remoteWon,
            entity: ConflictEntity.recipeShared,
            occurredAt: DateTime(2026, 9, 26),
            suggestionId: 'suggestion-1',
          ),
        );
        await tester.pump();
        await tester.pump();

        await openWaitingSheet(tester);
        expect(find.text(l10n.conflictBannerTitleSuggestion), findsOneWidget);
        expect(find.text(l10n.recipeSuggestionSeeMine), findsOneWidget);
        expect(
          find.textContaining(l10n.conflictBannerTitleRecipe),
          findsNothing,
        );
      },
    );

    void shareOwnedRecipe() {
      ownedRecipe = ownedRecipe.copyWith(type: RecipeType.shared);
      recipeService.setRecipeState(
        recipes: [ownedRecipe, friendRecipe],
        isInitialized: true,
      );
    }

    testWidgets('the owner sees a waiting suggestion with "Se"', (
      tester,
    ) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      toMe = [
        _suggestion(
          ownedRecipe.id,
          ownerId: _testUserId,
          suggesterId: _friendUserId,
        ),
      ];
      shareOwnedRecipe();
      // The name comes from the suggester's id through the owner's friends,
      // never from text stored with the suggestion.
      (TestServiceLocator.get<UnifiedFriendsService>()
              as MockUnifiedFriendsService)
          .setFriendsState(
            friends: [
              MockFactory.createUserProfile(
                userId: _friendUserId,
                displayName: 'Mia',
              ),
            ],
          );
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      await tester.pump();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(RecipeDetailView)),
      );

      await openWaitingSheet(tester);
      expect(find.text(l10n.recipeWaitingSuggestion('Mia')), findsOneWidget);
      expect(find.text(l10n.recipeWaitingSee), findsOneWidget);
      verifyNever(() => suggestions.watchMine(any()));
    });

    testWidgets('the suggester gets a waiting row and no owner decision', (
      tester,
    ) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      mine = [
        _suggestion(
          friendRecipe.id,
          ownerId: _friendUserId,
          suggesterId: _testUserId,
        ),
      ];
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsOneWidget);
      verifyNever(() => suggestions.watchPendingToMe(any()));
    });

    // BUT-2107: an empty socialData.ownerId is a missing owner, so the
    // creator decides who the notice is for.
    testWidgets('an empty owner id with me as creator still reads as the '
        'owner', (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      toMe = [
        _suggestion(
          ownedRecipe.id,
          ownerId: _testUserId,
          suggesterId: _friendUserId,
        ),
      ];
      final emptyOwner = RecipeFactory.build(
        id: ownedRecipe.id,
        createdBy: _testUserId,
        socialData: const RecipeSocialData(
          ownerId: '',
          categoryIds: ['group-1'],
        ),
      );
      recipeService.setRecipeState(
        recipes: [emptyOwner, friendRecipe],
        isInitialized: true,
      );
      await pumpView(tester, RecipeDetailView(recipe: emptyOwner));
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsOneWidget);
      verifyNever(() => suggestions.watchMine(any()));
    });

    testWidgets('an empty owner id with someone else as creator reads as '
        'theirs', (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      mine = [
        _suggestion(
          friendRecipe.id,
          ownerId: _friendUserId,
          suggesterId: _testUserId,
        ),
      ];
      final emptyOwner = RecipeFactory.build(
        id: friendRecipe.id,
        createdBy: _friendUserId,
        socialData: const RecipeSocialData(ownerId: ''),
      );
      await pumpView(
        tester,
        RecipeDetailView(recipe: emptyOwner, readOnly: true),
      );
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsOneWidget);
      verifyNever(() => suggestions.watchPendingToMe(any()));
    });

    // The row counts the owner's waiting suggestion here, so a missing row
    // can only come from the mount condition.
    testWidgets('the owner gets the waiting row', (tester) async {
      shareOwnedRecipe();
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      toMe = [
        _suggestion(
          ownedRecipe.id,
          ownerId: _testUserId,
          suggesterId: _friendUserId,
        ),
      ];
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsOneWidget);
    });

    testWidgets('a recipe I do not own gets no waiting row', (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      toMe = [
        _suggestion(
          friendRecipe.id,
          ownerId: _testUserId,
          suggesterId: _friendUserId,
        ),
      ];
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });

    testWidgets('a public copy gets no waiting row', (tester) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      toMe = [
        _suggestion(
          ownedRecipe.id,
          ownerId: _testUserId,
          suggesterId: _friendUserId,
        ),
      ];
      await pumpView(
        tester,
        RecipeDetailView(recipe: ownedRecipe, publicCopy: true),
      );
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });

    testWidgets('an unshared private recipe starts no suggestions listener', (
      tester,
    ) async {
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      verifyNever(() => suggestions.watchPendingToMe(any()));
      verifyNever(() => suggestions.watchMine(any()));
    });

    testWidgets('nothing kept, no line', (tester) async {
      shareOwnedRecipe();
      conflicts = StreamController<ConflictEvent>.broadcast();
      addTearDown(conflicts.close);
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      await tester.pump();

      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });
  });
}
