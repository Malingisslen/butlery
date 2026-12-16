/// Scores shown kcal per portion against the blind hand-counted facit.
///
///   NUTRITION_BLIND_DIR=/path/to/blindfacit dart run tools/nutrition_blind_facit_eval.dart [open|sealed|all] [report.json]
///
/// The folder holds recipes.json and facit.json; both stay outside the repo
/// (copyright). `sealed` is the half kept for the final measurement only.
library;

import 'dart:io';

Future<void> main(List<String> args) async {
  final result = await Process.start(
    'flutter',
    [
      'test',
      'test/corpus/nutrition_blind_facit_test.dart',
      '-t',
      'corpus-tools',
    ],
    environment: {
      ...Platform.environment,
      'RUN_NUTRITION_BLIND': '1',
      'NUTRITION_BLIND_SCOPE': args.isNotEmpty ? args[0] : 'open',
      if (args.length > 1) 'NUTRITION_BLIND_REPORT': args[1],
    },
    runInShell: true,
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await result.exitCode);
}
