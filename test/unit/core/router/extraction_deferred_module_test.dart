/// BUT-2241: the route arguments decide whether Smart import starts by itself.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/modules/extraction_deferred_module.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/views/photo_import_view.dart';
import 'package:butlery/views/smart_import_view.dart';

void main() {
  late ExtractionDeferredModule module;

  setUp(() async {
    module = ExtractionDeferredModule();
    await module.load();
  });

  SmartImportView build(Object? arguments) =>
      module.buildRoute(
            Routes.smartImport,
            RouteSettings(name: Routes.smartImport, arguments: arguments),
          )
          as SmartImportView;

  test('SmartImportRouteArgs reach the view with their autoStart', () {
    const url = 'https://www.ica.se/recept/x/';

    final started = build(const SmartImportRouteArgs(url));
    expect(started.initialText, url);
    expect(started.autoStart, isTrue);

    final prefilled = build(const SmartImportRouteArgs(url, autoStart: false));
    expect(prefilled.autoStart, isFalse);
  });

  test('what a shared text and a photo carry reaches the view', () {
    final view = build(
      const SmartImportRouteArgs(
        '2 dl mjölk',
        sourceUrl: 'https://youtu.be/dQw4w9WgXcQ',
        ocrConfidence: 0.7,
        continuesImport: true,
      ),
    );

    expect(view.sourceUrl, 'https://youtu.be/dQw4w9WgXcQ');
    expect(view.ocrConfidence, 0.7);
    expect(view.continuesImport, isTrue);
  });

  test('a plain String only prefills', () {
    final view = build('https://www.ica.se/recept/x/');

    expect(view.initialText, 'https://www.ica.se/recept/x/');
    expect(view.autoStart, isFalse);
  });

  group('photo import route', () {
    PhotoImportView buildPhoto(Object? arguments) =>
        module.buildRoute(
              Routes.photoImport,
              RouteSettings(name: Routes.photoImport, arguments: arguments),
            )
            as PhotoImportView;

    test(
      'PhotoPartRouteArgs reach the view as the part, the same instance',
      () {
        const args = PhotoPartRouteArgs(
          name: 'Vaniljkräm',
          dish: 'Prinsesstårta',
        );

        final view = buildPhoto(args);

        expect(view.part, same(args));
        expect(view.initialImagePaths, isNull);
      },
    );

    test('shared photo paths seed the pages and are no part', () {
      final view = buildPhoto(<String>['/tmp/a.jpg']);

      expect(view.part, isNull);
      expect(view.initialImagePaths, ['/tmp/a.jpg']);
    });

    test('the step after a link import continues that import', () {
      final view = buildPhoto(const PhotoContinuesImportRouteArgs());

      expect(view.continuesImport, isTrue);
      expect(view.sourceUrl, isNull);
      expect(view.part, isNull);
      expect(view.initialImagePaths, isNull);
    });

    test('a screenshot of a video knows which video', () {
      const video = 'https://youtu.be/dQw4w9WgXcQ';
      final view = buildPhoto(
        const PhotoContinuesImportRouteArgs(sourceUrl: video),
      );

      expect(view.continuesImport, isTrue);
      expect(view.sourceUrl, video);
    });

    test('no arguments give neither a part nor pages', () {
      final view = buildPhoto(null);
      expect(view.continuesImport, isFalse);

      expect(view.part, isNull);
      expect(view.initialImagePaths, isNull);
    });
  });
}
