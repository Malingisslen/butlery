/// How much of each verified corpus recipe the nutrition calculator counts.
///
///   BUTLERY_CORPUS_DIR=/path/to/corpus dart run tools/corpus_nutrition_eval.dart [report.json]
///
/// Free: no AI, no network. The corpus stays outside the repo (copyright), so
/// this cannot run in CI; the line-level facit in
/// `test/fixtures/nutrition_line_facit.dart` is the CI guard.
library;

import 'dart:io';

Future<void> main(List<String> args) async {
  final result = await Process.start(
    'flutter',
    [
      'test',
      'test/corpus/corpus_nutrition_eval_test.dart',
      '-t',
      'corpus-tools',
    ],
    environment: {
      ...Platform.environment,
      'RUN_CORPUS_NUTRITION': '1',
      if (args.isNotEmpty) 'NUTRITION_EVAL_REPORT': args.first,
    },
    runInShell: true,
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await result.exitCode);
}
