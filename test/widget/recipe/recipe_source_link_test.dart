// R-59: "Från {site}" beside the facts.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/recipe/recipe_source_link.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

const _source = 'https://www.ica.se/recept/pannkakor';

class _RecordingUrlLauncher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final List<String> launched = [];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return true;
  }
}

void main() {
  testWidgets('shows "Från {host}" as a control that opens the page', (
    tester,
  ) async {
    final original = UrlLauncherPlatform.instance;
    final launcher = _RecordingUrlLauncher();
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = original);
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: const Center(child: RecipeSourceLink(sourceUrl: _source)),
        ),
      );

      expect(find.text('Från ica.se'), findsOneWidget);
      final node = tester.getSemantics(find.byKey(RecipeSourceLink.linkKey));
      expect(node.label, contains('ica.se'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      await tester.tap(find.text('Från ica.se'));
      await tester.pump();

      expect(launcher.launched, [_source]);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a source that is not a URL is plain text, not tappable', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(sourceUrl: 'Mormors receptbok');
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) =>
              RecipeDetailSharedWidgets.buildSourceRow(context, recipe),
        ),
      ),
    );

    final text = find.text('Mormors receptbok');
    expect(text, findsOneWidget);
    expect(find.byType(RecipeSourceLink), findsNothing);
    expect(
      find.ancestor(of: text, matching: find.byType(ButleryTapTarget)),
      findsNothing,
    );
    expect(
      find.ancestor(of: text, matching: find.byType(GestureDetector)),
      findsNothing,
    );
  });
}
