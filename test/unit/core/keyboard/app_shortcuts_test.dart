// test/unit/core/keyboard/app_shortcuts_test.dart
//
// BUT-521: behavioral tests for the top-level keyboard layer. The
// `Shortcuts → Actions dispatch` group pumps a minimal MaterialApp wrapped in
// `Shortcuts` + `Actions`, simulates a key press via `tester.sendKeyEvent`,
// and asserts the corresponding `Intent` was dispatched (via a tracked
// override action) — proving the activator → intent → action chain is wired
// correctly. The `AppShortcuts.bindings` and `mainTabSwitchRequest` groups
// pump nothing: they are plain unit tests over the binding map and the
// notifier.
//
// We override the top-level Actions inside the test tree so the assertion
// is "the right Intent fired", not "a real navigator pop happened" — that
// would require a full app shell and wouldn't add coverage of the shortcut
// layer itself.
//
// The `Backspace vs. text editing` group is the deliberate exception: it uses
// the REAL `AppActions.dispatch()` map and asserts a real pop. What it proves
// is that the production NavigateBack action DISABLES itself in a text field,
// and a capturing stub is always enabled — so a stub there could never fail,
// however the production action behaved. It also mounts the layer via
// `MaterialApp.builder`, because that placement is the whole cause of the
// conflict being tested.

import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/keyboard/app_shortcuts.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  _tabSwitchGuardTests();
  group('AppShortcuts.bindings', () {
    test('contains all 8 documented bindings', () {
      // Acts as a contract test: if any binding is removed accidentally,
      // a11y reviewers see a failing assertion before merge. Keep this
      // count in sync with the table in the BUT-521 spec.
      expect(AppShortcuts.bindings.length, 8);
    });

    test('maps Esc to CloseDialogIntent', () {
      final intent = AppShortcuts.bindings.entries
          .firstWhere(
            (e) =>
                e.key is SingleActivator &&
                (e.key as SingleActivator).trigger == LogicalKeyboardKey.escape,
          )
          .value;
      expect(intent, isA<CloseDialogIntent>());
    });

    test('maps Backspace to NavigateBackIntent', () {
      final intent = AppShortcuts.bindings.entries
          .firstWhere(
            (e) =>
                e.key is SingleActivator &&
                (e.key as SingleActivator).trigger ==
                    LogicalKeyboardKey.backspace,
          )
          .value;
      expect(intent, isA<NavigateBackIntent>());
    });
  });

  group('Shortcuts → Actions dispatch', () {
    /// Pumps a stub app with the production Shortcuts map and a test-local
    /// Actions map that captures which Intent fired. Returns the captured
    /// intent type list so tests can assert on order + count.
    Future<List<Type>> pumpAndPress(
      WidgetTester tester,
      List<LogicalKeyboardKey> keys,
    ) async {
      final fired = <Type>[];

      Action<T> capture<T extends Intent>() => CallbackAction<T>(
        onInvoke: (intent) {
          fired.add(T);
          return null;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Shortcuts(
            shortcuts: AppShortcuts.bindings,
            child: Actions(
              actions: <Type, Action<Intent>>{
                CloseDialogIntent: capture<CloseDialogIntent>(),
                NavigateBackIntent: capture<NavigateBackIntent>(),
                OpenSearchIntent: capture<OpenSearchIntent>(),
                GoToRecipesIntent: capture<GoToRecipesIntent>(),
                GoToMenuIntent: capture<GoToMenuIntent>(),
                GoToShoppingIntent: capture<GoToShoppingIntent>(),
                GoToMoreIntent: capture<GoToMoreIntent>(),
                SubmitFormIntent: capture<SubmitFormIntent>(),
              },
              child: const Focus(
                autofocus: true,
                child: SizedBox(width: 100, height: 100),
              ),
            ),
          ),
        ),
      );
      // Let autofocus settle so the Shortcuts widget owns the focus root.
      await tester.pumpAndSettle();

      for (final key in keys) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      return fired;
    }

    testWidgets('Esc fires CloseDialogIntent', (tester) async {
      final fired = await pumpAndPress(tester, [LogicalKeyboardKey.escape]);
      expect(fired, [CloseDialogIntent]);
    });

    testWidgets('Backspace fires NavigateBackIntent', (tester) async {
      final fired = await pumpAndPress(tester, [LogicalKeyboardKey.backspace]);
      expect(fired, [NavigateBackIntent]);
    });

    testWidgets('Ctrl+K fires OpenSearchIntent', (tester) async {
      // We use control here (not meta) because the test runs on the host
      // platform's `defaultTargetPlatform`, which is `android` in flutter
      // test by default — non-Mac → control branch.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final fired = await pumpAndPress(tester, [LogicalKeyboardKey.keyK]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(fired, [OpenSearchIntent]);
    });

    testWidgets('Ctrl+1 fires GoToRecipesIntent', (tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final fired = await pumpAndPress(tester, [LogicalKeyboardKey.digit1]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(fired, [GoToRecipesIntent]);
    });

    testWidgets('Ctrl+4 fires GoToMoreIntent', (tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final fired = await pumpAndPress(tester, [LogicalKeyboardKey.digit4]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(fired, [GoToMoreIntent]);
    });
  });

  group('Backspace vs. text editing', () {
    // These two use the REAL `AppActions.dispatch()` map, not a capturing
    // stub: the whole question is whether the production NavigateBack action
    // disables itself, and a stub action is always enabled. The app's
    // Shortcuts layer is mounted inside `MaterialApp.builder`, i.e. below
    // `DefaultTextEditingShortcuts` and therefore nearer a focused field, so
    // it sees Backspace first and would swallow the delete.

    // Mirrors `butlery_app.dart`: the keyboard layer goes in
    // `MaterialApp.builder` so it wraps the whole navigator, which is exactly
    // what puts it below `DefaultTextEditingShortcuts`.
    Widget app(Widget home) => MaterialApp(
      navigatorKey: appNavigatorKey,
      builder: (context, child) => Shortcuts(
        shortcuts: AppShortcuts.bindings,
        child: Actions(
          actions: AppActions.dispatch(),
          child: Focus(autofocus: true, child: child ?? const SizedBox()),
        ),
      ),
      home: home,
    );

    testWidgets('Backspace still deletes a character in a focused field', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'abc');
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        app(
          Material(child: TextField(controller: controller, autofocus: true)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();

      expect(controller.text, 'ab');
    });

    testWidgets('Backspace still pops a route when no field has focus', (
      tester,
    ) async {
      await tester.pumpWidget(app(const Material(child: Text('root'))));
      await tester.pumpAndSettle();

      appNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Material(child: Text('pushed')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('pushed'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();

      expect(find.text('pushed'), findsNothing);
    });
  });

  group('mainTabSwitchRequest notifier', () {
    test('publishes the requested tab index to listeners', () {
      // Start fresh so previous tests don't bleed into this assertion.
      mainTabSwitchRequest.value = 0;

      final received = <int>[];
      void listener() => received.add(mainTabSwitchRequest.value);
      mainTabSwitchRequest.addListener(listener);
      addTearDown(() => mainTabSwitchRequest.removeListener(listener));

      mainTabSwitchRequest.value = 2;
      mainTabSwitchRequest.value = 1;
      // Re-emitting the same value must not double-fire (ValueNotifier
      // contract — the layout depends on it to skip redundant setState).
      mainTabSwitchRequest.value = 1;

      expect(received, [2, 1]);
    });
  });
}

void _tabSwitchGuardTests() {
  group('Tab shortcut and unsaved input', () {
    setUp(AppActions.mainMenuOpened);
    tearDown(AppActions.mainMenuClosed);

    testWidgets('a dirty form asks once and stays put', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: appNavigatorKey,
          builder: (context, child) => Shortcuts(
            shortcuts: AppShortcuts.bindings,
            child: Actions(
              actions: AppActions.dispatch(),
              child: Focus(autofocus: true, child: child!),
            ),
          ),
          home: const Scaffold(body: Text('root')),
        ),
      );
      var asked = 0;
      appNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) asked++;
            },
            child: const Scaffold(body: Text('form')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(asked, 1);
      expect(find.text('form'), findsOneWidget);
    });
  });

  group('Tab shortcut on a clean stack', () {
    setUp(AppActions.mainMenuOpened);
    tearDown(AppActions.mainMenuClosed);

    final chords = <(LogicalKeyboardKey, int)>[
      (LogicalKeyboardKey.digit1, 0),
      (LogicalKeyboardKey.digit2, 1),
      (LogicalKeyboardKey.digit3, 2),
      (LogicalKeyboardKey.digit4, 3),
    ];

    for (final chord in chords) {
      testWidgets('Ctrl+${chord.$1.keyLabel} pops every pushed route and '
          'asks for tab ${chord.$2}', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: appNavigatorKey,
            builder: (context, child) => Shortcuts(
              shortcuts: AppShortcuts.bindings,
              child: Actions(
                actions: AppActions.dispatch(),
                child: Focus(autofocus: true, child: child!),
              ),
            ),
            home: const Scaffold(body: Text('root')),
          ),
        );
        // A tab other than the one asked for, so the assertion cannot pass on
        // the notifier's starting value.
        mainTabSwitchRequest.value = (chord.$2 + 1) % 4;
        for (final name in ['one', 'two', 'three']) {
          appNavigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(body: Text(name)),
            ),
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('three'), findsOneWidget);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(chord.$1);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(find.text('root'), findsOneWidget);
        expect(appNavigatorKey.currentState!.canPop(), isFalse);
        expect(mainTabSwitchRequest.value, chord.$2);
      });
    }
  });
}
