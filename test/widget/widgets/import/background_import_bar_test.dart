/// BUT-2484: the row above the tabs, and "Fortsätt i appen" in the import box,
/// over the real controller and view model.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/pending_import_store.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:butlery/widgets/import/background_import_bar.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../views/import_box_support.dart';

const _link = 'https://www.ica.se/recept/pannkakor-1/';
const _other = 'https://www.arla.se/recept/kladdkaka/';
const _continue = 'Fortsätt i appen';
const _ready = 'Receptet är klart att granska';
const _recipeText =
    'Pannkakor\nIngredienser\n3 ägg\n6 dl mjölk\n3 dl vetemjöl\n'
    'Gör så här\nVispa ihop.\nStek i smör.';
final sv = lookupAppLocalizations(const Locale('sv'));

void main() {
  late MockBoxImportManager manager;
  late List<Completer<ImportManagerResult>> held;
  late List<RouteSettings> pushed;
  BackgroundImport? job;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  tearDown(() async {
    job = null;
    await tearDownImportBox();
  });

  Future<void> setUpShell({bool registered = true}) async {
    manager = await setUpImportBox(ownerId: 'uid-1');
    held = [];
    pushed = [];
    when(
      () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) {
      final answer = Completer<ImportManagerResult>();
      held.add(answer);
      return answer.future;
    });
    if (registered) {
      job = BackgroundImport(
        createViewModel: () => SmartImportViewModel(importManager: manager),
      );
      TestServiceLocator.registerMock<BackgroundImport>(job!);
    }
  }

  ImportManagerResult success([Map<String, dynamic>? metadata]) =>
      ImportManagerResult.success(
        RecipeFactory.build(id: 'r1', title: 'Pannkakor'),
        metadata: metadata,
      );

  /// The progress line never settles, so time is stepped instead.
  Future<void> step(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The tabs' shell: a way into the box, with the row under it.
  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const Scaffold(
          body: Column(
            children: [
              Expanded(child: Text('flikarna')),
              BackgroundImportBar(),
            ],
          ),
        ),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => settings.name == Routes.smartImport
                ? SmartImportView.fromRouteArguments(settings.arguments)
                : const Scaffold(body: Text('next')),
          );
        },
      ),
    );
    await step(tester);
  }

  Future<void> openBox(WidgetTester tester, [String link = _link]) async {
    unawaited(
      Navigator.of(tester.element(find.text('flikarna'))).pushNamed(
        Routes.smartImport,
        arguments: SmartImportRouteArgs(link, autoStart: true),
      ),
    );
    await step(tester);
  }

  Future<void> leaveBox(WidgetTester tester) async {
    await tester.tap(find.text(_continue));
    await step(tester);
  }

  Iterable<RouteSettings> editors() =>
      pushed.where((r) => r.name == Routes.manualEntry);

  /// Disposed inside the test, where its timers belong.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    job?.dispose();
    await tester.pump();
  }

  testWidgets('the import goes on without the box; the row says when it is '
      'ready, and Granska shows the recipe once', (tester) async {
    await setUpShell();
    await pumpShell(tester);
    await openBox(tester);
    expect(find.text(_continue), findsOneWidget);

    await leaveBox(tester);

    expect(find.byType(SmartImportView), findsNothing);
    expect(find.text('Hämtar receptet'), findsOneWidget);
    expect(find.text('ica.se'), findsOneWidget);

    held.single.complete(success());
    await step(tester);

    expect(find.text(_ready), findsOneWidget);
    expect(find.text('Pannkakor'), findsOneWidget);
    expect(editors(), isEmpty, reason: 'nothing opens by itself');

    await tester.tap(find.text('Granska'));
    await tester.pumpAndSettle();

    expect(editors(), hasLength(1));
    expect(held, hasLength(1), reason: 'not fetched again');

    Navigator.of(tester.element(find.text('next'))).pop();
    await tester.pumpAndSettle();

    expect(editors(), hasLength(1));
    expect(find.text(_ready), findsNothing);
    await finish(tester);
  });

  testWidgets('Avbryt in the row stops the import, and a late answer shows '
      'nothing', (tester) async {
    await setUpShell();
    await pumpShell(tester);
    await openBox(tester);
    await leaveBox(tester);

    await tester.tap(find.text('Avbryt'));
    await step(tester);
    held.single.complete(success());
    await step(tester);

    expect(find.text('Hämtar receptet'), findsNothing);
    expect(find.text(_ready), findsNothing);
    await finish(tester);
  });

  testWidgets('a second link while one runs goes to Väntar', (tester) async {
    await setUpShell();
    await pumpShell(tester);
    await openBox(tester);
    await leaveBox(tester);

    await openBox(tester, _other);

    expect((await WaitingLinksStore().load()).map((l) => l.url), [_other]);
    expect(held, hasLength(1));
    expect(fieldText(tester), _link);
    expect(find.text(sv.importWaitingQueued), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a second link is refused out loud when Väntar is full', (
    tester,
  ) async {
    await setUpShell();
    for (var i = 0; i < WaitingLinksStore.maxLinks; i++) {
      await WaitingLinksStore().add('https://recept.se/$i');
    }
    await pumpShell(tester);
    await openBox(tester);
    await leaveBox(tester);

    await openBox(tester, _other);

    expect(find.text(sv.importWaitingFull), findsOneWidget);
    expect(find.text(sv.importWaitingQueued), findsNothing);
    await finish(tester);
  });

  testWidgets('recipe text shared while a link is fetched is read by the box, '
      'and the link goes on', (tester) async {
    await setUpShell();
    final text = textImportMock();
    TestServiceLocator.registerMock<TextImportViewModel>(text);
    await pumpShell(tester);
    await openBox(tester);
    await leaveBox(tester);

    await openBox(tester, _recipeText);

    expect(fieldText(tester), _recipeText);
    verify(() => text.parseText()).called(1);
    expect(find.text(_continue), findsNothing);
    expect(job!.isRunning, isTrue);
    expect(job!.link, _link);
    expect(
      ((await PendingImportStore().load())! as PendingRunning).url,
      _link,
    );

    unawaited(
      Navigator.of(tester.element(find.byType(SmartImportView))).maybePop(),
    );
    await step(tester);
    held.single.complete(success());
    await step(tester);

    expect(find.text(_ready), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a waiting link held back by typed text is fetched when the box '
      'is left', (tester) async {
    await setUpShell();
    await pumpShell(tester);
    // Added after the row's catch-up, which would fetch it at once.
    await WaitingLinksStore().add(_other);
    unawaited(
      Navigator.of(
        tester.element(find.text('flikarna')),
      ).pushNamed(Routes.smartImport, arguments: 'halvskrivet'),
    );
    await step(tester);
    expect(held, isEmpty);

    unawaited(
      Navigator.of(tester.element(find.byType(SmartImportView))).maybePop(),
    );
    await step(tester);

    expect(held, hasLength(1));
    expect(job!.link, _other);
    await finish(tester);
  });

  testWidgets('leaving the box during the retry without AI still gives the '
      'recipe', (tester) async {
    await setUpShell();
    await pumpShell(tester);
    await openBox(tester);
    final retry = Completer<ImportManagerResult>();
    when(
      () => manager.autoImport(
        any(),
        options: {'skipLlm': true},
        onProgress: any(named: 'onProgress'),
      ),
    ).thenAnswer((_) => retry.future);
    held.single.complete(
      ImportManagerResult.rateLimit(
        const RateLimitDenied(
          message: 'slut',
          retryAfter: Duration(hours: 5),
          limitType: LimitType.llmDaily,
          suggestedAction: FallbackAction.skipLlm,
        ),
      ),
    );
    await step(tester);

    await tester.tap(find.text(sv.dialogImportWithoutAi));
    await step(tester);
    await leaveBox(tester);
    expect(find.byType(SmartImportView), findsNothing);

    retry.complete(success());
    await step(tester);
    await tester.tap(find.text('Granska'));
    await tester.pumpAndSettle();

    expect(editors(), hasLength(1));
    await finish(tester);
  });

  testWidgets("the box's own link import is not dropped by going back", (
    tester,
  ) async {
    await setUpShell();
    TestServiceLocator.registerMock<TextImportViewModel>(textImportMock());
    await pumpShell(tester);
    await openBox(tester);
    await leaveBox(tester);
    await openBox(tester, _recipeText);
    await tester.enterText(find.byType(TextField), _other);
    await tester.pump();
    await tester.tap(find.byKey(importButton));
    await step(tester);
    expect(held, hasLength(2));

    unawaited(
      Navigator.of(tester.element(find.byType(SmartImportView))).maybePop(),
    );
    await step(tester);

    expect(find.byType(SmartImportView), findsOneWidget);
    expect(find.text(sv.importWaitForCompletion), findsOneWidget);
    held.last.complete(ImportManagerResult.failure('nej'));
    held.first.complete(ImportManagerResult.failure('nej'));
    await step(tester);
    await finish(tester);
  });

  testWidgets('the AI question is asked in the box, and the answer that '
      'follows it is shown too', (tester) async {
    await setUpShell();
    await pumpShell(tester);
    await openBox(tester);
    await leaveBox(tester);
    held.single.complete(success(AiNotRead.unavailable.asMetadata));
    await step(tester);
    expect(find.text('Receptet behöver dig'), findsOneWidget);

    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    // The retry answers at once, while the question's handling is still on.
    when(
      () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) async => success());
    await tester.tap(find.text('Försök igen'));
    await tester.pumpAndSettle();

    expect(editors(), hasLength(1));
    await finish(tester);
  });

  testWidgets('a screen reader is told when the recipe is ready', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await setUpShell();
    await pumpShell(tester);
    await openBox(tester);
    await leaveBox(tester);
    held.single.complete(success());
    await step(tester);

    expect(
      tester.getSemantics(find.text(_ready)),
      isSemantics(isLiveRegion: true),
    );
    handle.dispose();
    await finish(tester);
  });

  testWidgets('with nothing to tell, the row takes no room', (tester) async {
    await setUpShell();
    await pumpShell(tester);

    expect(tester.getSize(find.byType(BackgroundImportBar)).height, 0);
    await finish(tester);
  });

  testWidgets('Fortsätt i appen is not offered when the box owns the import '
      'itself', (tester) async {
    await setUpShell(registered: false);
    await pumpShell(tester);

    await openBox(tester);

    expect(held, hasLength(1));
    expect(find.text(_continue), findsNothing);
    await finish(tester);
  });

  testWidgets('Fortsätt i appen is not offered before or after the fetch', (
    tester,
  ) async {
    await setUpShell();
    await pumpShell(tester);
    unawaited(
      Navigator.of(
        tester.element(find.text('flikarna')),
      ).pushNamed(Routes.smartImport, arguments: _link),
    );
    await step(tester);
    expect(find.text(_continue), findsNothing);

    await tester.tap(find.byKey(importButton));
    await step(tester);
    expect(find.text(_continue), findsOneWidget);

    held.single.complete(ImportManagerResult.failure('nej'));
    await step(tester);
    expect(find.text(_continue), findsNothing);
    await finish(tester);
  });
}
