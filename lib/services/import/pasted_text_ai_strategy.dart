import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/import/fallbacks/llm_extraction_fallback.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/llm/pii_scrubber.dart';

/// Reads pasted text with AI. Only [ImportManager] uses it, for a field the
/// user pastes into, and only after the rules found few ingredients in the
/// same text, so it is never picked for an input on its own (BUT-2625).
class PastedTextAiStrategy implements ImportStrategy {
  PastedTextAiStrategy({
    required LlmEnhancementService? Function() llmEnhancement,
    required Future<AiNotRead?> Function() whyNoAi,
    Duration timeout = const Duration(seconds: 40),
  }) : _fallback = LlmExtractionFallback(llmEnhancement: llmEnhancement),
       _whyNoAi = whyNoAi,
       _timeout = timeout;

  final LlmExtractionFallback _fallback;

  /// Null when the user has consented to AI processing and has AI imports
  /// left, otherwise what is missing.
  final Future<AiNotRead?> Function() _whyNoAi;

  /// Shorter than the paste screen's own 60 seconds, so a slow AI answer
  /// leaves the user with the rules' result and not with a timeout error.
  final Duration _timeout;

  /// The server refuses shorter text, and three refusals in a row pause all
  /// AI calls.
  static const _minChars = 20;

  @override
  String get strategyName => 'Text Import AI';

  @override
  bool canHandle(String input) => false;

  @override
  bool validateInput(String input) => input.trim().isNotEmpty;

  @override
  String get inputExample => '';

  @override
  String get description => 'Reads pasted text with AI';

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    final text = input.trim();
    // Measured as it is sent: scrubbing can shorten it.
    final sent = scrubPayload({'text': text})['text'] as String;
    if (sent.trim().length < _minChars) {
      return ImportResult.failure('AI was not asked');
    }
    final refused = await _whyNoAi();
    if (refused != null) {
      return ImportResult.failure(
        'AI was not asked',
        metadata: refused.asMetadata,
      );
    }

    final outcome = await _fallback
        // What is pasted is often copied from under a post, where the steps
        // are only in the film.
        .tryExtraction(text, '', strategyName, stepsOptional: true)
        .timeout(
          _timeout,
          // The call may still be running and be paid for.
          onTimeout: () => const LlmFallbackOutcome(
            llmUse: {'usedLlm': true},
            notRead: AiNotRead.unavailable,
          ),
        );
    final read = outcome.result;
    final recipe = read?.recipe;
    if (read == null || recipe == null) {
      return ImportResult.failure(
        'AI found no recipe in the text',
        errorCode: ImportErrorCode.noRecipeContent,
        metadata: {...outcome.llmUse, ...?outcome.notRead?.asMetadata},
      );
    }
    return read.withRecipe(
      recipe.copyWith(
        // Pasted text has no page of its own to name as the source.
        sourceUrl: null,
        sourceArtefact: SourceArtefact(
          type: SourceArtefactType.textPaste,
          payload: input,
          fetchedAt: clock.now(),
        ),
      ),
    );
  }
}
