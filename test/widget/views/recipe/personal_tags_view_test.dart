/// REC-14 — behaviour tests for [PersonalTagsView], the personal-tags hub.
///
/// The view resolves its [PersonalTagViewModel] through the production
/// [ServiceLocator] (GetIt) and branches its body on four VM states:
///   loading → error → empty → tag list.
/// We register a thin fake VM (a real [ChangeNotifier] so the view's Consumer
/// rebuilds on state changes) over the GetIt bridge — the same seam the real
/// app uses — and assert the user-visible Swedish state for each branch.
///
/// [LayoutComponents.offlineIndicator] resolves [OfflineService] in initState,
/// so an online mock is registered too.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/views/personal_tags_view.dart';
import 'package:butlery/views/tag_detail_view.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/models/tagging/personal_tag_group.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/dialogs/retag_progress_dialog.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../../infrastructure/mocks/production_mocks.dart';
import 'fake_personal_tag_viewmodel.dart';

void main() {
  late _RecordingTagVm fakeVm;
  late MockOfflineService offlineService;

  setUp(() {
    final getIt = GetIt.instance;

    fakeVm = _RecordingTagVm();
    if (getIt.isRegistered<PersonalTagViewModel>()) {
      getIt.unregister<PersonalTagViewModel>();
    }
    getIt.registerFactory<PersonalTagViewModel>(() => fakeVm);

    offlineService = MockOfflineService();
    when(() => offlineService.isOnline).thenReturn(true);
    when(() => offlineService.addListener(any())).thenReturn(null);
    when(() => offlineService.removeListener(any())).thenReturn(null);
    if (getIt.isRegistered<OfflineService>()) {
      getIt.unregister<OfflineService>();
    }
    getIt.registerSingleton<OfflineService>(offlineService);

    production.ServiceLocator.reset();
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() {
    production.ServiceLocator.reset();
    final getIt = GetIt.instance;
    if (getIt.isRegistered<PersonalTagViewModel>()) {
      getIt.unregister<PersonalTagViewModel>();
    }
    if (getIt.isRegistered<OfflineService>()) {
      getIt.unregister<OfflineService>();
    }
  });

  Widget testApp({String? backTo}) {
    return MaterialApp(
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.lightTheme,
      home: PersonalTagsView(backTo: backTo),
    );
  }

  Future<void> pumpView(WidgetTester tester, {String? backTo}) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(testApp(backTo: backTo));
    await tester.pump(); // settle the post-frame statistics callback
  }

  testWidgets('renders the app-bar title', (tester) async {
    // Proves: the hub identifies itself with the localized title regardless of
    // state — a baseline that fails if the title key is swapped/removed.
    fakeVm.setState(tags: const [], isLoading: false);
    await pumpView(tester);

    expect(find.text('Egna taggar'), findsOneWidget);
  });

  testWidgets('empty state shows the localized empty title and create CTA', (
    tester,
  ) async {
    // Proves: with no tags the user sees the empty-state guidance, not a blank
    // screen or an error — the !hasTags branch.
    fakeVm.setState(tags: const [], isLoading: false);
    await pumpView(tester);

    expect(find.text('Inga egna taggar'), findsOneWidget);
    expect(
      find.text('Skapa taggar för att organisera dina recept'),
      findsOneWidget,
    );
  });

  testWidgets('error state shows the VM error message with a retry action', (
    tester,
  ) async {
    // Proves: when the VM reports hasError the error message surfaces with a
    // retry CTA (StateWidget.error wired to viewModel.initialize).
    fakeVm.setState(tags: const [], isLoading: false, error: 'Något gick fel');
    await pumpView(tester);

    expect(find.text('Något gick fel'), findsOneWidget);
    expect(find.text('Försök igen'), findsOneWidget); // commonRetry
  });

  testWidgets('loading state (no tags yet) shows the loading widget, not empty', (
    tester,
  ) async {
    // Proves: the isLoading && !hasTags branch renders the branded loading
    // state — the empty/error copy must NOT appear while first load is pending.
    fakeVm.setState(tags: const [], isLoading: true);
    await pumpView(tester);

    expect(find.byType(StateWidget), findsOneWidget);
    expect(find.text('Inga egna taggar'), findsNothing);
    expect(find.text('Något gick fel'), findsNothing);
  });

  testWidgets(
    'with tags the list renders the tag and the Tags section header',
    (tester) async {
      // Proves: the happy path — a tag the user created appears under the
      // "Taggar" section header, not the empty state.
      final tag = PersonalTag.create(name: 'Vegetariskt');
      fakeVm.setState(
        tags: [tag],
        groups: const <PersonalTagGroup>[],
        isLoading: false,
        usageCounts: {'Vegetariskt': 4},
      );
      await pumpView(tester);

      // The section overline is upper-cased by ButleryListSection.
      expect(find.text('TAGGAR'), findsOneWidget); // personalTagSectionTags
      expect(find.text('Vegetariskt'), findsWidgets);
      expect(find.text('Inga egna taggar'), findsNothing);
    },
  );

  // Negative control: proves the empty and list branches are genuinely
  // distinguished by hasTags. A list render must NOT also surface the
  // empty-state guidance copy — otherwise the empty-state positive test above
  // would be meaningless.
  testWidgets('tag-list state does not render the empty-state guidance copy', (
    tester,
  ) async {
    final tag = PersonalTag.create(name: 'Snabbt');
    fakeVm.setState(
      tags: [tag],
      isLoading: false,
      usageCounts: {'Snabbt': 1},
    );
    await pumpView(tester);

    expect(find.text('Inga egna taggar'), findsNothing);
    expect(
      find.text('Skapa taggar för att organisera dina recept'),
      findsNothing,
    );
    expect(find.text('Snabbt'), findsWidgets);
  });

  group('Välj (P5-U31)', () {
    final enter = find.byKey(const ValueKey('personal-tags-select-enter'));

    testWidgets('one tag shows no Välj', (tester) async {
      fakeVm.setState(
        tags: [PersonalTag.create(name: 'Snabbt')],
        isLoading: false,
      );
      await pumpView(tester);

      expect(enter, findsNothing);
    });

    testWidgets('two tags show Välj; it opens selection at zero with the '
        'counter, Avbryt and the same bar height', (tester) async {
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Snabbt'),
          PersonalTag.create(name: 'Vardag'),
        ],
        isLoading: false,
      );
      await pumpView(tester);
      final bar = find.byType(ButleryTopBar);
      final before = tester.getSize(bar).height;
      expect(find.bySemanticsLabel('Välj taggar'), findsOneWidget);

      await tester.tap(enter);
      await tester.pump();

      expect(find.text('0 valda'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('butlery-select-cancel')),
        findsOneWidget,
      );
      expect(tester.getSize(bar).height, before);
      final delete = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, ButleryIcons.trash2),
      );
      expect(delete.onPressed, isNull);
    });

    testWidgets('the create button floats outside the bar and is gone while '
        'selecting', (tester) async {
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Snabbt'),
          PersonalTag.create(name: 'Vardag'),
        ],
        isLoading: false,
      );
      await pumpView(tester);
      final create = find.byKey(const ValueKey('personal-tags-create'));

      expect(create, findsOneWidget);
      expect(
        find.descendant(of: find.byType(ButleryTopBar), matching: create),
        findsNothing,
      );

      await tester.tap(enter);
      await tester.pumpAndSettle();

      expect(find.text('0 valda'), findsOneWidget);
      expect(create, findsNothing);
    });
  });

  group('Mer, omtänkt', () {
    testWidgets('the bar names the row that opens it, and Back is named '
        'after where the caller says it leads', (tester) async {
      fakeVm.setState(tags: [PersonalTag.create(name: 'Snabbt')]);
      await pumpView(tester, backTo: 'Mer');

      final bar = tester.widget<ButleryTopBar>(find.byType(ButleryTopBar));
      expect(bar.title, 'Egna taggar');
      expect(bar.backTo, 'Mer');
    });

    testWidgets('opened from elsewhere, Back names no destination', (
      tester,
    ) async {
      fakeVm.setState(tags: [PersonalTag.create(name: 'Snabbt')]);
      await pumpView(tester);

      final bar = tester.widget<ButleryTopBar>(find.byType(ButleryTopBar));
      expect(bar.backTo, isNull);
    });

    testWidgets('groups, ungrouped and unused tags are separate sections, '
        'and the unused one carries the danger action', (tester) async {
      final group = PersonalTagGroup.create(name: 'Kvällsmat');
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Pasta').copyWith(groupId: group.id),
          PersonalTag.create(name: 'Fika'),
          PersonalTag.create(name: 'Glömd'),
        ],
        groups: [group],
        usageCounts: {'Pasta': 34, 'Fika': 2},
      );
      await pumpView(tester);

      expect(find.text('KVÄLLSMAT'), findsOneWidget);
      expect(find.text('UTAN GRUPP'), findsOneWidget);
      // The unused tag is one row that leads on, not a list of its own.
      expect(find.text('Oanvända'), findsOneWidget);
      expect(find.text('1 tagg utan recept'), findsOneWidget);
      expect(find.text('Glömd'), findsNothing);
      // The count sits on the right as a bare number, no "recept" suffix.
      expect(find.text('34'), findsOneWidget);
      expect(find.text('34 recept'), findsNothing);
    });

    testWidgets('a tag row has the rule summary, no dot and the count to the '
        'right of the name', (tester) async {
      fakeVm.setState(
        tags: [PersonalTag.create(name: 'Snabbt')],
        usageCounts: {'Snabbt': 18},
      );
      await pumpView(tester);

      expect(find.text('Inga regler'), findsOneWidget);
      final name = tester.getTopLeft(find.text('Snabbt')).dx;
      final count = tester.getTopLeft(find.text('18')).dx;
      expect(count, greaterThan(name));
      expect(find.byType(ButleryDisc), findsNothing);
    });

    testWidgets('at 200 % text the row, search, sort and footer still lay out '
        'without overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Ett ganska långt taggnamn som måste vika'),
        ],
        usageCounts: {'Ett ganska långt taggnamn som måste vika': 128},
      );
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(testApp());
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('128'), findsOneWidget);
      expect(find.text('Sortera: Användning'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('personal-tags-create')),
          matching: find.text('Ny tagg'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the search narrows the list by name and says so when '
        'nothing matches', (tester) async {
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Snabbt'),
          PersonalTag.create(name: 'Vegetariskt'),
        ],
        usageCounts: {'Snabbt': 3, 'Vegetariskt': 5},
      );
      await pumpView(tester);

      await tester.enterText(
        find.byKey(const ValueKey('personal-tags-search')),
        'veg',
      );
      await tester.pump();
      expect(find.text('Vegetariskt'), findsOneWidget);
      expect(find.text('Snabbt'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('personal-tags-search')),
        'zzz',
      );
      await tester.pump();
      expect(find.text('Inga taggar matchar sökningen'), findsOneWidget);
    });

    testWidgets('Ny tagg is a footer button that opens the Skapa sheet with '
        'both rows', (tester) async {
      fakeVm.setState(tags: [PersonalTag.create(name: 'Snabbt')]);
      await pumpView(tester);

      final footer = find.byKey(const ValueKey('personal-tags-create'));
      expect(
        find.descendant(of: footer, matching: find.text('Ny tagg')),
        findsOneWidget,
      );
      await tester.tap(footer);
      await tester.pumpAndSettle();

      // One in the footer, one row in the sheet.
      expect(find.text('Ny tagg'), findsNWidgets(2));
      expect(find.text('Ny grupp'), findsOneWidget);

      await tester.tap(find.text('Ny grupp'));
      await tester.pumpAndSettle();
      expect(find.text('Skapa grupp'), findsOneWidget);
    });

    testWidgets('a group ends with a row whose sheet renames or deletes it', (
      tester,
    ) async {
      final group = PersonalTagGroup.create(name: 'Kvällsmat');
      fakeVm.setState(
        tags: [PersonalTag.create(name: 'Pasta').copyWith(groupId: group.id)],
        groups: [group],
        usageCounts: {'Pasta': 3},
      );
      await pumpView(tester);

      await tester.tap(find.text('Hantera gruppen'));
      await tester.pumpAndSettle();

      expect(find.text('Byt namn'), findsOneWidget);
      expect(find.text('Radera gruppen'), findsOneWidget);

      await tester.tap(find.text('Radera gruppen'));
      await tester.pumpAndSettle();
      expect(find.text('Radera gruppen?'), findsOneWidget);
      await tester.tap(find.text('Avbryt'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Hantera gruppen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Byt namn'));
      await tester.pumpAndSettle();
      expect(find.text('Byt namn på grupp'), findsOneWidget);
    });

    testWidgets('Radera oanvända taggar asks first and deletes on confirm', (
      tester,
    ) async {
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Fika'),
          PersonalTag.create(name: 'Glömd'),
        ],
        usageCounts: {'Fika': 2},
      );
      await pumpView(tester);

      await tester.tap(find.text('Oanvända'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Radera alla'));
      await tester.pumpAndSettle();
      expect(find.text('Radera oanvända taggar?'), findsOneWidget);
      expect(fakeVm.deleteUnusedCalls, 0);

      await tester.tap(find.text('Avbryt'));
      await tester.pumpAndSettle();
      expect(fakeVm.deleteUnusedCalls, 0);

      await tester.tap(find.text('Radera alla'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('Radera oanvända taggar'),
          matching: find.bySubtype<FilledButton>(),
        ),
      );
      await tester.pumpAndSettle();
      expect(fakeVm.deleteUnusedCalls, 1);
    });

    testWidgets('a tap on an unused tag opens that tag\'s page', (
      tester,
    ) async {
      final unused = PersonalTag.create(name: 'Glömd');
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Fika'),
          unused,
        ],
        usageCounts: {'Fika': 2},
      );
      await pumpView(tester);

      await tester.tap(find.text('Oanvända'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(unused.id)));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TagDetailView>(find.byType(TagDetailView)).tagId,
        unused.id,
      );
    });

    testWidgets('Slå ihop keeps the tag chosen and merges the others into '
        'it', (tester) async {
      final first = PersonalTag.create(name: 'Snabbt');
      final second = PersonalTag.create(name: 'Vardag');
      fakeVm.setState(
        tags: [first, second],
        usageCounts: {'Snabbt': 1, 'Vardag': 3},
      );
      await pumpView(tester);

      await tester.tap(
        find.byKey(const ValueKey('personal-tags-select-enter')),
      );
      await tester.pump();
      await tester.tap(find.text('Snabbt'));
      await tester.tap(find.text('Vardag'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Slå ihop'));
      await tester.pumpAndSettle();
      expect(find.text('Slå ihop taggar'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('merge-keep-${second.id}')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('Slå ihop').last,
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      await tester.pumpAndSettle();

      expect(fakeVm.merges, hasLength(1));
      expect(fakeVm.merges.single.$1, second.id);
      expect(fakeVm.merges.single.$2, [first.id]);
    });

    testWidgets('a tap on a tag opens that tag\'s page', (tester) async {
      final tag = PersonalTag.create(name: 'Snabbt');
      fakeVm.setState(tags: [tag], usageCounts: {'Snabbt': 1});
      await pumpView(tester);

      await tester.tap(find.text('Snabbt'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TagDetailView>(find.byType(TagDetailView)).tagId,
        tag.id,
      );
    });

    testWidgets('long press on a tag still enters selection', (tester) async {
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Snabbt'),
          PersonalTag.create(name: 'Vardag'),
        ],
        usageCounts: {'Snabbt': 1, 'Vardag': 1},
      );
      await pumpView(tester);

      await tester.longPress(find.text('Snabbt'));
      await tester.pump();

      expect(find.text('1 vald'), findsOneWidget);
    });

    testWidgets('the sort button opens a choice sheet', (tester) async {
      fakeVm.setState(tags: [PersonalTag.create(name: 'Snabbt')]);
      await pumpView(tester);

      await tester.tap(find.byKey(const ValueKey('personal-tags-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sortera'));
      await tester.pumpAndSettle();

      expect(find.text('Namn'), findsWidgets);
    });

    testWidgets('picking Namn in the sort sheet orders the tags by name', (
      tester,
    ) async {
      fakeVm.setState(
        tags: [
          PersonalTag.create(name: 'Apelsin'),
          PersonalTag.create(name: 'Zucchini'),
        ],
        usageCounts: {'Apelsin': 1, 'Zucchini': 5},
      );
      await pumpView(tester);
      double y(String name) => tester.getTopLeft(find.text(name)).dy;
      // The default order is by use, so the more used tag comes first.
      expect(y('Zucchini'), lessThan(y('Apelsin')));

      await tester.tap(find.byKey(const ValueKey('personal-tags-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sortera'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Namn').last);
      await tester.pumpAndSettle();

      expect(y('Apelsin'), lessThan(y('Zucchini')));
    });

    testWidgets('"Tillämpa regler på alla recept" runs every tag\'s rules and '
        'says how many recipes changed', (tester) async {
      fakeVm.setState(tags: [PersonalTag.create(name: 'Snabbt')]);
      await pumpView(tester);

      await tester.tap(find.byKey(const ValueKey('personal-tags-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tillämpa regler på alla recept'));
      await tester.pump();
      await tester.pump();

      expect(find.byType(RetagProgressDialog), findsOneWidget);
      expect(find.text('Går igenom recept …'), findsOneWidget);
      expect(find.text('Går igenom 3 av 12 recept …'), findsOneWidget);
      // null: no single tag, so all of them.
      expect(fakeVm.appliedFor, [null]);

      fakeVm.applied.complete(
        const BatchApplyResult(
          recipesProcessed: 12,
          recipesModified: 2,
          tagsApplied: 5,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RetagProgressDialog), findsNothing);
      expect(find.text('2 recept uppdaterade'), findsOneWidget);
    });
  });
}

class _RecordingTagVm extends FakePersonalTagViewModel {
  int deleteUnusedCalls = 0;
  final merges = <(String, List<String>)>[];
  final appliedFor = <String?>[];

  /// Made on first use, so it belongs to the test's own fake clock.
  late final applied = Completer<BatchApplyResult>();

  @override
  Future<BatchApplyResult> applyRulesToExistingRecipes({
    String? onlyTagId,
    void Function(int completed, int total)? onProgress,
  }) {
    appliedFor.add(onlyTagId);
    onProgress?.call(3, 12);
    return applied.future;
  }

  @override
  Future<int> mergeTagsInto(String targetId, List<String> sourceIds) async {
    merges.add((targetId, sourceIds));
    return sourceIds.length;
  }

  @override
  Future<int> deleteUnusedTags() async {
    deleteUnusedCalls++;
    return unusedTags.length;
  }
}
