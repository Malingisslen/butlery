/// "Läs med AI" after a no (BUT-2808): a press asks, only a yes reads, and the
/// screen under it is as it was until a reading is there.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/account/ai_reading_no_store.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/views/smart_import/import_result_handler.dart';
import 'package:butlery/widgets/import/read_with_ai_button.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';

class _MockImportManager extends Mock implements ImportManager {}

class _Connectivity extends ChangeNotifier
    implements ConnectivityMonitoringService {
  bool online = true;

  @override
  bool get isConnectedToInternet => online;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _link = 'https://blogg.example/soppa';
const _question = 'Vill du att AI läser texten?';
const _reading = 'AI läser sidan …';
const _replaces = 'dina ändringar inte med';

void main() {
  late _MockImportManager manager;
  late _Connectivity connectivity;
  late BackgroundImport job;
  late List<String> events;
  late List<SmartImportResult> read;
  late Completer<ImportManagerResult> page;
  late bool saves;
  Completer<bool>? saving;
  final noStore = AiReadingNoStore(currentUserId: () => 'alice');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    connectivity = _Connectivity();
    TestServiceLocator.registerMock<ConnectivityMonitoringService>(
      connectivity,
    );
    TestServiceLocator.registerMock<AiReadingNoStore>(noStore);
    await noStore.saveNo();
    manager = _MockImportManager();
    events = [];
    read = [];
    saves = true;
    saving = null;
    when(
      () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer((call) {
      events.add('read ${call.positionalArguments.first}');
      return page.future;
    });
    job = BackgroundImport(
      createViewModel: () =>
          SmartImportViewModel(importManager: manager)
            ..grantAiConsentOverride = () async {
              events.add('consent');
              return saving?.future ?? saves;
            },
    );
  });

  tearDown(() async {
    job.dispose();
    await TestServiceLocator.reset();
    production.ServiceLocator.reset();
  });

  ImportManagerResult byAi() => ImportManagerResult.success(
    RecipeFactory.build(id: 'ai', title: 'Soppa av AI'),
    metadata: const {'successfulTier': 'PageLines'},
  );

  /// A review with something typed in it, as the form under the button is.
  Future<void> pumpReview(
    WidgetTester tester, {
    double textScale = 1,
    bool tells = false,
    bool inBox = false,
    bool Function()? hasOwnEdits,
  }) async {
    // Made in the test's own zone, or its answer never comes.
    page = Completer();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                const TextField(key: ValueKey('title')),
                ReadWithAiButton(
                  job: job,
                  link: _link,
                  hasOwnEdits: hasOwnEdits,
                  onRead: inBox
                      ? null
                      : (result) {
                          read.add(result);
                          if (tells) {
                            unawaited(
                              ImportResultHandler.showAiReading(
                                context,
                                result,
                              ),
                            );
                          }
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('title')), 'Min soppa');
  }

  Future<void> press(WidgetTester tester) async {
    await tester.tap(find.text('Läs med AI'));
    await tester.pumpAndSettle();
  }

  Future<void> sayYes(WidgetTester tester) async {
    await press(tester);
    await tester.tap(find.text('Ja, läs texten'));
    // The plate line never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> answer(WidgetTester tester, ImportManagerResult result) async {
    page.complete(result);
    await tester.pumpAndSettle();
  }

  for (final (how, decline) in [
    (
      'a no',
      (WidgetTester tester) => tester.tap(find.text('Nej tack')),
    ),
    (
      'a tap beside the question',
      (WidgetTester tester) => tester.tapAt(const Offset(4, 4)),
    ),
  ]) {
    testWidgets('$how sends nothing, leaves the saved no and is not followed '
        'by a question of the app\'s own', (tester) async {
      await pumpReview(tester);
      await press(tester);
      expect(find.text(_question), findsOneWidget);

      await decline(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));

      expect(find.text(_question), findsNothing);
      expect(events, isEmpty);
      expect(await noStore.saidNo(), isTrue);
      expect(read, isEmpty);
      expect(find.text('Min soppa'), findsOneWidget);
      expect(find.text('Läs med AI'), findsOneWidget);
    });
  }

  testWidgets('the question says that own edits go, as it is at the press', (
    tester,
  ) async {
    var edited = false;
    await pumpReview(tester, textScale: 2, hasOwnEdits: () => edited);
    await press(tester);
    expect(find.text(_question), findsOneWidget);
    expect(find.textContaining(_replaces), findsNothing);
    await tester.tap(find.text('Nej tack'));
    await tester.pumpAndSettle();

    edited = true;
    await press(tester);
    expect(find.textContaining(_replaces), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Nej tack'));
    await tester.pumpAndSettle();
    expect(events, isEmpty);
    expect(find.text('Min soppa'), findsOneWidget);
  });

  testWidgets('two quick taps ask once', (tester) async {
    await pumpReview(tester);
    await tester.tap(find.text('Läs med AI'));
    await tester.tap(find.text('Läs med AI'));
    await tester.pumpAndSettle();
    expect(find.text(_question), findsOneWidget);
  });

  testWidgets('a yes is saved before the page is read, once', (tester) async {
    await pumpReview(tester);
    await sayYes(tester);

    expect(events, ['consent', 'read $_link']);
    expect(find.text(_reading), findsOneWidget);
    expect(read, isEmpty);

    await answer(tester, byAi());

    expect(find.text(_reading), findsNothing);
    final result = read.single as ImportSucceeded;
    expect(result.recipe.id, 'ai');
    expect(result.aiDidNotRead, isFalse);
    expect(events, hasLength(2));
    expect(job.isOccupied, isFalse);
  });

  testWidgets('Avbryt leaves the review, and a late answer is dropped', (
    tester,
  ) async {
    await pumpReview(tester);
    await sayYes(tester);

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    expect(find.text(_reading), findsNothing);
    expect(job.isRunning, isFalse);

    await answer(tester, byAi());
    expect(read, isEmpty);
    expect(job.outcome, isNull);
    expect(find.text('Min soppa'), findsOneWidget);
    expect(await noStore.saidNo(), isTrue);
  });

  for (final (name, result, text) in [
    (
      'a page without a recipe',
      ImportManagerResult.assistance(extractedText: 'text'),
      'AI kunde inte läsa ut receptet från sidan.',
    ),
    (
      'the app\'s own reading',
      ImportManagerResult.success(
        RecipeFactory.build(id: 'rules'),
        metadata: const {'successfulTier': 'HtmlTextParse'},
      ),
      'AI kunde inte läsa ut receptet från sidan.',
    ),
    (
      'a page that could not be reached',
      ImportManagerResult.failure(
        'x',
        errorCode: ImportErrorCode.urlNotAccessible,
      ),
      ImportErrorCode.urlNotAccessible.swedishMessage,
    ),
    (
      'an import limit',
      ImportManagerResult.rateLimit(
        const RateLimitDenied(
          message: 'Too many imports per minute',
          retryAfter: Duration(seconds: 20),
          limitType: LimitType.perMinute,
          suggestedAction: FallbackAction.retryLater,
        ),
      ),
      'Vänta 20 sekunder',
    ),
    for (final (name, reason, title) in [
      ('a used up AI quota', AiNotRead.quotaUsed, 'AI-tolkningarna är slut'),
      ('an AI that is away', AiNotRead.unavailable, 'AI:n svarar inte just nu'),
    ])
      (
        name,
        ImportManagerResult.success(
          RecipeFactory.build(id: 'rules'),
        ).withAiNotRead(reason),
        title,
      ),
  ]) {
    testWidgets('$name is told, and the review is as it was', (tester) async {
      await pumpReview(tester, tells: true);
      await sayYes(tester);
      await answer(tester, result);

      expect(find.textContaining(text), findsOneWidget);
      expect(
        find.textContaining('Receptet är kvar som det var.'),
        findsOneWidget,
      );
      expect(find.text('Min soppa'), findsOneWidget);
    });
  }

  testWidgets('nothing is read when the yes could not be saved', (
    tester,
  ) async {
    saves = false;
    await pumpReview(tester);
    await sayYes(tester);
    await tester.pumpAndSettle();

    expect(events, ['consent']);
    expect(find.textContaining('kunde inte sparas'), findsOneWidget);
    expect(find.text(_reading), findsNothing);
  });

  testWidgets('Avbryt while the yes is being saved reads nothing', (
    tester,
  ) async {
    saving = Completer();
    await pumpReview(tester);
    await sayYes(tester);

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    saving!.complete(true);
    await tester.pumpAndSettle();

    expect(events, ['consent']);
    expect(job.outcome, isNull);
    expect(read, isEmpty);
  });

  testWidgets('the system back button while reading is Avbryt', (tester) async {
    await pumpReview(tester);
    await sayYes(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(_reading), findsNothing);
    expect(job.isRunning, isFalse);
    await answer(tester, byAi());
    expect(read, isEmpty);
    expect(find.text('Min soppa'), findsOneWidget);
  });

  testWidgets('an answer waits for what lies over the dialog to close', (
    tester,
  ) async {
    await pumpReview(tester);
    await sayYes(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      showDialog<void>(
        context: navigator.context,
        builder: (_) => const AlertDialog(content: Text('annan ruta')),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    page.complete(byAi());
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('annan ruta'), findsOneWidget);
    expect(read, isEmpty);

    navigator.pop();
    await tester.pumpAndSettle();

    expect(find.text(_reading), findsNothing);
    expect((read.single as ImportSucceeded).recipe.id, 'ai');
  });

  testWidgets('in the import box, a yes that could not be saved is told and '
      'the button can be pressed again', (tester) async {
    saves = false;
    await pumpReview(tester, inBox: true);
    await press(tester);
    await tester.tap(find.text('Ja, läs texten'));
    await tester.pumpAndSettle();

    expect(events, ['consent']);
    expect(find.textContaining('kunde inte sparas'), findsOneWidget);

    await press(tester);
    expect(find.text(_question), findsOneWidget);
  });

  testWidgets('without a network the user is told before any question', (
    tester,
  ) async {
    connectivity.online = false;
    await pumpReview(tester);
    await press(tester);

    expect(find.text(_question), findsNothing);
    expect(find.textContaining('offline'), findsOneWidget);
  });

  testWidgets('another import, running or waiting to be shown, is told of '
      'before any question', (tester) async {
    await pumpReview(tester);
    job.viewModel.updateInput('https://annan.example/paj');
    unawaited(job.start());
    await tester.pump();
    expect(job.isRunning, isTrue);
    await press(tester);
    expect(find.text(_question), findsNothing);
    expect(find.textContaining('En annan import pågår'), findsOneWidget);

    await answer(tester, byAi());
    expect(job.outcome, isNotNull);
    await press(tester);
    expect(find.text(_question), findsNothing);
    expect(job.outcome, isNotNull);
  });

  testWidgets('it is a named button of full size, whole at 200 % text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpReview(tester, textScale: 2);

    expect(
      tester.getSemantics(find.text('Läs med AI')),
      isSemantics(label: 'Läs med AI', isButton: true, hasTapAction: true),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
