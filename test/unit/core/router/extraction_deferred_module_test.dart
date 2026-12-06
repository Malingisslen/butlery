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
    expect(started.initialUrl, url);
    expect(started.autoStart, isTrue);

    final prefilled = build(const SmartImportRouteArgs(url, autoStart: false));
    expect(prefilled.autoStart, isFalse);
  });

  test('a plain String only prefills', () {
    final view = build('https://www.ica.se/recept/x/');

    expect(view.initialUrl, 'https://www.ica.se/recept/x/');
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

    test('no arguments give neither a part nor pages', () {
      final view = buildPhoto(null);

      expect(view.part, isNull);
      expect(view.initialImagePaths, isNull);
    });
  });
}
