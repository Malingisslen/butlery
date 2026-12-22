/// Reads a recipe from the text under a TikTok video, which comes from the
/// video's public page ([TikTokVideoPage]).
library;

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/pipelines/captioned_post.dart';
import 'package:butlery/services/import/pipelines/post_caption_pipeline.dart';
import 'package:butlery/services/import/pipelines/tiktok_video_page.dart';

class TikTokPipeline extends PostCaptionPipeline {
  /// [enabled] off, no page is fetched and the user is asked for a screenshot.
  TikTokPipeline({
    required super.llmService,
    required HttpContentFetcher pages,
    required Future<ImportResult> Function(String url) super.importPage,
    super.rules,
    bool Function() enabled = _always,
  }) : _pages = pages,
       _enabled = enabled;

  final HttpContentFetcher _pages;
  final bool Function() _enabled;

  static bool _always() => true;

  @override
  String get strategyName => 'tiktok';

  @override
  String get platformName => 'TikTok';

  @override
  SourceArtefactType get artefactType => SourceArtefactType.tiktokCaption;

  @override
  String get addressKey => 'videoUrl';

  @override
  String get description =>
      'Importera recept från TikTok-videor genom att analysera beskrivningen';

  @override
  String get inputExample => 'https://www.tiktok.com/@user/video/123456789';

  @override
  ({String unread, String noRecipe, String notFound, String quota})
  get messages => (
    unread: AppLocale.current.tiktokCouldNotFetchDescription,
    noRecipe: AppLocale.current.tiktokNoRecipeInDescription,
    notFound: AppLocale.current.tiktokCouldNotExtractRecipe,
    quota: AppLocale.current.tiktokAiQuotaExhausted,
  );

  @override
  Uri? addressOf(String input) => TikTokVideoPage.addressOf(input);

  @override
  Future<CaptionedPost?> fetchPost(Uri address) async {
    if (!_enabled()) return null;
    try {
      final html = await _pages.fetchHtmlWithTimeout('$address');
      return html == null ? null : TikTokVideoPage.read(html);
    } on HttpFetchException {
      AppLogger.warning('TikTok: The page is too large');
      return null;
    }
  }

  @override
  CaptionForAi? forAi(String caption) {
    final parsed = _parseEmojiIngredients(caption);
    if (parsed == null || parsed.ingredients.length < 3) return null;
    return (
      text: _formatEmojiParsedForLlm(parsed, caption),
      lines: parsed.ingredients.length,
    );
  }

  /// Swedish cooking-related emojis for ingredient detection.
  static const _cookingEmojis = [
    // Ingredients
    '\u{1F95A}', // egg
    '\u{1F95B}', // milk
    '\u{1F9C8}', // butter
    '\u{1F9C0}', // cheese
    '\u{1F35E}', // bread
    '\u{1FAD3}', // flatbread
    '\u{1F956}', // baguette
    '\u{1F950}', // croissant
    '\u{1F95E}', // pancakes
    '\u{1F953}', // bacon
    '\u{1F969}', // meat
    '\u{1F357}', // chicken leg
    '\u{1F41F}', // fish
    '\u{1F990}', // shrimp
    '\u{1F980}', // crab
    '\u{1F99E}', // lobster
    '\u{1F955}', // carrot
    '\u{1F966}', // broccoli
    '\u{1F952}', // cucumber
    '\u{1F345}', // tomato
    '\u{1FAD2}', // olive
    '\u{1F9C5}', // onion
    '\u{1F9C4}', // garlic
    '\u{1F954}', // potato
    '\u{1F360}', // sweet potato
    '\u{1F33D}', // corn
    '\u{1FAD1}', // bell pepper
    '\u{1F336}', // hot pepper
    '\u{1F344}', // mushroom
    '\u{1F951}', // avocado
    '\u{1F34B}', // lemon
    '\u{1F34A}', // orange
    '\u{1F34E}', // apple
    '\u{1F353}', // strawberry
    '\u{1FAD0}', // blueberries
    '\u{1F347}', // grapes
    '\u{1F34C}', // banana
    '\u{1F965}', // coconut
    '\u{1F95C}', // peanuts
    '\u{1F330}', // chestnut
    '\u{1F36B}', // chocolate
    '\u{1F36F}', // honey
    '\u{1F9C2}', // salt
    // Cooking tools/actions
    '\u{1F373}', // cooking/frying pan
    '\u{1F372}', // pot of food
    '\u{1F958}', // pan with food
    '\u{1F37D}', // plate with cutlery
    '\u{2728}', // sparkles (often used for presentation)
  ];

  /// Parse emoji-formatted ingredients from TikTok caption.
  _EmojiParsedRecipe? _parseEmojiIngredients(String caption) {
    final ingredients = <String>[];
    final instructions = <String>[];

    // Split by newlines and look for emoji patterns
    final lines = caption.split(RegExp(r'[\n\r]'));

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      // Check if line starts with a cooking emoji
      final hasEmoji = _cookingEmojis.any((emoji) => trimmed.contains(emoji));

      if (hasEmoji) {
        // Extract the text after the emoji
        String ingredient = trimmed;

        // Remove the emoji and clean up
        for (final emoji in _cookingEmojis) {
          ingredient = ingredient.replaceAll(emoji, '').trim();
        }

        // Check if it looks like a measurement
        if (_looksLikeMeasurement(ingredient)) {
          ingredients.add(ingredient);
        } else if (ingredient.length > 20) {
          // Longer text is likely an instruction
          instructions.add(ingredient);
        }
      }
    }

    if (ingredients.isEmpty && instructions.isEmpty) {
      return null;
    }

    return _EmojiParsedRecipe(
      ingredients: ingredients,
      instructions: instructions,
    );
  }

  /// Check if text looks like a measurement.
  bool _looksLikeMeasurement(String text) {
    final patterns = [
      RegExp(r'\d+\s*(dl|cl|ml|l|msk|tsk|krm|g|kg|st)\b', caseSensitive: false),
      RegExp(r'^\d+[\s,.]'),
      RegExp(r'(ca|cirka|ungefär)\s*\d+', caseSensitive: false),
    ];

    return patterns.any((p) => p.hasMatch(text));
  }

  /// Format emoji-parsed content for LLM processing.
  String _formatEmojiParsedForLlm(_EmojiParsedRecipe parsed, String original) {
    final buffer = StringBuffer();

    buffer.writeln(AppLocale.current.tiktokOriginalText);
    buffer.writeln(original);
    buffer.writeln();

    if (parsed.ingredients.isNotEmpty) {
      buffer.writeln(AppLocale.current.tiktokIdentifiedIngredients);
      for (final ing in parsed.ingredients) {
        buffer.writeln('- $ing');
      }
      buffer.writeln();
    }

    if (parsed.instructions.isNotEmpty) {
      buffer.writeln('Möjliga instruktioner:');
      for (final inst in parsed.instructions) {
        buffer.writeln('- $inst');
      }
    }

    return buffer.toString();
  }

  @override
  String? titleOf(String caption) {
    // Look for common title patterns
    final patterns = [
      RegExp(r'^([^!?.]+[!?.])', multiLine: true), // First sentence
      RegExp(
        r'#([A-Za-zÅÄÖåäö]+recept)',
        caseSensitive: false,
      ), // Recipe hashtag
      RegExp(r'recept på\s+([^!?.]+)', caseSensitive: false), // "recept på X"
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(caption);
      if (match != null) {
        String title = match.group(1) ?? match.group(0) ?? '';
        // Clean up
        title = title
            .replaceAll(RegExp(r'#\w+'), '')
            .replaceAll(RegExp(r'@\w+'), '')
            .trim();
        if (title.length >= 5 && title.length <= 100) {
          return title;
        }
      }
    }

    // Fallback: first 50 chars
    if (caption.length > 10) {
      return '${caption.substring(0, caption.length > 50 ? 50 : caption.length)}...';
    }

    return null;
  }
}

/// Parsed recipe from emoji-formatted content.
class _EmojiParsedRecipe {
  final List<String> ingredients;
  final List<String> instructions;

  _EmojiParsedRecipe({
    required this.ingredients,
    required this.instructions,
  });
}
