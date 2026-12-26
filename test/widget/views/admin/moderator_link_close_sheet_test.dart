// BUT-681: the "Stäng en receptlänk" sheet, from the page menu to the close.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/social/report_reason.dart';
import 'package:butlery/services/moderation/moderation_appeals_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/views/admin/moderator_link_close_sheet.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockReports extends Mock implements ReportService {}

class _MockAppeals extends Mock implements ModerationAppealsService {}

final _sv = AppLocalizationsSv();
const _title = 'Mormors långkok med rotfrukter och timjan';

void main() {
  late _MockReports reports;
  late _MockAppeals appeals;

  setUp(() async {
    await GetIt.instance.reset();
    reports = _MockReports();
    appeals = _MockAppeals();
    when(() => reports.watchIsAdmin()).thenAnswer((_) => Stream.value(true));
    GetIt.instance.registerSingleton<ModerationAppealsService>(appeals);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  void answer(String link, {bool open = true, bool closed = false}) {
    when(() => appeals.closeReportedRecipeLink(link)).thenAnswer(
      (_) async =>
          ReportedRecipeLink(title: _title, open: open, closed: closed),
    );
  }

  Future<void> openSheet(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ModeratorPageMenu(reportService: reports),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_sv.socialMoreOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_sv.moderatorLinkCloseEntry));
    await tester.pumpAndSettle();
  }

  Future<void> lookUp(WidgetTester tester, String link) async {
    await tester.enterText(find.byKey(const ValueKey('link-field')), link);
    await tester.pump();
    final button = find.byKey(const ValueKey('link-look-up'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('someone who is not an admin gets no menu', (tester) async {
    when(() => reports.watchIsAdmin()).thenAnswer((_) => Stream.value(false));
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ModeratorPageMenu(reportService: reports),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip(_sv.socialMoreOptions), findsNothing);
  });

  testWidgets('the link cannot be changed while its answer is on the way', (
    tester,
  ) async {
    final answered = Completer<ReportedRecipeLink>();
    when(
      () => appeals.closeReportedRecipeLink('abc'),
    ).thenAnswer((_) => answered.future);
    bool readOnly() => tester
        .widget<EditableText>(
          find.descendant(
            of: find.byKey(const ValueKey('link-field')),
            matching: find.byType(EditableText),
          ),
        )
        .readOnly;
    await openSheet(tester);
    await tester.enterText(find.byKey(const ValueKey('link-field')), 'abc');
    await tester.pump();
    expect(readOnly(), isFalse);

    await tester.tap(find.byKey(const ValueKey('link-look-up')));
    await tester.pump();
    expect(readOnly(), isTrue);

    answered.complete(
      const ReportedRecipeLink(title: _title, open: true, closed: false),
    );
    await tester.pumpAndSettle();
    expect(readOnly(), isFalse);
  });

  testWidgets('looks up, closes for the chosen reason and confirms', (
    tester,
  ) async {
    answer('abc');
    when(
      () => appeals.closeReportedRecipeLink(
        'abc',
        reason: ReportReason.copyright,
      ),
    ).thenAnswer(
      (_) async =>
          const ReportedRecipeLink(title: _title, open: true, closed: true),
    );
    await openSheet(tester);
    await lookUp(tester, 'abc');

    expect(find.text(_title), findsOneWidget);
    expect(find.text(_sv.moderatorLinkOpen), findsOneWidget);
    expect(find.text(_sv.moderatorLinkOwnerTold), findsOneWidget);
    // Nothing is chosen yet, so the button does nothing.
    await tapVisible(tester, find.byKey(const ValueKey('link-close')));
    verifyNever(
      () => appeals.closeReportedRecipeLink(
        any(),
        reason: any(named: 'reason', that: isNotNull),
      ),
    );

    await tapVisible(tester, find.text(_sv.reportReasonCopyright));
    await tapVisible(tester, find.byKey(const ValueKey('link-close')));

    expect(find.byType(ModeratorLinkCloseSheet), findsNothing);
    expect(find.text(_sv.moderatorLinkClosed), findsOneWidget);
  });

  testWidgets('a refused link is named under the field, and editing after an '
      'answer returns to step 1', (tester) async {
    when(
      () => appeals.closeReportedRecipeLink('gone'),
    ).thenThrow(const RecipeLinkException(RecipeLinkFailure.notFound));
    when(
      () => appeals.closeReportedRecipeLink('hej'),
    ).thenThrow(const RecipeLinkException(RecipeLinkFailure.invalidLink));
    answer('abc', open: false);
    await openSheet(tester);

    await lookUp(tester, 'gone');
    expect(find.text(_sv.moderatorLinkNotFound), findsOneWidget);
    await lookUp(tester, 'hej');
    expect(find.text(_sv.moderatorLinkInvalid), findsOneWidget);

    await lookUp(tester, 'abc');
    expect(find.text(_sv.moderatorLinkNotOpen), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('link-field')), 'abcd');
    await tester.pump();
    expect(find.text(_title), findsNothing);
    expect(find.byKey(const ValueKey('link-close')), findsNothing);
    expect(find.byKey(const ValueKey('link-look-up')), findsOneWidget);
  });

  testWidgets('another failure offers the same button again', (tester) async {
    when(
      () => appeals.closeReportedRecipeLink('abc'),
    ).thenThrow(const RecipeLinkException(RecipeLinkFailure.other));
    await openSheet(tester);

    await lookUp(tester, 'abc');

    expect(find.text(_sv.errorGeneric), findsOneWidget);
    expect(find.byKey(const ValueKey('link-look-up')), findsOneWidget);
  });

  testWidgets('a link a moderator already closed offers no reasons', (
    tester,
  ) async {
    answer('abc', closed: true);
    await openSheet(tester);

    await lookUp(tester, 'abc');

    expect(find.text(_sv.moderatorLinkAlreadyClosed), findsOneWidget);
    expect(find.byType(RadioListTile<ReportReason>), findsNothing);
    expect(find.byKey(const ValueKey('link-close')), findsNothing);
  });

  testWidgets('both steps fit at double text size', (tester) async {
    answer('abc');
    await openSheet(tester, textScale: 2);
    expect(tester.takeException(), isNull);

    await lookUp(tester, 'abc');

    expect(find.byKey(const ValueKey('link-close')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
