// Finishing a cook: who ate -> record -> "Hur blev det?" sheet -> pantry ->
// snackbar with Ångra.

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
import 'package:image_picker/image_picker.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/viewmodels/cook_snap_viewmodel.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/viewmodels/family/family_rating_entry_viewmodel.dart';
import 'package:butlery/views/family/who_is_eating_sheet.dart';
import 'package:butlery/views/recipe_detail/cook_details_sheet.dart';
import 'package:butlery/widgets/common/feedback/ink_snack_bar_action.dart';
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

class _MockVm extends Mock implements RecipeDetailViewModel {}

class _FakeToken extends Fake implements CookUndoToken {}

class _MockDiners extends Mock implements FamilyRatingEntryViewModel {}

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
    when(
      () => vm.saveCookDetails(
        rating: any(named: 'rating'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((inv) async {
      events.add('saveDetails:${inv.namedArguments[#note]}');
      return true;
    });
  });

  tearDown(() async => TestServiceLocator.reset());

  Future<void> pumpAndRun(
    WidgetTester tester, {
    WhoAteResult? who,
    bool pickerThrows = false,
    Completer<void>? pantryGate,
    CookDetails? details,
    bool sheetThrows = false,
    Future<CookSnapAddOutcome> Function()? snap,
    DinersFactory? makeDiners,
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
                const CookedAmount(portions: 4),
                pickWho: (_, _) async {
                  events.add('who');
                  if (pickerThrows) throw StateError('roster unavailable');
                  return who;
                },
                makeDiners: makeDiners,
                showDetails: (_, _, _) async {
                  events.add('sheet');
                  if (sheetThrows) throw StateError('sheet broke');
                  return details;
                },
                addSnap: (_, _) async {
                  events.add('snap');
                  return snap?.call() ?? CookSnapAddOutcome.added;
                },
                offerPantry: (_, _, amount) async {
                  events.add('pantry:${amount.portions}');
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

    expect(events, ['who', 'record', 'sheet', 'pantry:4']);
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
    when(() => vm.undoMarkAsCooked()).thenAnswer((_) async {
      events.add('undo');
      await Future<void>.delayed(const Duration(seconds: 1));
      return false;
    });
    // Tap the same action twice without letting the first undo finish.
    final action = tester.widget<InkSnackBarAction>(
      find.byType(InkSnackBarAction),
    );
    action.onPressed();
    action.onPressed();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));

    expect(events.where((e) => e == 'undo'), hasLength(1));
    // One undo ran, so exactly one failure notice renders.
    expect(
      find.textContaining(sv.recipeCookUndoFailed, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('a dismissed sheet records with no attendees', (tester) async {
    await pumpAndRun(tester, who: null);

    expect(attendeesRecorded.single, isEmpty);
    expect(events, ['who', 'record', 'sheet', 'pantry:4']);
  });

  testWidgets('a filled-in sheet saves the note, then the photo, then the '
      'pantry, and Ångra is still offered', (tester) async {
    await pumpAndRun(
      tester,
      who: const WhoAteResult.skipped(),
      details: const CookDetails(
        note: 'mer lime',
        photoSource: ImageSource.camera,
      ),
    );

    expect(events, [
      'who',
      'record',
      'sheet',
      'saveDetails:mer lime',
      'snap',
      'pantry:4',
    ]);
    expect(find.text(sv.commonUndo), findsOneWidget);
  });

  testWidgets('the photo keeps to the cook when the recipe asks for it', (
    tester,
  ) async {
    when(() => vm.cookPhotoOnlyMe).thenReturn(true);
    CookDetails? handed;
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
                const CookedAmount(portions: 4),
                pickWho: (_, _) async => const WhoAteResult.skipped(),
                addSnap: (_, details) async {
                  handed = details;
                  return CookSnapAddOutcome.added;
                },
                offerPantry: (_, _, _) async {},
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.cookDetailsAddPhoto));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.commonTakePhoto));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.cookDetailsSave));
    await tester.pumpAndSettle();

    expect(handed?.visibility, CookSnapVisibility.onlyMe);
  });

  testWidgets('a skipped sheet saves nothing and the photo is dropped', (
    tester,
  ) async {
    await pumpAndRun(tester, who: const WhoAteResult.skipped());

    expect(events, ['who', 'record', 'sheet', 'pantry:4']);
    expect(find.text(sv.commonUndo), findsOneWidget);
  });

  testWidgets('a failed save keeps the cook and says so', (tester) async {
    when(
      () => vm.saveCookDetails(
        rating: any(named: 'rating'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async => false);
    await pumpAndRun(
      tester,
      who: const WhoAteResult.skipped(),
      details: const CookDetails(note: 'mer lime'),
    );

    expect(events, ['who', 'record', 'sheet', 'pantry:4']);
    verifyNever(() => vm.undoMarkAsCooked());
    expect(find.text(sv.cookDetailsSaveFailed), findsOneWidget);
  });

  testWidgets('a sheet that throws keeps the cook and says so', (tester) async {
    await pumpAndRun(
      tester,
      who: const WhoAteResult.skipped(),
      sheetThrows: true,
    );

    expect(events, ['who', 'record', 'sheet', 'pantry:4']);
    expect(find.text(sv.cookDetailsSaveFailed), findsOneWidget);
  });

  testWidgets('a photo that fails to upload says so', (tester) async {
    await pumpAndRun(
      tester,
      who: const WhoAteResult.skipped(),
      details: const CookDetails(photoSource: ImageSource.gallery),
      snap: () async => CookSnapAddOutcome.notAdded,
    );

    expect(events, ['who', 'record', 'sheet', 'snap', 'pantry:4']);
    expect(find.text(sv.cookSnapErrorUpload), findsOneWidget);
  });

  testWidgets('stars per person are saved through the diners view model', (
    tester,
  ) async {
    final diners = _MockDiners();
    when(() => diners.load()).thenAnswer((_) async {});
    when(() => diners.error).thenReturn(null);
    when(() => diners.present).thenReturn([
      const HouseholdRosterMember(
        memberId: 'm1',
        type: HouseholdMemberType.user,
        displayName: 'Anna',
        isMinor: false,
      ),
    ]);
    when(() => diners.save()).thenAnswer((_) async {
      events.add('saveStars');
      return true;
    });
    await pumpAndRun(
      tester,
      who: const WhoAteResult.attended(['m1']),
      makeDiners: (_, _) => diners,
      details: const CookDetails(starsByMember: {'m1': 4}),
    );

    expect(events, ['who', 'record', 'sheet', 'saveStars', 'pantry:4']);
    verify(() => diners.dispose()).called(1);
  });

  testWidgets('a picker that throws still records, with no attendees', (
    tester,
  ) async {
    await pumpAndRun(tester, pickerThrows: true);

    expect(attendeesRecorded.single, isEmpty);
    expect(events, ['who', 'record', 'sheet', 'pantry:4']);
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
