import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row_host.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/widget_mocks.dart';

// The signed-in user TestServiceLocator's permission service answers with.
const _ownerId = 'test-user-123';
const _otherId = 'friend-2';
const _recipeId = 'recipe-1';
const _store = RecipeCommentSeenStore();

void main() {
  final marker = DateTime(2026, 12, 10, 12);
  late MockSocialRecipeViewModel socialVm;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.initialize();
    socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  RecipeComment comment(String id, String authorId, DateTime at) =>
      RecipeComment(
        id: id,
        recipeId: _recipeId,
        authorId: authorId,
        authorDisplayName: authorId,
        text: 'Hej',
        createdAt: at,
      );

  // SharedPreferences completes on the real event loop, which testWidgets'
  // fake clock does not advance.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }

  Future<void> markSeen(WidgetTester tester, DateTime at) async {
    await tester.runAsync(() => _store.markSeen(_ownerId, _recipeId, at));
  }

  Future<void> pumpHost(
    WidgetTester tester,
    List<RecipeComment> comments,
  ) async {
    when(() => socialVm.topLevelComments).thenReturn(comments);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ChangeNotifierProvider<SocialRecipeViewModel>.value(
            value: socialVm,
            child: RecipeWaitingRowHost(
              recipeId: _recipeId,
              shareRequestPending: false,
              shareRequestKey: GlobalKey(),
              commentsKey: GlobalKey(),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('first visit sets the marker to now and counts no old comment', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 12, 9);
    await withClock(Clock.fixed(now), () async {
      await pumpHost(tester, [
        comment('c1', _otherId, now.subtract(const Duration(days: 30))),
      ]);
    });

    expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
    final stored = await tester.runAsync(
      () => _store.lastSeen(_ownerId, _recipeId),
    );
    expect(stored, now);
  });

  testWidgets('a newer comment by someone else shows the row, singular', (
    tester,
  ) async {
    await markSeen(tester, marker);
    await pumpHost(tester, [
      comment('c1', _otherId, marker.add(const Duration(hours: 1))),
    ]);

    expect(find.byKey(RecipeWaitingRow.rowKey), findsOneWidget);
    expect(find.text('1 sak väntar på dig'), findsOneWidget);
  });

  testWidgets('several newer comments use the plural text', (tester) async {
    await markSeen(tester, marker);
    await pumpHost(tester, [
      comment('c1', _otherId, marker.add(const Duration(hours: 1))),
      comment('c2', _otherId, marker.add(const Duration(hours: 2))),
    ]);

    expect(find.text('2 saker väntar på dig'), findsOneWidget);
  });

  testWidgets('own comments and comments older than the marker do not count', (
    tester,
  ) async {
    await markSeen(tester, marker);
    await pumpHost(tester, [
      comment('c1', _ownerId, marker.add(const Duration(hours: 1))),
      comment('c2', _otherId, marker.subtract(const Duration(hours: 1))),
    ]);

    expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
  });

  testWidgets('the count drops after markSeen', (tester) async {
    await markSeen(tester, marker);
    await pumpHost(tester, [
      comment('c1', _otherId, marker.add(const Duration(hours: 1))),
    ]);
    expect(find.byKey(RecipeWaitingRow.rowKey), findsOneWidget);

    await markSeen(tester, marker.add(const Duration(hours: 2)));
    await settle(tester);

    expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
  });
}
