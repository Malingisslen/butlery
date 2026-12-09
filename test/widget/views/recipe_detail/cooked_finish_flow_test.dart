// Klart in cooking mode: who ate -> record -> pantry -> snackbar with Ångra.

library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/family/who_is_eating_sheet.dart';
import 'package:butlery/widgets/common/feedback/ink_snack_bar_action.dart';
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

class _MockVm extends Mock implements RecipeDetailViewModel {}

class _FakeToken extends Fake implements CookUndoToken {}

void main() {
  final sv = AppLocalizationsSv();
  late _MockVm vm;
  late List<String> events;
  late List<List<String>> attendeesRecorded;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    events = [];
    attendeesRecorded = [];
    vm = _MockVm();
    when(() => vm.recipe).thenReturn(RecipeFactory.build(title: 'Pannkakor'));
    when(() => vm.wasCookedToday).thenReturn(false);
    when(() => vm.cookUndoToken).thenReturn(_FakeToken());
    when(
      () => vm.markAsCooked(attendeeMemberIds: any(named: 'attendeeMemberIds')),
    ).thenAnswer((inv) async {
      events.add('record');
      attendeesRecorded.add(
        inv.namedArguments[#attendeeMemberIds] as List<String>,
      );
      return true;
    });
    when(() => vm.undoMarkAsCooked()).thenAnswer((_) async {
      events.add('undo');
      return true;
    });
  });

  tearDown(() async => TestServiceLocator.reset());

  Future<void> pumpAndRun(
    WidgetTester tester, {
    WhoAteResult? who,
    bool pickerThrows = false,
    Completer<void>? pantryGate,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => CookedFinishFlow.run(
                context,
                vm,
                4,
                pickWho: (_, _) async {
                  events.add('who');
                  if (pickerThrows) throw StateError('roster unavailable');
                  return who;
                },
                offerPantry: (_, _, portions) async {
                  events.add('pantry:$portions');
                  await pantryGate?.future;
                },
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('who -> record -> pantry, then a snackbar with Ångra', (
    tester,
  ) async {
    final pantryDone = Completer<void>();
    await pumpAndRun(
      tester,
      who: const WhoAteResult.attended(['m1', 'm2']),
      pantryGate: pantryDone,
    );

    expect(events, ['who', 'record', 'pantry:4']);
    expect(attendeesRecorded.single, ['m1', 'm2']);
    expect(
      find.text(sv.recipeMarkedAsCooked, skipOffstage: false),
      findsNothing,
    );

    pantryDone.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text(sv.recipeMarkedAsCooked), findsOneWidget);
    expect(find.text(sv.commonUndo), findsOneWidget);
  });

  testWidgets('Ångra undoes the cook once', (tester) async {
    await pumpAndRun(tester, who: const WhoAteResult.skipped());

    await tester.tap(find.text(sv.commonUndo));
    await tester.pump();

    verify(() => vm.undoMarkAsCooked()).called(1);
  });

  testWidgets('a second Ångra tap while the first is in flight is ignored', (
    tester,
  ) async {
    await pumpAndRun(tester, who: const WhoAteResult.skipped());
    when(() => vm.undoMarkAsCooked()).thenAnswer((_) {
      events.add('undo');
      return Future<bool>(() => true).then((v) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return v;
      });
    });
    // Tap the same action twice without letting the first undo finish.
    final action = tester.widget<InkSnackBarAction>(
      find.byType(InkSnackBarAction),
    );
    action.onPressed();
    action.onPressed();
    await tester.pump(const Duration(seconds: 2));

    expect(events.where((e) => e == 'undo'), hasLength(1));
  });

  testWidgets('a dismissed sheet records with no attendees', (tester) async {
    await pumpAndRun(tester, who: null);

    expect(attendeesRecorded.single, isEmpty);
    expect(events, ['who', 'record', 'pantry:4']);
  });

  testWidgets('a picker that throws still records, with no attendees', (
    tester,
  ) async {
    await pumpAndRun(tester, pickerThrows: true);

    expect(attendeesRecorded.single, isEmpty);
    expect(events, ['who', 'record', 'pantry:4']);
    expect(find.text(sv.commonUndo), findsOneWidget);
  });

  testWidgets('a failed Ångra says so', (tester) async {
    when(() => vm.undoMarkAsCooked()).thenAnswer((_) async => false);
    await pumpAndRun(tester, who: const WhoAteResult.skipped());

    await tester.tap(find.text(sv.commonUndo));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(
      find.textContaining(sv.recipeCookUndoFailed, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('already cooked today shows the neutral notice, no sheet', (
    tester,
  ) async {
    when(() => vm.wasCookedToday).thenReturn(true);
    await pumpAndRun(tester, who: const WhoAteResult.skipped());

    expect(events, isEmpty);
    expect(find.text(sv.recipeAlreadyCookedToday), findsOneWidget);
    expect(find.text(sv.commonUndo), findsNothing);
  });

  testWidgets('nothing recorded shows the neutral notice, no Ångra', (
    tester,
  ) async {
    when(
      () => vm.markAsCooked(attendeeMemberIds: any(named: 'attendeeMemberIds')),
    ).thenAnswer((_) async {
      events.add('record');
      return false;
    });
    await pumpAndRun(tester, who: const WhoAteResult.skipped());

    expect(events, ['who', 'record']);
    expect(find.text(sv.recipeAlreadyCookedToday), findsOneWidget);
    expect(find.text(sv.commonUndo), findsNothing);
  });

  testWidgets('a record that throws says so and offers no Ångra, even with a '
      'token left from an earlier cook', (tester) async {
    when(
      () => vm.markAsCooked(attendeeMemberIds: any(named: 'attendeeMemberIds')),
    ).thenAnswer((_) async {
      events.add('record');
      throw StateError('write refused');
    });
    await pumpAndRun(tester, who: const WhoAteResult.skipped());

    expect(vm.cookUndoToken, isNotNull);
    expect(events, ['who', 'record']);
    expect(
      find.textContaining(sv.recipeCouldNotMarkAsCooked, skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text(sv.commonUndo), findsNothing);
    expect(find.text(sv.recipeMarkedAsCooked), findsNothing);
  });

  testWidgets('offline shows the pending-sync notice instead of Ångra', (
    tester,
  ) async {
    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(false);
    TestServiceLocator.registerMock<OfflineService>(offline);
    await pumpAndRun(tester, who: const WhoAteResult.skipped());

    expect(find.text(sv.pendingSyncOffline), findsOneWidget);
    expect(find.text(sv.commonUndo), findsNothing);
  });
}
