import 'package:butlery/models/tagging/tag_result.dart';

/// Outcome of a single phase invocation. Used by the runner's structured
/// log emit and (in tests) to assert which phases timed out.
class TaggingPhaseOutcome {
  final String phaseName;
  final int phaseIndex;
  final int elapsedMs;
  final int budgetMs;

  /// One of: `'ok'`, `'timeout'`, `'error'`.
  final String result;

  /// Class name of the thrown error (only set when [result] == `'error'`).
  final String? errorClass;

  const TaggingPhaseOutcome({
    required this.phaseName,
    required this.phaseIndex,
    required this.elapsedMs,
    required this.budgetMs,
    required this.result,
    this.errorClass,
  });

  Map<String, Object?> toLogMap() => {
    'phase_index': phaseIndex,
    'phase_name': phaseName,
    'elapsed_ms': elapsedMs,
    'budget_ms': budgetMs,
    'result': result,
    if (errorClass != null) 'error_class': errorClass,
  };
}

/// Result bundle returned by [TaggingPipelineRunner.run].
///
/// Exposes both the final [TagResult] (what callers consume) and the
/// per-phase [outcomes] list (what tests assert on, what observability
/// can scrape later). Outcomes are emitted to AppLogger in real time;
/// the list is a captured trace for the same events.
class TaggingPipelineResult {
  final TagResult tagResult;
  final List<TaggingPhaseOutcome> outcomes;

  const TaggingPipelineResult({
    required this.tagResult,
    required this.outcomes,
  });
}
