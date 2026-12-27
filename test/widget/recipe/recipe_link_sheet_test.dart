/// The share sheet with open recipe links (BUT-681).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/own_recipe_link.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/recipe/recipe_link_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

class _MockLinks extends Mock implements OwnRecipeLinkService {}

class _MockShare extends Mock implements ShareService {}

const _code = 'AbCdEfGhIjKlMnOpQrStUv';
const _url = 'https://butlery.se/r/$_code';
const _opened = OpenedRecipeLink(code: _code, url: _url);
const _on = OwnRecipeLink(code: _code, isOpen: true, isBlocked: false);

OwnRecipeLinkException _fail(OwnRecipeLinkFailure failure) =>
    OwnRecipeLinkException(failure);

void main() {
  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build());
  });

  late _MockLinks links;
  late _MockShare share;
  late Recipe recipe;
  late List<String> calls;

  setUp(() async {
    await TestServiceLocator.initialize();
    links = _MockLinks();
    share = _MockShare();
    TestServiceLocator.registerMock<OwnRecipeLinkService>(links);
    TestServiceLocator.registerMock<ShareService>(share);
    recipe = RecipeFactory.build(id: 'r1', title: 'Pannkakor');
    calls = [];
    when(() => links.read(any())).thenAnswer((_) async => null);
    when(() => links.open(any())).thenAnswer((_) async => _opened);
    when(
      () => share.shareOpenLink(any(), any(), copy: any(named: 'copy')),
    ).thenAnswer((_) async {});
  });
  tearDown(() async => TestServiceLocator.reset());

  Future<AppLocalizations> open(
    WidgetTester tester, {
    bool canHaveLink = true,
    bool isGuest = false,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showRecipeLinkSheet(
                  context,
                  recipe: recipe,
                  canHaveLink: canHaveLink,
                  isGuest: isGuest,
                  onFriends: () => calls.add('friends'),
                  onText: () => calls.add('text'),
                  onTodayExternal: () => calls.add('external'),
                  onTodayCopy: () => calls.add('copy'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.text('open')));
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'the sentence stands there before any tap, and one read is made',
    (
      tester,
    ) async {
      final l10n = await open(tester);

      expect(find.text(l10n.recipeLinkEveryone), findsOneWidget);
      expect(find.text(l10n.recipeShareSendLink), findsOneWidget);
      expect(find.text(l10n.recipeCopyLink), findsOneWidget);
      expect(find.text(l10n.recipeLinkStop), findsNothing);
      expect(find.text(l10n.recipeShareAsText), findsNothing);
      verify(() => links.read('r1')).called(1);
      verifyNever(() => links.open(any()));
    },
  );

  testWidgets('a recipe that cannot have a link offers text and no sentence', (
    tester,
  ) async {
    final l10n = await open(tester, canHaveLink: false);

    expect(find.byType(ButleryItemRow), findsNWidgets(2));
    expect(find.text(l10n.recipeLinkEveryone), findsNothing);
    verifyNever(() => links.read(any()));
    await tap(tester, l10n.recipeShareAsText);
    expect(calls, ['text']);
  });

  testWidgets('copying opens the link, hands it on and says so', (
    tester,
  ) async {
    final l10n = await open(tester);

    await tap(tester, l10n.recipeCopyLink);

    verify(() => share.shareOpenLink(recipe, _url, copy: true)).called(1);
    expect(find.textContaining(l10n.recipeLinkIsCopied), findsOneWidget);
    expect(find.byType(ButleryItemRow), findsNothing);
  });

  testWidgets('sending hands the address to the system share', (tester) async {
    final l10n = await open(tester);

    await tap(tester, l10n.recipeShareSendLink);

    verify(() => share.shareOpenLink(recipe, _url, copy: false)).called(1);
    expect(find.textContaining(l10n.recipeLinkIsCopied), findsNothing);
  });

  testWidgets('a link that is off on the server shares as today', (
    tester,
  ) async {
    when(
      () => links.open(any()),
    ).thenThrow(_fail(OwnRecipeLinkFailure.linksOff));
    final l10n = await open(tester);

    await tap(tester, l10n.recipeCopyLink);

    expect(calls, ['copy']);
    expect(find.byType(ButleryItemRow), findsNothing);
  });

  testWidgets('turning off and Ångra reopens the same code', (tester) async {
    when(() => links.read(any())).thenAnswer((_) async => _on);
    when(() => links.close(any())).thenAnswer((_) async => true);
    when(
      () => links.open(any(), reopenCode: any(named: 'reopenCode')),
    ).thenAnswer((_) async => _opened);
    final l10n = await open(tester);

    await tap(tester, l10n.recipeLinkStop);
    expect(find.textContaining(l10n.recipeLinkStopped), findsOneWidget);
    await tap(tester, l10n.commonUndo);

    verify(() => links.open('r1', reopenCode: _code)).called(1);
  });

  testWidgets('a close that found nothing open offers no Ångra', (
    tester,
  ) async {
    when(() => links.read(any())).thenAnswer((_) async => _on);
    when(() => links.close(any())).thenAnswer((_) async => false);
    final l10n = await open(tester);

    await tap(tester, l10n.recipeLinkStop);

    expect(find.textContaining(l10n.recipeLinkStopped), findsOneWidget);
    expect(find.text(l10n.commonUndo), findsNothing);
  });

  testWidgets('a failed read is not "no link": turning off stays possible', (
    tester,
  ) async {
    when(
      () => links.read(any()),
    ).thenThrow(_fail(OwnRecipeLinkFailure.offline));
    final l10n = await open(tester);

    expect(find.text(l10n.recipeLinkStateUnknown), findsOneWidget);
    expect(find.text(l10n.recipeLinkStop), findsOneWidget);
  });

  testWidgets('a lost answer to close is read again before anything is said', (
    tester,
  ) async {
    var reads = 0;
    when(() => links.read(any())).thenAnswer((_) async {
      return reads++ == 0
          ? _on
          : const OwnRecipeLink(code: _code, isOpen: false, isBlocked: false);
    });
    when(
      () => links.close(any()),
    ).thenThrow(_fail(OwnRecipeLinkFailure.offline));
    final l10n = await open(tester);

    await tap(tester, l10n.recipeLinkStop);

    expect(reads, 2);
    expect(find.textContaining(l10n.recipeLinkStopped), findsOneWidget);
  });

  testWidgets('a close that did not happen says the link is still on', (
    tester,
  ) async {
    when(() => links.read(any())).thenAnswer((_) async => _on);
    when(
      () => links.close(any()),
    ).thenThrow(_fail(OwnRecipeLinkFailure.offline));
    final l10n = await open(tester);

    await tap(tester, l10n.recipeLinkStop);

    expect(find.textContaining(l10n.recipeLinkStillOn), findsOneWidget);
    expect(find.textContaining(l10n.recipeLinkStopped), findsNothing);
  });

  testWidgets('a close that failed on an unread link never says it is on', (
    tester,
  ) async {
    when(() => links.read(any())).thenThrow(_fail(OwnRecipeLinkFailure.other));
    when(() => links.close(any())).thenThrow(_fail(OwnRecipeLinkFailure.other));
    final l10n = await open(tester);

    await tap(tester, l10n.recipeLinkStop);

    expect(find.text(l10n.recipeLinkCloseUnknown), findsOneWidget);
    expect(find.textContaining(l10n.recipeLinkStillOn), findsNothing);
  });

  testWidgets('a guest has nothing read and meets the account question', (
    tester,
  ) async {
    final l10n = await open(tester, isGuest: true);

    await tap(tester, l10n.recipeCopyLink);

    expect(find.text(l10n.guestSheetShareTitle), findsOneWidget);
    expect(find.text(l10n.recipeShareSheetTitle), findsNothing);
    verifyNever(() => links.read(any()));
    verifyNever(() => links.open(any()));
  });

  testWidgets('a blocked link says why and offers text instead', (
    tester,
  ) async {
    when(
      () => links.open(any()),
    ).thenThrow(_fail(OwnRecipeLinkFailure.linkBlocked));
    final l10n = await open(tester);

    await tap(tester, l10n.recipeShareSendLink);

    expect(find.text(l10n.recipeLinkFailBlocked), findsOneWidget);
    expect(find.text(l10n.recipeShareSendLink), findsNothing);
    expect(find.text(l10n.recipeLinkEveryone), findsNothing);
    await tap(tester, l10n.recipeShareAsText);
    expect(calls, ['text']);
  });

  testWidgets('a passing failure keeps the link rows', (tester) async {
    when(
      () => links.open(any()),
    ).thenThrow(_fail(OwnRecipeLinkFailure.rateLimited));
    final l10n = await open(tester);

    await tap(tester, l10n.recipeCopyLink);

    expect(find.text(l10n.recipeLinkFailRateLimited), findsOneWidget);
    expect(find.text(l10n.recipeCopyLink), findsOneWidget);
    expect(find.text(l10n.recipeShareAsText), findsOneWidget);
  });

  testWidgets('a sheet dismissed while opening keeps the page under it', (
    tester,
  ) async {
    final answer = Completer<OpenedRecipeLink>();
    when(() => links.open(any())).thenAnswer((_) => answer.future);
    final l10n = await open(tester);

    await tester.tap(find.text(l10n.recipeCopyLink));
    await tester.pump();
    Navigator.of(tester.element(find.text(l10n.recipeCopyLink))).pop();
    await tester.pump(const Duration(seconds: 1));
    answer.complete(_opened);
    await tester.pumpAndSettle();

    expect(find.text('open'), findsOneWidget);
    expect(find.textContaining(l10n.recipeLinkIsCopied), findsOneWidget);
  });

  testWidgets('a close that fails after the sheet is gone is still said', (
    tester,
  ) async {
    final answer = Completer<bool>();
    when(() => links.read(any())).thenAnswer((_) async => _on);
    when(() => links.close(any())).thenAnswer((_) => answer.future);
    final l10n = await open(tester);

    await tester.tap(find.text(l10n.recipeLinkStop));
    await tester.pump();
    Navigator.of(tester.element(find.text(l10n.recipeLinkStop))).pop();
    await tester.pumpAndSettle();
    answer.completeError(_fail(OwnRecipeLinkFailure.rateLimited));
    await tester.pumpAndSettle();

    expect(find.textContaining(l10n.recipeLinkStillOn), findsOneWidget);
    expect(find.textContaining(l10n.recipeLinkStopped), findsNothing);
  });

  testWidgets('an Ångra the server refuses is said', (tester) async {
    when(() => links.read(any())).thenAnswer((_) async => _on);
    when(() => links.close(any())).thenAnswer((_) async => true);
    when(
      () => links.open(any(), reopenCode: any(named: 'reopenCode')),
    ).thenThrow(_fail(OwnRecipeLinkFailure.rateLimited));
    final l10n = await open(tester);

    await tap(tester, l10n.recipeLinkStop);
    await tap(tester, l10n.commonUndo);

    expect(find.textContaining(l10n.recipeLinkReopenFailed), findsOneWidget);
  });

  testWidgets('the sheet fits at 200 % text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    when(() => links.read(any())).thenAnswer((_) async => _on);

    await open(tester, textScale: 2);

    expect(tester.takeException(), isNull);
  });
}
