/// "Dela som bild": the sheet hands exactly one PNG of the right size to the
/// share menu, stays open when the menu is dismissed, and reports a failure.
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:share_plus/share_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart'
    show SharePlatform;

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/views/veckomeny_view.dart';
import 'package:butlery/widgets/menu/week_share_image.dart';

import '../../views/flows/veckomeny_flow_harness.dart';

class _FakeSharePlatform extends SharePlatform with MockPlatformInterfaceMixin {
  final List<ShareParams> calls = [];
  ShareResultStatus status = ShareResultStatus.success;
  Object? error;
  Completer<ShareResult>? hold;

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    final pending = hold;
    if (pending != null) return pending.future;
    final e = error;
    if (e != null) throw e;
    return ShareResult('', status);
  }
}

void main() {
  late _FakeSharePlatform share;
  late VeckomenyFlowHarness h;
  final week = IsoWeekUtils.isoWeekNumber(
    IsoWeekUtils.weekStartOf(flowMonday),
  );

  // SharePlus captures the platform once, so it is set before anything reads
  // SharePlus.instance.
  setUpAll(() {
    share = _FakeSharePlatform();
    SharePlatform.instance = share;
  });

  setUp(() async {
    share.calls.clear();
    share.status = ShareResultStatus.success;
    share.error = null;
    share.hold = null;
    h = VeckomenyFlowHarness();
    await h.setUp();
    h.seedWeek(3);
  });

  tearDown(() => h.tearDown());

  Future<void> openSheet(WidgetTester tester, {double textScale = 1}) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester, home: const VeckomenyView());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dela som bild'));
      await tester.pumpAndSettle();
    });
  }

  /// Image encoding runs on the engine thread, outside the fake clock, and a
  /// loaded machine takes its time: wait for the share, not for a fixed while.
  Future<void> shareStarted(WidgetTester tester) async {
    for (var i = 0; i < 400 && share.calls.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    expect(
      share.calls,
      isNotEmpty,
      reason: 'the image never reached the share',
    );
  }

  Future<void> tapShare(WidgetTester tester) async {
    final button = find.widgetWithText(FilledButton, 'Dela');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await shareStarted(tester);
    await tester.pumpAndSettle();
  }

  testWidgets('shows the heading, the sentence, the preview and both buttons', (
    tester,
  ) async {
    await openSheet(tester);

    expect(find.text('Dela som bild'), findsOneWidget);
    expect(
      find.text(
        'Bilden öppnas i telefonens delningsmeny. Den är alltid ljus, så den '
        'går att skriva ut.',
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(WeekShareImage),
        matching: find.textContaining('Sparad 0', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Dela'), findsOneWidget);
    expect(find.text('Avbryt'), findsOneWidget);
  });

  testWidgets('"Dela" shares one 1200 x 1698 PNG and closes the sheet', (
    tester,
  ) async {
    await openSheet(tester);
    final fetchesBefore = h.repository.fetches;
    final savesBefore = h.repository.saves.length;

    await tapShare(tester);

    expect(share.calls, hasLength(1));
    final call = share.calls.single;
    expect(call.files, hasLength(1));
    final file = call.files!.single;
    expect(file.mimeType, 'image/png');
    expect(call.fileNameOverrides, ['vecka-$week.png']);
    expect(call.subject, startsWith('Vecka $week · '));
    expect(call.sharePositionOrigin, isNotNull);

    final Uint8List bytes =
        await tester.runAsync(file.readAsBytes) as Uint8List;
    expect(bytes.sublist(0, 8), [
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ]);
    final ihdr = ByteData.sublistView(bytes, 16, 24);
    expect(ihdr.getUint32(0), 1200);
    expect(ihdr.getUint32(4), 1698);

    expect(find.text('Avbryt'), findsNothing);
    expect(h.repository.fetches, fetchesBefore);
    expect(h.repository.saves.length, savesBefore);
  });

  testWidgets('a dismissed share menu leaves the sheet open and "Dela" free', (
    tester,
  ) async {
    share.status = ShareResultStatus.dismissed;
    await openSheet(tester);

    await tapShare(tester);

    expect(share.calls, hasLength(1));
    expect(find.text('Avbryt'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Dela'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a share that throws says so and keeps the sheet', (
    tester,
  ) async {
    share.error = StateError('no share');
    await openSheet(tester);

    await tapShare(tester);

    expect(find.text('Bilden kunde inte skapas.'), findsOneWidget);
    expect(find.text('Avbryt'), findsOneWidget);
  });

  testWidgets('"Avbryt" closes the sheet without sharing', (tester) async {
    await openSheet(tester);

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    expect(share.calls, isEmpty);
    expect(find.text('Avbryt'), findsNothing);
  });

  testWidgets('a second "Dela" tap while the first share is pending does '
      'nothing, and the button is back once the menu is dismissed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final pending = Completer<ShareResult>();
    share.hold = pending;
    await openSheet(tester);
    final button = find.widgetWithText(FilledButton, 'Dela');
    bool canTap() => tester
        .getSemantics(button)
        .getSemanticsData()
        .hasAction(
          SemanticsAction.tap,
        );
    expect(canTap(), isTrue, reason: 'positive control: idle button taps');

    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await shareStarted(tester);
    expect(share.calls, hasLength(1), reason: 'premise: first share started');
    expect(canTap(), isFalse);

    await tester.tap(button, warnIfMissed: false);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(share.calls, hasLength(1));

    pending.complete(ShareResult('', ShareResultStatus.dismissed));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('Avbryt'), findsOneWidget);
    expect(canTap(), isTrue);
    expect(share.calls, hasLength(1));
    semantics.dispose();
  });

  testWidgets('at 320 px and 200 % text the sheet scrolls and reaches "Dela"', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester, home: const VeckomenyView());
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Dela som bild'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dela som bild'));
      await tester.pumpAndSettle();
    });

    final button = find.widgetWithText(FilledButton, 'Dela');
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();

    final rect = tester.getRect(button);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(640));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });
}
