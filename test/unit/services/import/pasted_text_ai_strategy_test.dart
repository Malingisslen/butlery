/// BUT-2625: the AI read of pasted text the rules found no ingredients in.
library;

import 'dart:async';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/pasted_text_ai_strategy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _RecordingLlm extends Fake implements LlmEnhancementService {
  _RecordingLlm(this.answer, {this.available = true, this.off = false});
  final bool available;
  final bool off;
  final Future<ImportResultV2> Function() answer;
  final List<String> texts = [];

  @override
  Future<bool> isAvailable() async => available;

  @override
  bool get isSwitchedOff => off;

  @override
  Future<ImportResultV2> extractFromPageText(
    String pageText,
    String url, {
    int currentTier = 3,
  }) {
    texts.add(pageText);
    return answer();
  }
}

const _paste = '  Räksallad som mormor gjorde den, med dill och majonnäs\n';

Future<ImportResultV2> _found() async => ImportSuccess(
  recipe: RecipeFactory.build(
    id: 'ai',
    title: 'Räksallad',
    ingredients: ['200 g räkor'],
  ).copyWith(sourceUrl: 'Mormor'),
  confidence: 0.8,
  pipeline: 'website',
  tier: 4,
  method: 'llm-extraction',
  usedLlm: true,
  requiresReview: true,
  metadata: const {'llmCost': 0.001},
);

void main() {
  PastedTextAiStrategy strategy(
    _RecordingLlm llm, {
    AiNotRead? whyNoAi,
    Duration timeout = const Duration(seconds: 40),
  }) => PastedTextAiStrategy(
    llmEnhancement: () => llm,
    whyNoAi: () async => whyNoAi,
    timeout: timeout,
  );

  test('the recipe is marked for review and keeps the raw paste', () async {
    final llm = _RecordingLlm(_found);

    final r = await strategy(llm).import(_paste);

    expect(llm.texts, [_paste.trim()]);
    expect(r.recipe?.title, 'Räksallad');
    expect(r.recipe?.core.sourceArtefact?.type, SourceArtefactType.textPaste);
    expect(r.recipe?.core.sourceArtefact?.payload, _paste);
    expect(r.recipe?.sourceUrl, isNull);
    expect(r.metadata?['requiresReview'], isTrue);
    expect(r.metadata?['usedLlm'], isTrue);
    expect(r.metadata?['llmCost'], 0.001);
    expect(r.warnings, isNotEmpty);
  });

  test('nothing is sent without permission', () async {
    final llm = _RecordingLlm(_found);

    final r = await strategy(
      llm,
      whyNoAi: AiNotRead.consentMissing,
    ).import(_paste);

    expect(llm.texts, isEmpty);
    expect(r.isSuccess, isFalse);
    expect(r.metadata?['usedLlm'], isNull);
    expect(AiNotRead.of(r.metadata), AiNotRead.consentMissing);
  });

  test('text the server would refuse as too short is not sent, counted after '
      'personal details are scrubbed', () async {
    final llm = _RecordingLlm(_found);

    await strategy(llm).import('kort text');
    await strategy(llm).import('mejl anna.andersson@exempel.se');

    expect(llm.texts, isEmpty);
  });

  test('a paid call that found nothing carries its cost', () async {
    final llm = _RecordingLlm(
      () async => const ImportFailure(
        message: 'nej',
        errorCode: ImportErrorCode.parsingFailed,
        llmCost: 0.0012,
      ),
    );

    final r = await strategy(llm).import(_paste);

    expect(r.isSuccess, isFalse);
    expect(r.metadata, {'usedLlm': true, 'llmCost': 0.0012});
  });

  test('a slow answer is given up on and counts as asked', () async {
    final llm = _RecordingLlm(() => Completer<ImportResultV2>().future);

    final r = await strategy(
      llm,
      timeout: const Duration(milliseconds: 1),
    ).import(_paste);

    expect(r.isSuccess, isFalse);
    expect(r.metadata?['usedLlm'], isTrue);
    expect(AiNotRead.of(r.metadata), AiNotRead.unavailable);
  });

  test('a switched-off AI is not called a used-up quota', () async {
    for (final (switchedOff, reason) in [
      (true, AiNotRead.unavailable),
      (false, AiNotRead.quotaUsed),
    ]) {
      final llm = _RecordingLlm(_found, available: false, off: switchedOff);

      final r = await strategy(llm).import(_paste);

      expect(AiNotRead.of(r.metadata), reason);
      expect(llm.texts, isEmpty);
    }
  });

  test('it is never picked for an input on its own', () {
    expect(strategy(_RecordingLlm(_found)).canHandle(_paste), isFalse);
  });
}
