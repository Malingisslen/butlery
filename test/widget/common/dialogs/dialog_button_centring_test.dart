// A button name that wraps is centred on every dialog button.
// DestructiveConfirmationDialog's own case is in its test file.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

const _name = 'Byt och ta bort allt';

class _ActionDialog extends BaseActionDialog<bool> {
  const _ActionDialog();

  @override
  Widget buildContent(BuildContext context) => const SizedBox.shrink();

  @override
  Future<bool> performAction(BuildContext context) async => true;

  @override
  String dialogTitleText(BuildContext context) => 'Titel';

  @override
  String actionButtonLabel(BuildContext context) => _name;
}

Future<void> _expectCentred(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('sv'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: child)),
    ),
  );

  final paragraph = tester.renderObject<RenderParagraph>(find.text(_name));
  // Word by word: a box for the whole name includes the space a line breaks
  // at, which is not drawn.
  final lines = <double, Rect>{};
  for (final word in RegExp(r'\S+').allMatches(_name)) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: word.start, extentOffset: word.end),
    );
    for (final box in boxes) {
      final rect = box.toRect();
      lines.update(
        rect.top,
        (r) => r.expandToInclude(rect),
        ifAbsent: () => rect,
      );
    }
  }
  expect(lines.length, greaterThan(1));
  for (final line in lines.values) {
    expect(line.center.dx, closeTo(paragraph.size.width / 2, 1));
  }
}

void main() {
  testWidgets('DialogCancelButton', (tester) async {
    await _expectCentred(
      tester,
      const SizedBox(width: 200, child: DialogCancelButton(label: _name)),
    );
  });

  testWidgets("BaseActionDialog's action button", (tester) async {
    await _expectCentred(tester, const _ActionDialog());
  });

  testWidgets('ButleryDialogPrimary with an icon', (tester) async {
    await _expectCentred(
      tester,
      SizedBox(
        width: 240,
        child: ButleryDialogPrimary(
          label: _name,
          icon: ButleryIcons.shieldCheck,
          onPressed: () {},
        ),
      ),
    );
  });
}
