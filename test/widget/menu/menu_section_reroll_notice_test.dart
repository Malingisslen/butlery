// BUT-2553: a re-roll that found nothing says so, in place of doing nothing.
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/menu_list_rows.dart';

import '../../infrastructure/helpers/base_widget_test.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

class _Vm extends Mock implements MenuViewModel {}

void main() {
  setUpAll(BaseWidgetTest.setupWidget);
  tearDownAll(BaseWidgetTest.teardownWidget);

  final l10n = AppLocalizationsSv();
  final nothingMore = l10n.menuPartialBody;
  final tookTwo = l10n.weekMenuDraftDropped(2);

  for (final (dropped, notice) in [
    (0, nothingMore),
    (2, tookTwo),
    (null, null),
  ]) {
    testWidgets('$dropped taken off shows ${notice ?? 'no notice'}', (
      tester,
    ) async {
      final vm = _Vm();
      when(() => vm.isGenerating).thenReturn(false);
      when(() => vm.canEditMenu).thenReturn(true);
      when(
        () => vm.regenerateSection('middag'),
      ).thenAnswer((_) async => dropped);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: MenuListSection(
            viewModel: vm,
            category: 'middag',
            recipes: const [],
          ),
        ),
      );
      await tester.tap(
        find.bySemanticsLabel(l10n.a11yMenuSectionRegenerate('Middag')),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      for (final text in [nothingMore, tookTwo]) {
        expect(find.text(text), text == notice ? findsOneWidget : findsNothing);
      }
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });
  }
}
