/// BUT-2609: a YouTube link is read from the text under the video, in the
/// order rules, linked recipe page, AI, screenshot, and nothing of that text
/// is kept. The descriptions are invented.
library;

import 'dart:convert';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/youtube_video_repository.dart';
import 'package:butlery/services/guest/guest_import_session.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/import/youtube/youtube_import_strategy.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../test_support/base_unit_test.dart';

const _id = 'dQw4w9WgXcQ';
const _watch = 'https://www.youtube.com/watch?v=$_id';
const _page = 'https://testkocken.example.com/kramig-pasta';

const _whole = '''
Välkommen till min kanal, hemligt ord zebra!

Ingredienser:
300 g pasta
2 dl grädde
1 vitlöksklyfta

Gör så här:
Koka pastan enligt paketet.
Fräs vitlöken och häll i grädden, låt puttra.

Följ mig för mer!
#pasta #middag''';

const _loose =
    'Zebra! Idag blir det pasta med lite grädde och vitlök, koka och rör '
    'ihop alltsammans i pannan.';

class _Videos implements YouTubeVideoRepository {
  YouTubeVideoText answer = const YouTubeVideoText(
    status: YouTubeVideoStatus.ok,
    title: 'Krämig pasta #pasta #middag',
    description: _whole,
  );
  final asked = <(String, String?)>[];

  @override
  Future<YouTubeVideoText> fetchVideoText(
    String videoId, {
    String? guestImportId,
  }) async {
    asked.add((videoId, guestImportId));
    return answer;
  }
}

class _Llm extends Fake implements LlmEnhancementService {
  final asked = <(String, String)>[];
  ImportResultV2? answer;
  Object? error;

  @override
  Future<ImportResultV2> extractFromPostText(
    String pageText,
    String url,
  ) async {
    asked.add((pageText, url));
    if (error case final e?) throw e;
    return answer!;
  }
}

Recipe _recipe({
  List<String> ingredients = const ['300 g pasta', '2 dl grädde'],
  List<String> steps = const ['Koka.'],
}) => Recipe.personal(
  title: 'Zebra-titel',
  description: 'zebra',
  mealType: 'Middag',
  ingredients: ingredients,
  instructions: steps,
);

ImportSuccess _aiFound(Recipe recipe) => ImportSuccess(
  recipe: recipe,
  confidence: 0.8,
  pipeline: 'website',
  tier: 4,
  method: 'llm-extraction',
  usedLlm: true,
  metadata: const {'llmCost': 0.002},
);

void main() {
  late _Videos videos;
  late _Llm llm;
  late List<String> pages;
  late Future<ImportResult> Function(String) page;
  late ParsedRecipeCache cache;
  GuestImportSession? guest;
  var online = true;

  setUpAll(BaseUnitTest.setupUnit);
  tearDownAll(BaseUnitTest.teardownUnit);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    videos = _Videos();
    llm = _Llm()..answer = _aiFound(_recipe());
    pages = [];
    page = (_) async => ImportResult.failure('no recipe');
    cache = ParsedRecipeCache();
    guest = null;
    online = true;
  });

  YouTubeImportStrategy strategy() => YouTubeImportStrategy(
    videos: videos,
    llmService: llm,
    importPage: (url) {
      pages.add(url);
      return page(url);
    },
    rules: CaptionRulesReader(
      text: TextImportStrategy(parsedRecipeCache: () => cache),
    ),
    guestSession: () => guest,
    hasNetwork: () async => online,
  );

  void describe(String description, {String title = 'Krämig pasta'}) =>
      videos.answer = YouTubeVideoText(
        status: YouTubeVideoStatus.ok,
        title: title,
        description: description,
      );

  Matcher holdsNothingOfTheText() => isNot(
    anyOf(contains('ebra'), contains('Följ mig'), contains('#pasta')),
  );

  /// Everything of [recipe] that is written anywhere.
  String stored(Recipe recipe) =>
      jsonEncode(recipe.toJson(), toEncodable: (o) => '$o') +
      (recipe.sourceText ?? '');

  group('order', () {
    test('rules first: no page and no AI is asked', () async {
      final result = await strategy().importV2('https://youtu.be/$_id?si=x');

      final found = result as ImportSuccess;
      expect(videos.asked, [(_id, null)]);
      expect(found.recipe.ingredients, hasLength(3));
      expect(found.recipe.instructions, isNotEmpty);
      expect(found.usedLlm, isFalse);
      expect(pages, isEmpty);
      expect(llm.asked, isEmpty);
    });

    test(
      'then the recipe page the text links to, which becomes the source',
      () async {
        describe('Hela receptet: $_page\n\n$_loose');
        page = (url) async => ImportResult.success(
          _recipe().copyWith(title: 'Från sidan', sourceUrl: url),
        );

        final found = await strategy().importV2(_watch) as ImportSuccess;

        expect(pages, [_page]);
        expect(found.recipe.title, 'Från sidan');
        expect(found.recipe.sourceUrl, _page);
        expect(llm.asked, isEmpty);
      },
    );

    test('a text with two ingredients and a step does not pass for the whole '
        'recipe it links to', () async {
      describe('Full recipe: $_page\n\n$_whole');
      page = (url) async => ImportResult.success(_recipe());

      await strategy().importV2(_watch);
      expect(pages, [_page]);

      page = (_) async => throw StateError('nere');
      final result = await strategy().importV2(_watch);
      expect(result, isA<ImportNeedsScreenshot>());
      expect(llm.asked, isEmpty, reason: 'the AI would present half of it');
    });

    test('a whole list of ingredients is read when the page it links to '
        'cannot be', () async {
      describe(
        'Till receptet: $_page\n\nIngredienser (ca 8 bitar)\nsmör till formen\n'
        '100 g smör\n2 st ägg\n2 1/2 dl socker\n3 msk kakao',
      );
      page = (_) async => throw StateError('nere');

      final found = await strategy().importV2(_watch) as ImportSuccess;

      expect(pages, [_page]);
      expect(found.method, 'description-rules');
      expect(llm.asked, isEmpty);
    });

    test('at most one link is tried', () async {
      describe('Recept: $_page\nRecept: $_page-2\n$_loose');
      await strategy().importV2(_watch);
      expect(pages, [_page]);
    });

    test('then one AI call, as page text with the video\'s address', () async {
      describe('$_loose\nFölj mig för mer!\n#pasta');

      final found = await strategy().importV2(_watch) as ImportSuccess;

      expect(llm.asked, hasLength(1));
      final (text, url) = llm.asked.single;
      expect(url, _watch);
      expect(text, startsWith('Krämig pasta\n\n'));
      expect(text, isNot(contains('Följ mig')));
      expect(found.usedLlm, isTrue);
      expect(found.toLegacyResult().metadata?['usedLlm'], isTrue);
      expect(found.toLegacyResult().metadata?['llmCost'], 0.002);
    });

    test(
      'last a screenshot: AI off, refused, failing or finding half',
      () async {
        describe(_loose);
        Future<ImportNeedsScreenshot> asked({bool skipLlm = false}) async =>
            await strategy().importV2(
                  _watch,
                  options: {'skipLlm': skipLlm},
                )
                as ImportNeedsScreenshot;

        expect((await asked(skipLlm: true)).url, _watch);
        expect(llm.asked, isEmpty);

        // What the service answers when the user has not consented.
        llm.answer = ImportFailure(
          message: 'inget samtycke',
          errorCode: ImportErrorCode.parsingFailed,
        );
        expect((await asked()).usedLlm, isFalse);

        llm.answer = _aiFound(_recipe(ingredients: const ['300 g pasta']));
        final half = await asked();
        expect(half.usedLlm, isTrue, reason: 'the call was paid for');
        expect(half.thumbnailUrl, isNull);
        expect('${half.toLegacyResult().metadata}', holdsNothingOfTheText());

        llm.error = StateError('ner');
        await asked();
      },
    );

    test('an AI answer with ingredients and no steps is a recipe', () async {
      describe(_loose);
      llm.answer = _aiFound(_recipe(steps: const []));
      final found = await strategy().importV2(_watch) as ImportSuccess;
      expect(found.recipe.ingredients, hasLength(2));
      expect(found.recipe.instructions, isEmpty);
      expect(found.method, 'description-llm');
    });

    test('a text AI did not read says why', () async {
      videos.answer = const YouTubeVideoText(
        status: YouTubeVideoStatus.ok,
        title: 'Pasta',
        description: _loose,
      );
      llm.answer = const ImportFailure(
        message: 'nej',
        errorCode: ImportErrorCode.parsingFailed,
        aiNotRead: AiNotRead.consentMissing,
      );
      final refused = await strategy().import(_watch);
      expect(AiNotRead.of(refused.metadata), AiNotRead.consentMissing);

      llm.error = StateError('zebra');
      final failed = await strategy().import(_watch);
      expect(AiNotRead.of(failed.metadata), AiNotRead.unavailable);

      llm
        ..error = null
        ..answer = _aiFound(_recipe(ingredients: const [], steps: const []));
      final read = await strategy().import(_watch);
      expect(AiNotRead.of(read.metadata), isNull);
    });

    test('an empty description goes straight to the screenshot', () async {
      describe('  \n ');
      expect(await strategy().importV2(_watch), isA<ImportNeedsScreenshot>());
      expect(llm.asked, isEmpty);
    });
  });

  group('nothing of the text is kept', () {
    test('by a rules read: only the link, no description, no picture and no '
        'correction snapshot', () async {
      final result = await strategy().import(_watch);
      final recipe = result.recipe!;

      expect(recipe.title, 'Krämig pasta');
      expect(recipe.description, isEmpty);
      expect(recipe.imageUrls, isEmpty);
      expect(recipe.sourceUrl, _watch);
      expect(recipe.core.sourceArtefact?.type, SourceArtefactType.url);
      expect(recipe.core.sourceArtefact?.payload, _watch);
      expect(cache.contains(recipe.id), isFalse);
      expect(stored(recipe), holdsNothingOfTheText());
      expect('${result.metadata}', holdsNothingOfTheText());
      expect(result.metadata, isNot(contains('pageText')));
    });

    test('by an AI read', () async {
      describe(_loose);
      final result = await strategy().import(_watch);
      final recipe = result.recipe!;

      expect(recipe.title, 'Krämig pasta');
      expect(recipe.core.sourceArtefact?.type, SourceArtefactType.url);
      expect(cache.contains(recipe.id), isFalse);
      expect(stored(recipe), holdsNothingOfTheText());
      expect('${result.metadata}', holdsNothingOfTheText());
    });
  });

  // Malin 2026-12-22: only the recipe's own rows count (BUT-2609).
  group('what the text says is in the food adds no row', () {
    const said = 'Innehåller jordnötter. Kan inte garanteras nötfri.';
    const own = ['300 g pasta', '2 dl grädde'];

    test('to a recipe the rules read', () async {
      final before = await strategy().importV2(_watch) as ImportSuccess;
      describe('$said\n\n$_whole\n\n$said');
      final found = await strategy().importV2(_watch) as ImportSuccess;
      expect(found.method, 'description-rules');
      expect(found.recipe.ingredients, before.recipe.ingredients);
    });

    test('to the page the text links to', () async {
      describe('Hela receptet: $_page\n$said\n$_loose');
      page = (url) async => ImportResult.success(_recipe());
      final found = await strategy().importV2(_watch) as ImportSuccess;
      expect(found.method, 'description-link');
      expect(found.recipe.ingredients, own);
    });

    test('to a recipe the AI read', () async {
      describe('$_loose\n$said');
      final found = await strategy().importV2(_watch) as ImportSuccess;
      expect(found.method, 'description-llm');
      expect(found.recipe.ingredients, own);
    });
  });

  test('what sells the video is no part of the title', () {
    for (final (video, title) in [
      (
        'Perfekta Pannkakor Varje gång! | Det enda Recept du behöver!',
        'Perfekta Pannkakor Varje gång!',
      ),
      ('Chokladbollar - recept på hur de blir bra', 'Chokladbollar'),
      ('Linssoppa – Recept', 'Linssoppa'),
      ('Julbak | Lussekatter', 'Julbak | Lussekatter'),
      ('Recept | Pannkakor', 'Recept | Pannkakor'),
      (
        'Enkel middag - recept på kycklinggryta',
        'Enkel middag - recept på kycklinggryta',
      ),
      ('Pasta - receptfri och god', 'Pasta - receptfri och god'),
      ('Lax- och räkgryta', 'Lax- och räkgryta'),
      ('| Pannkakor', 'Pannkakor'),
    ]) {
      expect(YouTubeImportStrategy.titleOf(video), title, reason: video);
    }
  });

  test('the title is the video\'s, without its hashtags', () {
    expect(
      YouTubeImportStrategy.titleOf('Krämig pasta #pasta #15min'),
      'Krämig pasta',
    );
    expect(YouTubeImportStrategy.titleOf('#pannkakor'), 'pannkakor');
    expect(YouTubeImportStrategy.titleOf('🍝 Krämig pasta 😋'), 'Krämig pasta');
    expect(
      YouTubeImportStrategy.titleOf(
        'Krämig gryta😍 Ingredienser: - 500 g kött - 1 msk soja',
      ),
      'Krämig gryta',
    );
    expect(
      YouTubeImportStrategy.titleOf('Mousse med 2 ingredienser - så enkelt'),
      'Mousse med 2 ingredienser - så enkelt',
    );
    expect(
      YouTubeImportStrategy.titleOf('Pasta med tre ingredienser'),
      'Pasta med tre ingredienser',
    );
  });

  group('the other answers', () {
    test('each is final, and none asks the AI', () async {
      Future<ImportResultV2> answered(YouTubeVideoStatus status) {
        videos.answer = YouTubeVideoText(status: status);
        return strategy().importV2(_watch);
      }

      ImportErrorCode? code(ImportResultV2 r) =>
          r is ImportFailure ? r.errorCode : null;

      expect(
        code(await answered(YouTubeVideoStatus.notFound)),
        ImportErrorCode.videoNotFound,
      );
      expect(
        code(await answered(YouTubeVideoStatus.rateLimited)),
        ImportErrorCode.rateLimited,
      );
      for (final status in [
        YouTubeVideoStatus.quota,
        YouTubeVideoStatus.unavailable,
        YouTubeVideoStatus.noAnswer,
      ]) {
        expect(
          code(await answered(status)),
          ImportErrorCode.youtubeUnavailable,
          reason: '$status',
        );
      }
      online = false;
      expect(
        code(await answered(YouTubeVideoStatus.noAnswer)),
        ImportErrorCode.network,
      );
      expect(llm.asked, isEmpty);
    });

    test('a link without a video asks nobody', () async {
      final result = await strategy().importV2('https://youtube.com/@kocken');
      expect((result as ImportFailure).errorCode, ImportErrorCode.invalidUrl);
      expect(videos.asked, isEmpty);
      expect(strategy().canHandle('https://youtube.com/@kocken'), isTrue);
    });
  });

  group('a guest', () {
    setUp(() async {
      guest = GuestImportSession(uid: () => 'guest-1');
      await guest!.load();
    });

    test(
      'has one id for the fetch, the AI step and what comes after',
      () async {
        final id = guest!.begin();
        describe(_loose);

        await strategy().importV2(_watch);

        expect(videos.asked, [(_id, id)]);
        expect(guest!.currentId, id);
        expect(guest!.usedCount, 1);
        // The AI service counts under the same id.
        await guest!.recordSuccess();
        expect(guest!.usedCount, 1);
      },
    );

    test('is told when the three imports are used', () async {
      var told = 0;
      guest!.limitHits.addListener(() => told++);
      videos.answer = const YouTubeVideoText(
        status: YouTubeVideoStatus.guestLimit,
      );
      final result = await strategy().importV2(_watch);
      expect((result as ImportFailure).errorCode, ImportErrorCode.rateLimited);
      expect(told, 1);
    });

    test('uses no import when the video could not be read', () async {
      videos.answer = const YouTubeVideoText(
        status: YouTubeVideoStatus.notFound,
      );
      await strategy().importV2(_watch);
      expect(guest!.usedCount, 0);
    });
  });

  group('BUT-2609: the text\'s own recipe', () {
    test('is used when the page it points to cannot be read', () async {
      describe(
        'Hela receptet: $_page\n\nZebra!\n\nIngredienser:\n600 g lax\n'
        '3 dl ris\n2 msk smör\n1 tsk salt\n\nGör så här:\nKoka riset.',
      );
      page = (_) async => throw StateError('nere');

      final found = await strategy().importV2(_watch) as ImportSuccess;

      expect(found.recipe.ingredients, hasLength(4));
      expect(found.method, 'description-rules');
      expect(llm.asked, isEmpty);
      expect(stored(found.recipe), holdsNothingOfTheText());
    });

    test('gives its ingredients when the AI cannot be asked, keeping '
        'nothing of the text', () async {
      describe('Zebra!\n\n3 dl mjöl\n6 dl mjölk\n3 ägg\n\nTid: 45 min');
      llm.answer = const ImportFailure(
        message: 'nej',
        errorCode: ImportErrorCode.rateLimited,
        aiNotRead: AiNotRead.quotaUsed,
      );

      final found = await strategy().importV2(_watch) as ImportSuccess;

      expect(llm.asked, hasLength(1));
      expect(found.recipe.ingredients, hasLength(3));
      expect(AiNotRead.of(found.metadata), AiNotRead.quotaUsed);
      expect(stored(found.recipe), holdsNothingOfTheText());
    });

    test('that holds no amount or food is never sent to the AI', () async {
      describe('Zebra! En mysig kväll, tack för idag', title: 'Kväll');
      expect(await strategy().importV2(_watch), isA<ImportNeedsScreenshot>());
      expect(llm.asked, isEmpty);
    });
  });
}
