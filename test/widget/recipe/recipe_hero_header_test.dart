// R-55 / R-58: the recipe page's head.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/recipe/recipe_hero_header.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

const _short = 'Pannkakor';
const _long = 'Krämig svamppasta med timjan, citron och riven parmesanost';

void main() {
  late ColorScheme cs;
  late double height;

  Future<void> pump(
    WidgetTester tester, {
    String title = _short,
    Widget? photo,
    Widget? camera,
    double textScale = 1,
    Size size = const Size(320, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Builder(
              builder: (context) {
                cs = Theme.of(context).colorScheme;
                height = recipeHeroHeight(
                  context,
                  title: title,
                  category: 'Middag',
                  hasCamera: camera != null,
                  hasPhoto: photo != null,
                );
                return Scaffold(
                  body: CustomScrollView(
                    slivers: [
                      SliverAppBar(
                        expandedHeight: height,
                        pinned: true,
                        title: RecipeCollapsedTitle(title: title),
                        flexibleSpace: RecipeHeroHeader(
                          title: title,
                          category: 'Middag',
                          photo: photo,
                          camera: camera,
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 3000)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder onHead(String text) => find.descendant(
    of: find.byType(RecipeHeroHeader),
    matching: find.text(text),
  );

  testWidgets('on a tablet only a photo makes the head a share of the screen', (
    tester,
  ) async {
    const tablet = Size(1000, 2000);
    await pump(tester, size: tablet);
    expect(height, 200);

    await pump(
      tester,
      size: tablet,
      photo: const ColoredBox(color: Colors.grey),
    );
    expect(height, 600);

    await pump(tester, photo: const ColoredBox(color: Colors.grey));
    expect(height, 200);
  });

  testWidgets('without a photo the category and title stand in paper on the '
      'dark area', (tester) async {
    await pump(tester);

    expect(
      tester.widget<ColoredBox>(find.byKey(RecipeHeroHeader.areaKey)).color,
      cs.primary,
    );
    expect(tester.widget<Text>(onHead(_short)).style?.color, cs.onPrimary);
    expect(onHead('MIDDAG'), findsOneWidget);
    final area = tester.getRect(find.byKey(RecipeHeroHeader.areaKey));
    expect(area.contains(tester.getCenter(onHead(_short))), isTrue);
  });

  testWidgets('with a photo the title stands on the photo and there is no '
      'dark area', (tester) async {
    const photoKey = ValueKey('photo');
    await pump(
      tester,
      photo: const ColoredBox(key: photoKey, color: Color(0xFFFFFFFF)),
    );

    expect(find.byKey(RecipeHeroHeader.areaKey), findsNothing);
    final photo = tester.getRect(find.byKey(photoKey));
    expect(photo.contains(tester.getCenter(onHead(_short))), isTrue);
    expect(tester.widget<Text>(onHead(_short)).style?.color, cs.onPrimary);
  });

  testWidgets('at 200 % text on 320 dp the head grows, and the whole title '
      'stays between the bar and its foot, clear of the camera', (
    tester,
  ) async {
    const cameraKey = ValueKey('camera');
    const camera = SizedBox(key: cameraKey, width: 48, height: 48);
    await pump(tester, title: _long, camera: camera);
    final normal = height;

    await pump(tester, title: _long, camera: camera, textScale: 2);

    expect(height, greaterThan(normal));
    expect(tester.takeException(), isNull);
    final area = tester.getRect(find.byKey(RecipeHeroHeader.areaKey));
    final title = tester.getRect(onHead(_long));
    final category = tester.getRect(onHead('MIDDAG'));
    expect(category.top, greaterThanOrEqualTo(area.top + kToolbarHeight));
    expect(title.bottom, lessThanOrEqualTo(area.bottom));
    expect(
      title.right,
      lessThanOrEqualTo(tester.getRect(find.byKey(cameraKey)).left),
    );
  });

  testWidgets('the title moves to the bar once the head has scrolled away', (
    tester,
  ) async {
    await pump(tester);
    final inBar = find.descendant(
      of: find.byType(RecipeCollapsedTitle),
      matching: find.text(_short),
    );
    expect(inBar, findsNothing);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(inBar, findsOneWidget);
  });
}
