// "Väntar på dig": the sheet behind the recipe page's notice row. It must keep
// every action the three old banners had: the conflict choice, the suggestion,
// the share request (accept and dismiss) and the way to the comments.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/services/social/modules/recipe_share_request_module.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/recipe/recipe_suggestion_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row_host.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/user_profile_factory.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../test_support/invited_recipes.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

const _ownerId = 'test-user-123';
const _otherId = 'friend-2';
const _recipeId = 'recipe-1';

class _MockRealtimeSyncService extends Mock implements RealtimeSyncService {}

class _MockRecipeSuggestionService extends Mock
    implements RecipeSuggestionService {}

class _MockShareRequestModule extends Mock
    implements RecipeShareRequestModule {}

class _FakeResource extends Fake implements RealtimeResource {
  @override
  String get lastEditedByDisplayName => 'Per';
}

class _Profiles extends Fake implements ProfileDirectory {
  @override
  Future<UserProfile?> getUserProfile(String userId) async =>
      UserProfileFactory.build(uid: userId, displayName: 'Gunnar');
}

class _PushCounter extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

Widget _app(Widget home, {NavigatorObserver? observer}) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  theme: AppTheme.lightTheme,
  navigatorObservers: [?observer],
  home: Scaffold(body: home),
);

void main() {
  group('RecipeWaitingSheet', () {
    testWidgets('draws each item and forwards action and dismiss', (
      tester,
    ) async {
      var seen = 0;
      var dismissed = 0;
      await tester.pumpWidget(
        _app(
          RecipeWaitingSheet(
            items: [
              RecipeWaitingItem(
                key: 'a',
                text: 'Första',
                actionLabel: 'Se',
                onAction: () => seen++,
              ),
              RecipeWaitingItem(
                key: 'b',
                text: 'Andra',
                actionLabel: 'Dela',
                onAction: () {},
                onDismiss: () => dismissed++,
              ),
            ],
          ),
        ),
      );

      expect(find.text('Väntar på dig'), findsOneWidget);
      expect(find.text('Första'), findsOneWidget);
      expect(find.text('Andra'), findsOneWidget);
      // Only the row that can be turned down has a dismiss.
      expect(find.byKey(const ValueKey('a.dismiss')), findsNothing);

      // U-13: the rows stand in the sheet's white card.
      expect(
        find.ancestor(
          of: find.text('Första'),
          matching: find.byType(ButlerySheetCard),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('a.action')));
      await tester.tap(find.byKey(const ValueKey('b.dismiss')));
      expect(seen, 1);
      expect(dismissed, 1);
    });
  });

  group('RecipeWaitingRow people', () {
    testWidgets('draws at most three avatars', (tester) async {
      await tester.pumpWidget(
        _app(
          RecipeWaitingRow(
            count: 4,
            onTap: () {},
            people: [
              for (final n in ['Anna', 'Berit', 'Cecilia', 'Doris'])
                RecipeWaitingPerson(name: n),
            ],
          ),
        ),
      );

      expect(find.byType(AvatarCircle), findsNWidgets(3));
    });
  });

  group('RecipeWaitingRowHost sheet', () {
    late MockSocialRecipeViewModel socialVm;
    late StreamController<ConflictEvent> conflicts;
    late _MockRealtimeSyncService realtime;
    late _MockRecipeSuggestionService suggestions;
    late _MockShareRequestModule shareModule;
    late List<RecipeSuggestion> pending;
    late List<RecipeSuggestion> mine;
    late List<RecipeComment> comments;
    late ConflictEvent? queued;
    final marker = DateTime(2026, 12, 10, 12);

    setUpAll(() {
      production.ServiceLocator.initialize(DIContainer());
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
      SharedPreferences.setMockInitialValues({});
      await TestServiceLocator.initialize();
      pending = [];
      mine = [];
      comments = [];
      queued = null;
      conflicts = StreamController<ConflictEvent>.broadcast();

      socialVm = MockSocialRecipeViewModel();
      when(() => socialVm.topLevelComments).thenAnswer((_) => comments);

      realtime = _MockRealtimeSyncService();
      when(() => realtime.conflictStream).thenAnswer((_) => conflicts.stream);
      when(
        () => realtime.pendingQueuedConflict(any()),
      ).thenAnswer((_) => queued);
      TestServiceLocator.registerMock<RealtimeSyncService>(realtime);

      suggestions = _MockRecipeSuggestionService();
      when(
        () => suggestions.watchPendingToMe(any()),
      ).thenAnswer((_) => Stream.value(pending));
      when(
        () => suggestions.watchMine(any()),
      ).thenAnswer((_) => Stream.value(mine));
      TestServiceLocator.registerMock<RecipeSuggestionService>(suggestions);

      shareModule = _MockShareRequestModule();
      when(
        () => shareModule.acceptRecipeShareRequest(any()),
      ).thenAnswer((_) async => true);
      TestServiceLocator.registerMock<RecipeShareRequestModule>(shareModule);
    });

    tearDown(() async {
      await conflicts.close();
      await TestServiceLocator.reset();
    });

    RecipeSuggestion ownSuggestion(RecipeSuggestionStatus status) =>
        RecipeSuggestion(
          id: 'm1',
          recipeId: _recipeId,
          ownerId: _otherId,
          suggesterId: _ownerId,
          suggestion: const {},
          status: status,
          createdAt: DateTime.now().toUtc(),
          expiresAt: DateTime.now().toUtc().add(RecipeSuggestion.keptFor),
        );

    ConflictEvent queuedConflict() => ConflictEvent(
      collectionPath: 'recipes',
      docId: _recipeId,
      localValue: _FakeResource(),
      remoteValue: _FakeResource(),
      chosenStrategy: ConflictResolutionStrategy.remoteWon,
      entity: ConflictEntity.recipeOwn,
      origin: ConflictOrigin.queue,
      occurredAt: DateTime(2026, 12, 20),
    );

    RecipeSuggestion suggestion() => RecipeSuggestion(
      id: 's1',
      recipeId: _recipeId,
      ownerId: _ownerId,
      suggesterId: _otherId,
      suggestion: const {},
      status: RecipeSuggestionStatus.pending,
      createdAt: DateTime.now().toUtc(),
      expiresAt: DateTime.now().toUtc().add(RecipeSuggestion.keptFor),
    );

    SocialRequest request() => SocialRequest(
      id: 'req-1',
      type: SocialRequestType.recipeShareRequest,
      fromUserId: _otherId,
      toUserId: _ownerId,
      fromUserName: 'Mia',
      recipeId: _recipeId,
    );

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    Future<_PushCounter> pumpHost(
      WidgetTester tester, {
      SocialRequest? shareRequest,
      bool isOwner = true,
    }) async {
      final observer = _PushCounter();
      await tester.runAsync(
        () => const RecipeCommentSeenStore().markSeen(
          _ownerId,
          _recipeId,
          marker,
        ),
      );
      await tester.pumpWidget(
        _app(
          ChangeNotifierProvider<SocialRecipeViewModel>.value(
            value: socialVm,
            child: RecipeWaitingRowHost(
              recipeId: _recipeId,
              commentsKey: GlobalKey(),
              isOwner: isOwner,
              shareRequest: shareRequest,
            ),
          ),
          observer: observer,
        ),
      );
      await settle(tester);
      observer.pushes = 0;
      return observer;
    }

    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(find.byKey(RecipeWaitingRow.rowKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('lists the conflict first, then suggestion, share request '
        'and comments', (tester) async {
      pending = [suggestion()];
      comments = [
        RecipeComment(
          id: 'c1',
          recipeId: _recipeId,
          authorId: _otherId,
          authorDisplayName: 'Mia',
          text: 'Hej',
          createdAt: marker.add(const Duration(hours: 1)),
        ),
      ];
      await pumpHost(tester, shareRequest: request());
      conflicts.add(
        ConflictEvent(
          collectionPath: 'recipes',
          docId: _recipeId,
          localValue: _FakeResource(),
          remoteValue: _FakeResource(),
          chosenStrategy: ConflictResolutionStrategy.remoteWon,
          entity: ConflictEntity.recipeOwn,
          occurredAt: DateTime(2026, 12, 20),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('4 saker väntar på dig'), findsOneWidget);
      await openSheet(tester);

      final conflictY = tester
          .getTopLeft(find.byKey(const ValueKey('recipeWaiting.conflict')))
          .dy;
      final suggestionY = tester
          .getTopLeft(find.byKey(const ValueKey('recipeWaiting.suggestion.s1')))
          .dy;
      final shareY = tester
          .getTopLeft(find.byKey(const ValueKey('recipeWaiting.share')))
          .dy;
      final commentsY = tester
          .getTopLeft(find.byKey(const ValueKey('recipeWaiting.comments')))
          .dy;
      expect(conflictY, lessThan(suggestionY));
      expect(suggestionY, lessThan(shareY));
      expect(shareY, lessThan(commentsY));
      expect(
        find.text('Två versioner av receptet. Per ändrade samtidigt.'),
        findsOneWidget,
      );
      expect(find.text('Mia vill se det här receptet'), findsOneWidget);
      expect(find.text('1 ny kommentar'), findsOneWidget);
    });

    testWidgets('Se on a suggestion opens it as the owner', (tester) async {
      pending = [suggestion()];
      final observer = await pumpHost(tester);
      await openSheet(tester);
      observer.pushes = 0;

      await tester.tap(
        find.byKey(const ValueKey('recipeWaiting.suggestion.s1.action')),
      );
      await tester.pump();

      expect(observer.pushes, 1);
      // The suggestion view needs services this harness does not stand up.
      tester.takeException();
    });

    testWidgets('Se on the conflict opens the two-column choice', (
      tester,
    ) async {
      queued = ConflictEvent(
        collectionPath: 'recipes',
        docId: _recipeId,
        localValue: _FakeResource(),
        remoteValue: _FakeResource(),
        chosenStrategy: ConflictResolutionStrategy.remoteWon,
        entity: ConflictEntity.recipeOwn,
        occurredAt: DateTime(2026, 12, 20),
        origin: ConflictOrigin.queue,
      );
      final observer = await pumpHost(tester);
      await openSheet(tester);
      expect(
        find.text('Två versioner av receptet. Du sparade från en annan enhet.'),
        findsOneWidget,
      );
      observer.pushes = 0;

      await tester.tap(
        find.byKey(const ValueKey('recipeWaiting.conflict.action')),
      );
      await tester.pump();

      expect(observer.pushes, 1);
      tester.takeException();
    });

    testWidgets('Dela accepts the share request and the row goes', (
      tester,
    ) async {
      await pumpHost(tester, shareRequest: request());
      await openSheet(tester);

      await tester.tap(
        find.byKey(const ValueKey('recipeWaiting.share.action')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      verify(() => shareModule.acceptRecipeShareRequest(any())).called(1);
      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });

    testWidgets('dismissing the share request does not accept it', (
      tester,
    ) async {
      await pumpHost(tester, shareRequest: request());
      await openSheet(tester);

      await tester.tap(
        find.byKey(const ValueKey('recipeWaiting.share.dismiss')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      verifyNever(() => shareModule.acceptRecipeShareRequest(any()));
      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });

    testWidgets('closing a conflict lets go of the notice the service holds', (
      tester,
    ) async {
      queued = queuedConflict();
      await pumpHost(tester);
      await openSheet(tester);

      await tester.tap(
        find.byKey(const ValueKey('recipeWaiting.conflict.dismiss')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      verify(() => realtime.clearQueuedConflict(_recipeId)).called(1);
      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });

    for (final (status, text) in [
      (RecipeSuggestionStatus.pending, 'Ditt förslag väntar på ägaren.'),
      (RecipeSuggestionStatus.accepted, 'Ägaren tog in ditt förslag'),
      (RecipeSuggestionStatus.dismissed, 'Ägaren avvisade ditt förslag.'),
    ]) {
      testWidgets('the suggester is told what became of their suggestion '
          '(${status.name})', (tester) async {
        mine = [ownSuggestion(status)];
        await pumpHost(tester, isOwner: false);

        expect(find.text('1 sak väntar på dig'), findsOneWidget);
        await openSheet(tester);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('recipeWaiting.mine.m1')),
            matching: find.textContaining(text),
          ),
          findsOneWidget,
        );
        expect(find.text('Se ditt förslag'), findsOneWidget);
      });
    }

    testWidgets('a kept suggestion with a conflict for it is listed once', (
      tester,
    ) async {
      mine = [ownSuggestion(RecipeSuggestionStatus.pending)];
      await pumpHost(tester, isOwner: false);
      conflicts.add(
        ConflictEvent(
          collectionPath: 'recipes',
          docId: _recipeId,
          localValue: _FakeResource(),
          remoteValue: _FakeResource(),
          chosenStrategy: ConflictResolutionStrategy.remoteWon,
          entity: ConflictEntity.recipeShared,
          suggestionId: 'm1',
          occurredAt: DateTime(2026, 12, 20),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('1 sak väntar på dig'), findsOneWidget);
      await openSheet(tester);
      expect(
        find.byKey(const ValueKey('recipeWaiting.conflict')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('recipeWaiting.mine.m1')),
        findsNothing,
      );
    });

    testWidgets('the owner does not read their own suggestions as a '
        'suggester', (tester) async {
      mine = [ownSuggestion(RecipeSuggestionStatus.pending)];
      await pumpHost(tester);

      verifyNever(() => suggestions.watchMine(any()));
      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    });

    testWidgets('a member who is not the owner sees only the conflict', (
      tester,
    ) async {
      pending = [suggestion()];
      await pumpHost(tester, isOwner: false, shareRequest: request());
      expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
      verifyNever(() => suggestions.watchPendingToMe(any()));

      conflicts.add(
        ConflictEvent(
          collectionPath: 'recipes',
          docId: _recipeId,
          localValue: _FakeResource(),
          remoteValue: _FakeResource(),
          chosenStrategy: ConflictResolutionStrategy.remoteWon,
          entity: ConflictEntity.recipeOwn,
          occurredAt: DateTime(2026, 12, 20),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('1 sak väntar på dig'), findsOneWidget);
      await openSheet(tester);
      expect(find.byKey(const ValueKey('recipeWaiting.share')), findsNothing);
      expect(
        find.byKey(const ValueKey('recipeWaiting.suggestion.s1')),
        findsNothing,
      );
    });

    group('with recipe invitations on (BUT-2660)', () {
      setUp(() {
        TestServiceLocator.registerMock<RecipeInvitationsGate>(
          invitationsGate(() => true),
        );
        when(
          () => suggestions.diffAgainstLive(any()),
        ).thenAnswer(
          (_) async => const ConflictDiff([
            ConflictFieldDiff(
              fieldKey: 'title',
              localText: 'Ny',
              remoteText: 'Gryta',
            ),
          ]),
        );
        TestServiceLocator.registerMock<ProfileDirectory>(_Profiles());
      });

      setUpAll(() => registerFallbackValue(suggestion()));

      testWidgets('one suggestion opens at once', (tester) async {
        pending = [suggestion()];
        await pumpHost(tester);
        await openSheet(tester);

        expect(find.byType(RecipeSuggestionSheet), findsOneWidget);
        expect(find.byType(RecipeWaitingSheet), findsNothing);
      });

      testWidgets('the suggester\'s own waiting one opens at once, without a '
          'decision', (tester) async {
        mine = [ownSuggestion(RecipeSuggestionStatus.pending)];
        await pumpHost(tester, isOwner: false);
        await openSheet(tester);

        expect(find.byType(RecipeSuggestionSheet), findsOneWidget);
        expect(find.byKey(RecipeSuggestionSheet.acceptKey), findsNothing);
      });

      for (final status in [
        RecipeSuggestionStatus.accepted,
        RecipeSuggestionStatus.dismissed,
      ]) {
        testWidgets(
          'a decided one of the suggester\'s own opens the list first '
          '(${status.name})',
          (tester) async {
            mine = [ownSuggestion(status)];
            await pumpHost(tester, isOwner: false);
            await openSheet(tester);

            expect(find.byType(RecipeSuggestionSheet), findsNothing);
            expect(find.byType(RecipeWaitingSheet), findsOneWidget);
            expect(find.text('Se ditt förslag'), findsOneWidget);
          },
        );
      }

      testWidgets('a suggestion beside something else is listed, by the name '
          'of someone who is not a friend', (tester) async {
        pending = [suggestion()];
        await pumpHost(tester, shareRequest: request());
        await openSheet(tester);

        expect(find.byType(RecipeSuggestionSheet), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('recipeWaiting.suggestion.s1')),
            matching: find.textContaining('Gunnar', findRichText: true),
          ),
          findsOneWidget,
        );
      });
    });
  });
}
