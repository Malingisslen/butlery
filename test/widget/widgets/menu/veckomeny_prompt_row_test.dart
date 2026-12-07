/// The week generator's prompt row: the field alone (the main button is in the
/// bottom row), its compact form on a planned week, and the offline reason
/// said once under the field.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/menu/veckomeny_prompt_row.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _FakeOffline extends ChangeNotifier implements OfflineService {
  @override
  bool get isOnline => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late TextEditingController controller;

  setUp(() => controller = TextEditingController(text: 'pasta'));
  tearDown(() => controller.dispose());

  Future<void> pump(
    WidgetTester tester, {
    bool compact = false,
    bool isGenerating = false,
    double width = 420,
    VoidCallback? onClear,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: VeckomenyPromptRow(
          controller: controller,
          isGenerating: isGenerating,
          compact: compact,
          onClear: onClear ?? () {},
          onChanged: () {},
        ),
      ),
    );
  }

  group('VeckomenyPromptRow', () {
    testWidgets('the prompt field takes one to three lines', (tester) async {
      controller.text =
          'Vegetariskt hela veckan, max 30 minuter per middag, '
          'inga svamp- eller fiskrätter och gärna något med ugn';
      await pump(tester);

      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.maxLines, 3);
      expect(editable.minLines, 1);
    });

    testWidgets(
      'the row holds no button: the main action is the bottom row\'s',
      (
        tester,
      ) async {
        await pump(tester);

        expect(find.byType(HeroButton), findsNothing);
        expect(find.byType(ElevatedButton), findsNothing);
        expect(find.text('Föreslå veckomeny'), findsNothing);
        expect(find.text('Generera ny meny'), findsNothing);
      },
    );

    testWidgets('the field takes the whole width, at any text size', (
      tester,
    ) async {
      await pump(tester, width: 320);

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(StyledInput)).width, greaterThan(250));
    });

    testWidgets('the clear cross empties through onClear', (tester) async {
      var cleared = 0;
      await pump(tester, onClear: () => cleared++);

      await tester.tap(find.byTooltip('Rensa'));
      expect(cleared, 1);
    });

    testWidgets('an empty field is allowed and has no clear cross', (
      tester,
    ) async {
      controller.clear();
      await pump(tester);

      expect(find.byTooltip('Rensa'), findsNothing);
    });

    testWidgets('compact: the field alone with the question as its '
        'placeholder; the label returns with the full form', (tester) async {
      controller.clear();
      await pump(tester, compact: true);
      const example = 'Till exempel 3 middagar, 2 luncher och 1 frukost';
      expect(find.text('Vad vill du ha för meny?'), findsOneWidget);
      expect(find.text(example), findsNothing);

      await pump(tester);
      // The label above the field, and the example as the placeholder.
      expect(find.text('Vad vill du ha för meny?'), findsOneWidget);
      expect(find.text(example), findsOneWidget);
      expect(find.byType(StyledInput), findsOneWidget);
    });

    testWidgets('while generating the field is off', (tester) async {
      controller.clear();
      await pump(tester, compact: true, isGenerating: true);

      expect(
        tester.widget<TextField>(find.byType(TextField)).enabled,
        isFalse,
      );
    });
  });

  group('VeckomenyPromptRow offline', () {
    setUp(() async {
      await GetIt.instance.reset();
      GetIt.instance.registerSingleton<OfflineService>(_FakeOffline());
      prod.ServiceLocator.initialize(DIContainer());
    });

    tearDown(() async {
      prod.ServiceLocator.reset();
      await GetIt.instance.reset();
    });

    testWidgets('the reason is said once, under the field', (tester) async {
      await pump(tester);

      expect(tester.takeException(), isNull);
      final reason = find.byKey(VeckomenyOfflineReason.reasonKey);
      expect(reason, findsOneWidget);
      expect(
        tester.getRect(reason).top,
        greaterThanOrEqualTo(tester.getRect(find.byType(StyledInput)).bottom),
      );
    });
  });
}
