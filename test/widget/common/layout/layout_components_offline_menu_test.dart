// The LayoutComponents doors to the offline badge and the save-menu dialog.
// The widgets behind them have their own suites (status_indicators_simplified,
// menu_save_dialog); these cover what the door adds.
library;

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/offline/sync_queue_source.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/menu_persistence/menu_save_dialog.dart';
import 'package:butlery/widgets/menu/veckomeny_dialogs.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/helpers/base_widget_test.dart';
import '../../views/sync/fake_sync_queue_source.dart';

class _MockMenuViewModel extends Mock implements MenuViewModel {}

final _sv = lookupAppLocalizations(const Locale('sv'));

Widget _app(Widget body) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: AppTheme.lightTheme,
  home: Scaffold(body: body),
);

QueuedChange _change(String id) => QueuedChange(
  kind: QueuedChangeKind.recipe,
  id: id,
  operation: QueuedOperation.update,
  queuedAt: clock.now(),
);

void main() {
  setUpAll(() async => BaseWidgetTest.setupWidget());
  tearDown(() async => BaseWidgetTest.teardownWidget());

  group('LayoutComponents offline badge', () {
    late FakeOfflineService offline;
    late FakeSyncQueueSource source;

    setUp(() async {
      offline = FakeOfflineService()..setOnline(false);
      await registerOffline(offline);
      source = FakeSyncQueueSource(changes: [_change('a'), _change('b')]);
      SyncQueueSource.debugOverride = source;
    });

    tearDown(() => SyncQueueSource.debugOverride = null);

    testWidgets('counts the waiting changes and follows the queue', (
      tester,
    ) async {
      await tester.pumpWidget(_app(LayoutComponents.offlineIndicator()));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 ändringar väntar'), findsOneWidget);

      source.set([_change('a')]);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 ändring väntar'), findsOneWidget);
    });

    testWidgets('a given count wins over the queue', (tester) async {
      await tester.pumpWidget(
        _app(LayoutComponents.offlineIndicator(pendingCount: 7)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('7 ändringar väntar'), findsOneWidget);
      expect(find.textContaining('2 ändringar väntar'), findsNothing);
    });

    testWidgets('the status icon shows only offline', (tester) async {
      await tester.pumpWidget(_app(LayoutComponents.offlineStatusIcon()));
      expect(find.byIcon(ButleryIcons.wifiOff), findsOneWidget);

      offline.setOnline(true);
      await tester.pump();
      expect(find.byIcon(ButleryIcons.wifiOff), findsNothing);
    });
  });

  group('save menu dialog from the week view', () {
    late _MockMenuViewModel viewModel;
    final weekEntries = <WeekTemplateEntry>[];
    final friends = <UserProfile>[];

    setUp(() {
      viewModel = _MockMenuViewModel();
      when(() => viewModel.totalRecipeCount).thenReturn(3);
      when(() => viewModel.menu).thenReturn({});
    });

    Future<void> open(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1200, 1800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => VeckomenyDialogs.showSaveMenuDialog(
                context,
                viewModel: viewModel,
                availableFriends: friends,
                weekEntries: weekEntries,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('with no menu it says so and opens nothing', (tester) async {
      when(() => viewModel.hasMenu).thenReturn(false);

      await open(tester);

      expect(find.byType(SaveMenuDialog), findsNothing);
      expect(find.text(_sv.menuCreateBeforeSave), findsOneWidget);
    });

    testWidgets('with a menu it opens the dialog, and Avbryt saves nothing', (
      tester,
    ) async {
      when(() => viewModel.hasMenu).thenReturn(true);

      await open(tester);

      final dialog = tester.widget<SaveMenuDialog>(find.byType(SaveMenuDialog));
      expect(dialog.viewModel, same(viewModel));
      expect(dialog.weekEntries, same(weekEntries));
      expect(dialog.availableFriends, same(friends));
      expect(find.text(_sv.menuCreateBeforeSave), findsNothing);

      await tester.tap(find.text(_sv.commonCancel));
      await tester.pumpAndSettle();

      expect(find.byType(SaveMenuDialog), findsNothing);
      verifyNever(
        () => viewModel.saveMenuWithNameAndComment(
          any(),
          any(),
          shareWithFriends: any(named: 'shareWithFriends'),
          selectedFriendIds: any(named: 'selectedFriendIds'),
          shareMessage: any(named: 'shareMessage'),
          weekEntries: any(named: 'weekEntries'),
        ),
      );
    });
  });
}
