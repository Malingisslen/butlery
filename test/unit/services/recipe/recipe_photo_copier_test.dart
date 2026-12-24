/// BUT-2618: a copied recipe gets its own photo files, and a photo that cannot
/// be copied never costs the recipe.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:butlery/core/constants/upload_constants.dart';
import 'package:butlery/models/recipe/heirloom_metadata.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/mocks/repositories/mock_storage_repository.dart';

String photoUrl(String path) =>
    'https://firebasestorage.googleapis.com/v0/b/'
    'butlery-prod.firebasestorage.app/o/${Uri.encodeComponent(path)}'
    '?alt=media&token=secret';

final _jpeg = Uint8List.fromList([
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  ...List.filled(20, 1),
]);

Recipe _recipe(
  List<String> images, {
  String? thumbnail,
  HeirloomMetadata? heirloom,
}) => Recipe(
  core: RecipeCore(
    id: 'copy-1',
    title: 'Bullar',
    description: '',
    ingredients: const ['mjöl'],
    instructions: const ['baka'],
    mealType: 'Fika',
    imageUrls: images,
    thumbnailUrl: thumbnail,
    heirloom: heirloom,
  ),
  type: RecipeType.personal,
);

void main() {
  group('firstOwnPhoto (BUT-2647)', () {
    final own = photoUrl('users/me/recipes/a.jpg');
    const site = 'https://recept.example/bild.jpg';

    test("skips another user's photo by link, as a copy, and from a public "
        'profile', () {
      expect(
        RecipePhotoCopier.firstOwnPhoto([
          '',
          photoUrl('users/other/recipes/a.jpg'),
          photoUrl('users/me/recipes/shared_a.jpg'),
          photoUrl('users/me/recipes/thumbnails/shared_a_thumb.jpg'),
          photoUrl('public_recipes/other/r1/a.jpg'),
          own,
        ], 'me'),
        own,
      );
    });

    test('skips a photo that is still a path on the device', () {
      expect(
        RecipePhotoCopier.firstOwnPhoto(['/data/user/0/a.jpg'], 'me'),
        isNull,
      );
    });

    test('takes the picture of the page the recipe came from', () {
      expect(RecipePhotoCopier.firstOwnPhoto([site, own], 'me'), site);
    });
  });

  group('isSuggestionPhotoOf (BUT-2660)', () {
    test('only the suggester\'s own suggestion file is one', () {
      expect(
        RecipePhotoCopier.isSuggestionPhotoOf(
          photoUrl('users/guest/recipes/suggestion_1.jpg'),
          'guest',
        ),
        isTrue,
      );
      for (final url in [
        photoUrl('users/other/recipes/suggestion_1.jpg'),
        photoUrl('users/guest/recipes/a.jpg'),
        photoUrl('users/guest/recipes/suggestion_1/a.jpg'),
        photoUrl('users/guest/recipes/thumbnails/suggestion_1_thumb.jpg'),
        photoUrl('users/guest/avatars/suggestion_1.jpg'),
        'https://elsewhere.example/users/guest/recipes/suggestion_1.jpg',
        '',
      ]) {
        expect(
          RecipePhotoCopier.isSuggestionPhotoOf(url, 'guest'),
          isFalse,
          reason: url,
        );
      }
    });
  });

  late MockStorageRepository storage;
  late List<Uri> fetched;
  late List<String> uploadedPaths;
  late Future<http.StreamedResponse> Function(http.BaseRequest) answer;
  var online = true;

  setUpAll(() => registerFallbackValue(Uint8List(0)));

  setUp(() {
    storage = MockStorageRepository();
    fetched = [];
    uploadedPaths = [];
    online = true;
    answer = (_) async => http.StreamedResponse(Stream.value(_jpeg), 200);
    when(
      () => storage.uploadImageData(
        imageData: any(named: 'imageData'),
        userId: any(named: 'userId'),
        path: any(named: 'path'),
      ),
    ).thenAnswer((call) async {
      final path = call.namedArguments[#path] as String;
      uploadedPaths.add(path);
      return photoUrl(path);
    });
    when(() => storage.deleteImage(any())).thenAnswer((_) async => true);
  });

  RecipePhotoCopier copier() => RecipePhotoCopier(
    storage: storage,
    client: MockClient.streaming((request, _) {
      fetched.add(request.url);
      return answer(request);
    }),
    isOnline: () => online,
  );

  final annas = photoUrl('users/anna/recipes/recipe_1.jpg');
  final annasThumb = photoUrl(
    'users/anna/recipes/thumbnails/recipe_1_thumb.jpg',
  );

  group('which photos are copied', () {
    test("another user's photo, thumbnail and scan land in the saver's folder, "
        'the thumbnail beside its photo', () async {
      final scan = photoUrl('users/anna/recipes/r9/heirloom/abc.jpg');
      final recipe = _recipe(
        [annas],
        thumbnail: annasThumb,
        heirloom: HeirloomMetadata(
          sourceImageUrl: scan,
          writerName: 'Farmor',
          addedAt: DateTime(2026, 12),
          addedByUserId: 'me',
        ),
      );

      final copies = await copier().copyFor(
        recipe,
        userId: 'me',
        others: const [],
      );
      final saved = copies.applyTo(recipe).core;

      expect(uploadedPaths, hasLength(3));
      expect(uploadedPaths, everyElement(startsWith('users/me/recipes/')));
      final photo = uploadedPaths.first;
      expect(saved.imageUrls, [photoUrl(photo)]);
      expect(
        saved.thumbnailUrl,
        photoUrl(
          photo
              .replaceFirst('/recipes/', '/recipes/thumbnails/')
              .replaceFirst('.jpg', '_thumb.jpg'),
        ),
      );
      expect(saved.heirloom!.sourceImageUrl, isNot(scan));
      expect(saved.heirloom!.writerName, 'Farmor');
    });

    group('the file name tells the server whose photo it was', () {
      Future<List<String>> copiedPaths(String photo, String thumbnail) async {
        final recipe = _recipe([photo], thumbnail: thumbnail);
        await copier().copyFor(recipe, userId: 'me', others: [recipe]);
        return uploadedPaths;
      }

      test("a friend's photo is marked shared", () async {
        expect(await copiedPaths(annas, annasThumb), [
          startsWith('users/me/recipes/shared_'),
          startsWith('users/me/recipes/thumbnails/shared_'),
        ]);
      });

      test("a friend's photo already in my folder stays marked", () async {
        expect(
          await copiedPaths(
            photoUrl('users/me/recipes/shared_1.jpg'),
            photoUrl('users/me/recipes/thumbnails/shared_1_thumb.jpg'),
          ),
          [
            startsWith('users/me/recipes/shared_'),
            startsWith('users/me/recipes/thumbnails/shared_'),
          ],
        );
      });

      test('my own photo is not marked', () async {
        expect(
          await copiedPaths(
            photoUrl('users/me/recipes/recipe_1.jpg'),
            photoUrl('users/me/recipes/thumbnails/recipe_1_thumb.jpg'),
          ),
          [
            startsWith('users/me/recipes/copy_'),
            startsWith('users/me/recipes/thumbnails/copy_'),
          ],
        );
      });

      test("a friend's own copy is marked in my folder", () async {
        expect(
          await copiedPaths(
            photoUrl('users/anna/recipes/copy_1.jpg'),
            photoUrl('users/anna/recipes/thumbnails/copy_1_thumb.jpg'),
          ),
          [
            startsWith('users/me/recipes/shared_'),
            startsWith('users/me/recipes/thumbnails/shared_'),
          ],
        );
      });
    });

    test('my own photo is copied only when another recipe shows it', () async {
      final shown = photoUrl('users/me/recipes/old.jpg');
      final fresh = photoUrl('users/me/recipes/new.jpg');

      final copies = await copier().copyFor(
        _recipe([shown, fresh]),
        userId: 'me',
        others: [
          _recipe([shown]),
        ],
      );
      final urls = copies.applyTo(_recipe([shown, fresh])).imageUrls;

      expect(fetched, [Uri.parse(shown)]);
      expect(urls.first, isNot(shown));
      expect(urls.last, fresh);
    });

    test('one photo behind two links is copied once, and both links get the '
        'copy', () async {
      final otherLink = annas.replaceFirst('token=secret', 'token=other');
      final recipe = _recipe([annas, otherLink]);

      final copies = await copier().copyFor(
        recipe,
        userId: 'me',
        others: const [],
      );

      final copy = photoUrl(uploadedPaths.single);
      expect(copies.applyTo(recipe).imageUrls, [copy, copy]);

      await copier().discard(copies);
      verify(() => storage.deleteImage(copy)).called(1);
    });

    test('my own photo is copied when another recipe shows it by another '
        'link', () async {
      final mine = photoUrl('users/me/recipes/old.jpg');

      final copies = await copier().copyFor(
        _recipe([mine]),
        userId: 'me',
        others: [
          _recipe([mine.replaceFirst('token=secret', 'token=other')]),
        ],
      );

      expect(copies.isEmpty, isFalse);
    });

    test('two owners with the same file name get a file each', () async {
      final bertils = photoUrl('users/bertil/recipes/recipe_1.jpg');
      final recipe = _recipe([annas, bertils]);

      final copies = await copier().copyFor(
        recipe,
        userId: 'me',
        others: const [],
      );

      expect(uploadedPaths.toSet(), hasLength(2));
      expect(copies.applyTo(recipe).imageUrls.toSet(), hasLength(2));
    });

    test("an imported page's picture, a profile's copy and another bucket are "
        'left alone', () async {
      final copies = await copier().copyFor(
        _recipe([
          'https://koket.se/bullar.jpg',
          photoUrl('users/anna/public_recipes/r1/a.jpg'),
          annas.replaceFirst('butlery-prod', 'someone-else'),
          'inte en länk',
          'https://firebasestorage.googleapis.com/v0/b/%FF/o/x',
        ]),
        userId: 'me',
        others: const [],
      );

      expect(copies.isEmpty, isTrue);
      expect(fetched, isEmpty);
    });
  });

  group('a photo that cannot be copied keeps its old link', () {
    Future<List<String>> urlsAfter(List<String> images) async {
      final recipe = _recipe(images);
      final copies = await copier().copyFor(
        recipe,
        userId: 'me',
        others: const [],
      );
      return copies.applyTo(recipe).imageUrls;
    }

    test('offline: nothing is fetched', () async {
      online = false;
      expect(await urlsAfter([annas]), [annas]);
      expect(fetched, isEmpty);
    });

    test('a photo that is gone, while the others are copied', () async {
      final gone = photoUrl('users/anna/recipes/gone.jpg');
      answer = (request) async => request.url == Uri.parse(gone)
          ? http.StreamedResponse(const Stream.empty(), 404)
          : http.StreamedResponse(Stream.value(_jpeg), 200);

      final urls = await urlsAfter([gone, annas]);

      expect(urls.first, gone);
      expect(urls.last, contains('users%2Fme%2Frecipes'));
    });

    test('too large, with and without a stated length', () async {
      const max = UploadConstants.maxStorageFileBytes;
      answer = (_) async => http.StreamedResponse(
        Stream.value(_jpeg),
        200,
        contentLength: max,
      );
      expect(await urlsAfter([annas]), [annas]);

      answer = (_) async => http.StreamedResponse(
        Stream.fromIterable([Uint8List(max ~/ 2), Uint8List(max ~/ 2)]),
        200,
      );
      expect(await urlsAfter([annas]), [annas]);
      expect(uploadedPaths, isEmpty);
    });

    test('the network fails, or the upload is refused', () async {
      answer = (_) async => throw http.ClientException('down');
      expect(await urlsAfter([annas]), [annas]);

      answer = (_) async => http.StreamedResponse(Stream.value(_jpeg), 200);
      when(
        () => storage.uploadImageData(
          imageData: any(named: 'imageData'),
          userId: any(named: 'userId'),
          path: any(named: 'path'),
        ),
      ).thenThrow(StateError('refused'));
      expect(await urlsAfter([annas]), [annas]);
    });

    test('the time is up: the save goes on, and an upload that finishes later '
        'is deleted', () {
      fakeAsync((async) {
        final slow = Completer<String?>();
        when(
          () => storage.uploadImageData(
            imageData: any(named: 'imageData'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
          ),
        ).thenAnswer((_) => slow.future);

        List<String>? urls;
        unawaited(urlsAfter([annas]).then((u) => urls = u));
        async.elapse(const Duration(seconds: 19));
        expect(urls, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(urls, [annas]);

        slow.complete('late');
        async.flushMicrotasks();
        verify(() => storage.deleteImage('late')).called(1);
      });
    });
  });

  test('a thumbnail that was not copied is dropped, so the copy shows its own '
      'photo', () async {
    answer = (request) async => request.url == Uri.parse(annasThumb)
        ? http.StreamedResponse(const Stream.empty(), 404)
        : http.StreamedResponse(Stream.value(_jpeg), 200);
    final recipe = _recipe([annas], thumbnail: annasThumb);

    final copies = await copier().copyFor(
      recipe,
      userId: 'me',
      others: const [],
    );
    final core = copies.applyTo(recipe).core;

    expect(core.thumbnailUrl, isNull);
    expect(core.displayThumbnailUrl, core.imageUrls.single);
  });

  test('discard deletes what was uploaded', () async {
    final copies = await copier().copyFor(
      _recipe([annas]),
      userId: 'me',
      others: const [],
    );

    await copier().discard(copies);

    verify(
      () => storage.deleteImage(photoUrl(uploadedPaths.single)),
    ).called(1);
  });

  group('copyPhoto (BUT-2660)', () {
    final suggested = photoUrl('users/guest/recipes/suggestion_1.jpg');

    test('copies one photo to the owner, marked as someone else\'s', () async {
      final copy = await copier().copyPhoto(suggested, userId: 'me');
      expect(uploadedPaths.single, startsWith('users/me/recipes/shared_'));
      expect(copy, photoUrl(uploadedPaths.single));
    });

    test('gives nothing offline or when the photo is gone', () async {
      online = false;
      expect(await copier().copyPhoto(suggested, userId: 'me'), isNull);
      online = true;
      answer = (_) async => http.StreamedResponse(const Stream.empty(), 404);
      expect(await copier().copyPhoto(suggested, userId: 'me'), isNull);
      expect(uploadedPaths, isEmpty);
    });
  });
}
