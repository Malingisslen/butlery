/// `tools/ci_fetch_sqlite3.sh` puts the SQLite binary where the sqlite3 build
/// hook looks for it. A package upgrade that moves that place would leave CI
/// downloading without retries again, and nothing else would say so.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String package;

  setUpAll(() {
    final config = File('.dart_tool/package_config.json');
    final packages =
        (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
    final root =
        packages.cast<Map>().firstWhere(
              (p) => p['name'] == 'sqlite3',
            )['rootUri']
            as String;
    package = config.absolute.uri.resolve('$root/').toFilePath();
  });

  String source(String path) => File('$package$path').readAsStringSync();

  test('the hook still stores downloads where the script writes them', () {
    expect(
      source('lib/src/hook/assets.dart'),
      contains(r"'download-${contentSha256Hash.substring(0, 8)}'"),
    );
    expect(
      source('lib/src/hook/compile/description.dart'),
      allOf(
        contains('input.outputDirectoryShared.resolve(library.dirname)'),
        contains(r'releases/download/$RELEASE_TAG/$FILENAME'),
        // The stored file name the script writes.
        contains('libraryFileName('),
        contains('library.type.basename'),
      ),
      reason: 'update tools/ci_fetch_sqlite3.sh to match the package',
    );
    expect(
      source('lib/src/hook/asset_hashes.dart'),
      contains("releaseTag = 'sqlite3-"),
    );
    // The script fetches the sqlite3mc build only.
    expect(
      File('pubspec.yaml').readAsStringSync(),
      matches(RegExp(r'sqlite3:\s*\n\s*source: sqlite3mc')),
    );
  });

  test('the script finds a checksum for every binary CI asks for', () async {
    final result = await Process.run('bash', [
      'tools/ci_fetch_sqlite3.sh',
      '--print',
      'host',
      'android',
      'ios',
    ]);

    expect(result.exitCode, 0);
    expect(result.stderr, isEmpty);
    expect(
      const LineSplitter().convert(result.stdout as String),
      allOf(
        hasLength(5),
        everyElement(
          matches(
            r'^\.dart_tool/hooks_runner/shared/sqlite3/build/'
            r'download-[0-9a-f]{8}/(lib)?sqlite3mc\.(so|dylib|dll)$',
          ),
        ),
      ),
    );
  }, testOn: '!windows');
}
