import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/whats_new/whats_new_catalog.dart';
import 'package:butlery/services/whats_new/whats_new_service.dart';

WhatsNewItem _item(String name) =>
    WhatsNewItem(title: (_) => name, body: (_) => name);

WhatsNewRelease _release(String version, int count) => WhatsNewRelease(
  version: version,
  items: [for (var i = 0; i < count; i++) _item('$version-$i')],
);

Future<WhatsNewService> _service({
  required String current,
  String? stored,
  List<WhatsNewRelease> catalog = const [],
  bool onWeb = false,
}) async {
  SharedPreferences.setMockInitialValues({
    WhatsNewService.lastSeenKey: ?stored,
  });
  return WhatsNewService(
    prefs: await SharedPreferences.getInstance(),
    currentVersion: current,
    catalog: catalog,
    onWeb: onWeb,
  );
}

Future<String?> _storedVersion() async =>
    (await SharedPreferences.getInstance()).getString(
      WhatsNewService.lastSeenKey,
    );

void main() {
  test('first install shows nothing and records the current version', () async {
    final service = await _service(
      current: '1.4.0',
      catalog: [_release('1.4.0', 2)],
    );

    expect(await service.releasesToShow(), isEmpty);
    expect(await _storedVersion(), '1.4.0');
  });

  test('an update shows the new release and records the version', () async {
    final service = await _service(
      current: '1.4.0',
      stored: '1.3.0',
      catalog: [_release('1.3.0', 1), _release('1.4.0', 2)],
    );

    final result = await service.releasesToShow();

    expect(result.map((r) => r.version), ['1.4.0']);
    expect(result.single.items, hasLength(2));
    expect(await _storedVersion(), '1.4.0');
  });

  test(
    'skipped versions come newest first and are capped at 5 items',
    () async {
      final service = await _service(
        current: '1.4.0',
        stored: '1.0.0',
        catalog: [
          _release('1.2.0', 2),
          _release('1.4.0', 4),
          _release('1.3.0', 3),
        ],
      );

      final result = await service.releasesToShow();

      expect(result.map((r) => r.version), ['1.4.0', '1.3.0']);
      expect(result.expand((r) => r.items), hasLength(5));
      expect(result.last.items, hasLength(1));
    },
  );

  test('releases newer than the running version are not shown', () async {
    final service = await _service(
      current: '1.3.0',
      stored: '1.0.0',
      catalog: [_release('1.3.0', 1), _release('1.4.0', 1)],
    );

    expect((await service.releasesToShow()).map((r) => r.version), ['1.3.0']);
  });

  test('the same version shows nothing', () async {
    final service = await _service(
      current: '1.4.0',
      stored: '1.4.0',
      catalog: [_release('1.4.0', 2)],
    );

    expect(await service.releasesToShow(), isEmpty);
  });

  test('a downgrade shows nothing and records the lower version', () async {
    final service = await _service(
      current: '1.3.0',
      stored: '1.4.0',
      catalog: [_release('1.3.0', 2), _release('1.4.0', 2)],
    );

    expect(await service.releasesToShow(), isEmpty);
    expect(await _storedVersion(), '1.3.0');
  });

  test('an unknown version shows nothing and stores nothing', () async {
    final service = await _service(
      current: 'unknown',
      stored: '1.0.0',
      catalog: [_release('1.4.0', 2)],
    );

    expect(await service.releasesToShow(), isEmpty);
    expect(await _storedVersion(), '1.0.0');
  });

  test('versions compare numerically and ignore the build suffix', () async {
    final service = await _service(
      current: '1.10.0+7',
      stored: '1.9.0',
      catalog: [_release('1.10.0', 1)],
    );

    expect((await service.releasesToShow()).map((r) => r.version), ['1.10.0']);
  });

  test('latestReleaseUpTo picks the newest release not above the version', () {
    final catalog = [
      _release('1.2.0', 1),
      _release('1.4.0', 1),
      _release('1.3.0', 1),
    ];

    expect(
      WhatsNewService.latestReleaseUpTo(catalog, '1.3.5')?.version,
      '1.3.0',
    );
    expect(WhatsNewService.latestReleaseUpTo(catalog, '1.1.0'), isNull);
    expect(WhatsNewService.latestReleaseUpTo(catalog, 'unknown'), isNull);
  });

  test('the shipped catalog reaches someone updating from 0.9.0', () async {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final current = RegExp(
      r'^version: (\S+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1)!;
    final service = await _service(
      current: current,
      stored: '0.9.0',
      catalog: whatsNewReleases,
    );

    final shown = await service.releasesToShow();

    expect(shown, isNotEmpty);
  });

  test('the shipped catalog reaches someone updating from 0.10.0', () async {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final current = RegExp(
      r'^version: (\S+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1)!;
    final service = await _service(
      current: current,
      stored: '0.10.0',
      catalog: whatsNewReleases,
    );

    final shown = await service.releasesToShow();

    expect(shown.map((r) => r.version), ['0.12.0', '0.11.0']);
    expect(shown.first.items, hasLength(3));
    expect(shown.last.items, whatsNewReleases[1].items.take(2));
    expect(shown.expand((r) => r.items), hasLength(WhatsNewService.maxItems));
  });

  test('the previous release still has all five entries', () async {
    final service = await _service(
      current: '0.11.0+33',
      stored: '0.10.0',
      catalog: whatsNewReleases,
    );
    final shown = await service.releasesToShow();

    expect(shown.map((r) => r.version), ['0.11.0']);
    expect(shown.single.items, hasLength(5));
  });

  test('an update from 0.11 shows only the new entries once', () async {
    final version = RegExp(
      r'^version: (\S+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1)!;
    final service = await _service(
      current: version,
      stored: '0.11.0',
      catalog: whatsNewReleases,
    );

    final shown = await service.releasesToShow();

    expect(shown.single.version, '0.12.0');
    expect(shown.single.items, hasLength(3));
    expect(await service.releasesToShow(), isEmpty);
  });

  test('a version name with a suffix is read as its numbers', () async {
    final service = await _service(
      current: '1.4.0-staging',
      stored: '1.3.0',
      catalog: [_release('1.4.0', 1)],
    );

    expect((await service.releasesToShow()).map((r) => r.version), ['1.4.0']);
  });

  test(
    'the launch sheet on the web leaves out what only the app has',
    () async {
      final service = await _service(
        current: '1.4.0',
        stored: '1.3.0',
        onWeb: true,
        catalog: [
          WhatsNewRelease(
            version: '1.4.0',
            items: [
              WhatsNewItem(
                title: (_) => 'app',
                body: (_) => 'app',
                appOnly: true,
              ),
              _item('both'),
            ],
          ),
        ],
      );

      final shown = await service.releasesToShow();

      expect(shown.single.items.map((i) => i.appOnly), [false]);
    },
  );

  test('the web app is not told about what only the app has', () {
    final shown = WhatsNewService.forPlatform(whatsNewReleases, onWeb: true);

    expect(shown.expand((r) => r.items).where((i) => i.appOnly), isEmpty);
    expect(
      WhatsNewService.forPlatform(whatsNewReleases, onWeb: false),
      whatsNewReleases,
    );
  });
}
