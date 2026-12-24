import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/constants/upload_constants.dart';
import 'package:butlery/core/utils/borrowed_image.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/image_format_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/heirloom_metadata.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/storage_repository.dart';

/// BUT-2618: gives a copied recipe its own photo files. The server deletes a
/// recipe's files with the recipe, so a copy that keeps the original's links
/// loses its photos then.
///
/// A photo that could not be copied keeps its old link; the recipe is saved
/// either way.
class RecipePhotoCopier extends BaseService {
  RecipePhotoCopier({
    required StorageRepository storage,
    required http.Client client,
    required bool Function() isOnline,
    this.budget = const Duration(seconds: 20),
  }) : _storage = storage,
       _client = client,
       _isOnline = isOnline;

  final StorageRepository _storage;
  final http.Client _client;
  final bool Function() _isOnline;

  /// How long one recipe's save may wait for its photos.
  final Duration budget;

  static const _atOnce = 3;

  /// Starts the file name of a photo that came from another user, also when
  /// the copy is copied again. The server keeps such files out of the public
  /// profile (`public-recipe-copy.ts`).
  static const sharedPrefix = 'shared_';

  @override
  String get serviceName => 'RecipePhotoCopier';

  /// Copies the photos of [recipe] that belong to someone else, or that one of
  /// [others] also shows, into [userId]'s folder.
  Future<RecipePhotoCopies> copyFor(
    Recipe recipe, {
    required String userId,
    required Iterable<Recipe> others,
  }) async {
    final photos = {
      for (final url in _photoUrls(recipe)) url: ?_recipePhoto(url),
    };
    if (photos.isEmpty) return RecipePhotoCopies.none;
    if (photos.values.any((p) => p.ownerId == userId)) {
      final shown = {
        for (final other in others)
          for (final url in _photoUrls(other)) ?_recipePhoto(url)?.path,
      };
      photos.removeWhere(
        (_, p) => p.ownerId == userId && !shown.contains(p.path),
      );
    }
    if (photos.isEmpty) return RecipePhotoCopies.none;
    if (!_isOnline()) {
      AppLogger.info('$serviceName: offline, the copy keeps the old links');
      return RecipePhotoCopies.none;
    }

    // Links that differ only in their query string show the same file.
    final files = <String, (String, _RecipePhoto)>{};
    for (final MapEntry(key: url, value: photo) in photos.entries) {
      files.putIfAbsent(photo.path, () => (url, photo));
    }
    // A photo and its thumbnail share a stem, so the thumbnail lands where
    // the storage code looks for it. Two owners can have the same stem.
    final stems = <(String, String), String>{};
    final deadline = clock.now().add(budget);
    final copied = <String, String>{};
    final waiting = files.values.toList();
    while (waiting.isNotEmpty) {
      final left = deadline.difference(clock.now());
      if (left <= Duration.zero) break;
      final batch = waiting.take(_atOnce).toList();
      waiting.removeRange(0, batch.length);
      final urls = await Future.wait([
        for (final (url, photo) in batch)
          _copyWithin(
            left,
            url,
            photo,
            stem: stems.putIfAbsent(
              (photo.ownerId, photo.stem),
              () => const Uuid().v4(),
            ),
            userId: userId,
          ),
      ]);
      for (var i = 0; i < batch.length; i++) {
        if (urls[i] case final url?) copied[batch[i].$2.path] = url;
      }
    }
    if (copied.length < files.length) {
      AppLogger.warning(
        '$serviceName: ${files.length - copied.length} of ${files.length} '
        'photos not copied, they keep the old link',
      );
    }
    return RecipePhotoCopies._({
      for (final MapEntry(key: url, value: photo) in photos.entries)
        url: ?copied[photo.path],
    });
  }

  /// Deletes what [copies] uploaded, for a recipe that was not saved.
  Future<void> discard(RecipePhotoCopies copies) async {
    for (final url in copies._newUrls.values.toSet()) {
      await _delete(url);
    }
  }

  /// A suggested photo starts with this; the server deletes such files once no
  /// suggestion shows them (`suggestion-photos.ts`).
  static const suggestionPrefix = '${suggestionStem}_';

  /// What `StorageService.uploadImageBytes` is given; it adds the underscore.
  static const suggestionStem = 'suggestion';

  /// Whether [url] is a photo [suggesterId] uploaded with a suggestion.
  static bool isSuggestionPhotoOf(String url, String suggesterId) {
    final photo = _recipePhoto(url);
    return photo != null &&
        photo.ownerId == suggesterId &&
        !photo.isThumbnail &&
        !photo.stem.contains('/') &&
        photo.stem.startsWith(suggestionPrefix);
  }

  /// Copies the one photo [url] into [userId]'s folder. Null when there is no
  /// copy to show.
  Future<String?> copyPhoto(String url, {required String userId}) async {
    final photo = _recipePhoto(url);
    if (photo == null || !_isOnline()) return null;
    return _copyWithin(
      budget,
      url,
      photo,
      stem: const Uuid().v4(),
      userId: userId,
    );
  }

  /// Deletes a photo [copyPhoto] made, for a recipe that was not saved.
  Future<void> discardPhoto(String url) => _delete(url);

  // An upload cannot be stopped, so one that finishes after the save went on
  // without it is deleted.
  Future<String?> _copyWithin(
    Duration left,
    String url,
    _RecipePhoto photo, {
    required String stem,
    required String userId,
  }) {
    final copy = _copy(url, photo, stem: stem, userId: userId);
    return copy.timeout(
      left,
      onTimeout: () {
        unawaited(copy.then((late) => late == null ? null : _delete(late)));
        return null;
      },
    );
  }

  // Caught here and not by executeServiceOperation, which logs the error: an
  // http error names the link, and the link carries the photo's access token.
  Future<String?> _copy(
    String url,
    _RecipePhoto photo, {
    required String stem,
    required String userId,
  }) async {
    try {
      final bytes = await _download(Uri.parse(url));
      if (bytes == null) return null;
      final ext = ImageFormatUtils.extensionFromBytes(bytes);
      final prefix =
          photo.ownerId != userId || photo.stem.startsWith(sharedPrefix)
          ? sharedPrefix
          : 'copy_';
      final name = photo.isThumbnail
          ? 'thumbnails/$prefix${stem}_thumb.$ext'
          : '$prefix$stem.$ext';
      return await _storage.uploadImageData(
        imageData: bytes,
        userId: userId,
        path: 'users/$userId/recipes/$name',
      );
    } catch (e) {
      AppLogger.warning('$serviceName: photo not copied: ${e.runtimeType}');
      return null;
    }
  }

  Future<Uint8List?> _download(Uri uri) async {
    final response = await _client.send(http.Request('GET', uri));
    final length = response.contentLength ?? 0;
    if (response.statusCode != 200 ||
        length >= UploadConstants.maxStorageFileBytes) {
      await response.stream.listen((_) {}).cancel();
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      bytes.add(chunk);
      if (bytes.length >= UploadConstants.maxStorageFileBytes) return null;
    }
    return bytes.isEmpty ? null : bytes.takeBytes();
  }

  Future<void> _delete(String url) async {
    try {
      await _storage.deleteImage(url);
    } catch (e) {
      AppLogger.warning('$serviceName: copy not deleted: ${e.runtimeType}');
    }
  }

  static Set<String> _photoUrls(Recipe recipe) => {
    ...recipe.core.imageUrls,
    ?recipe.core.thumbnailUrl,
    ?recipe.core.heirloom?.sourceImageUrl,
  };

  /// Whether [thumbnail] is the small version of the recipe photo [photo].
  static bool isThumbnailOf(String thumbnail, String photo) {
    final small = _recipePhoto(thumbnail);
    final full = _recipePhoto(photo);
    return small != null &&
        full != null &&
        small.isThumbnail &&
        !full.isThumbnail &&
        small.ownerId == full.ownerId &&
        small.stem == full.stem;
  }

  /// The first of [urls] that [userId] may show to others as their own, or
  /// null. Another user's photo, by link or as a copy in [userId]'s folder, is
  /// passed over; a picture from the page a recipe was imported from is not.
  static String? firstOwnPhoto(List<String> urls, String userId) {
    for (final url in urls) {
      // A photo not yet uploaded is a path on this device.
      if (!isSafeExternalUrl(url)) continue;
      if (!isOwnStorageUrl(url)) return url;
      final photo = _recipePhoto(url);
      if (photo != null &&
          photo.ownerId == userId &&
          !photo.stem.startsWith(sharedPrefix)) {
        return url;
      }
    }
    return null;
  }

  static final _recipePhotoPath = RegExp(r'^users/([^/]+)/recipes/(.+)$');

  /// Whose recipe photo [url] is, or null when it is not one: an imported
  /// page's picture, or a profile's own copy under `public_recipes/`.
  static _RecipePhoto? _recipePhoto(String url) {
    try {
      if (!isOwnStorageUrl(url)) return null;
      final path = Uri.parse(url).pathSegments.last;
      final match = _recipePhotoPath.firstMatch(path);
      if (match == null) return null;
      final file = match.group(2)!;
      final isThumbnail = file.startsWith('thumbnails/');
      final name = file.replaceFirst(RegExp(r'\.[^./]*$'), '');
      return (
        path: path,
        ownerId: match.group(1)!,
        isThumbnail: isThumbnail,
        stem: isThumbnail
            ? name
                  .replaceFirst('thumbnails/', '')
                  .replaceFirst(RegExp(r'_thumb$'), '')
            : name,
      );
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}

typedef _RecipePhoto = ({
  String path,
  String ownerId,
  bool isThumbnail,
  String stem,
});

/// The new links of a recipe's copied photos, by the old link.
class RecipePhotoCopies {
  const RecipePhotoCopies._(this._newUrls);

  static const none = RecipePhotoCopies._({});

  final Map<String, String> _newUrls;

  bool get isEmpty => _newUrls.isEmpty;

  /// [recipe] with the copied photos in place of the old ones.
  Recipe applyTo(Recipe recipe) {
    if (isEmpty) return recipe;
    final core = recipe.core;
    final heirloom = core.heirloom;
    final scan = _newUrls[heirloom?.sourceImageUrl];
    return Recipe(
      core: core.copyWith(
        imageUrls: [for (final url in core.imageUrls) _newUrls[url] ?? url],
        thumbnailUrl: _thumbnailFor(core),
        heirloom: heirloom == null || scan == null
            ? heirloom
            : HeirloomMetadata(
                sourceImageUrl: scan,
                writerName: heirloom.writerName,
                year: heirloom.year,
                note: heirloom.note,
                addedAt: heirloom.addedAt,
                addedByUserId: heirloom.addedByUserId,
              ),
      ),
      type: recipe.type,
      socialData: recipe.socialData,
      realtimeData: recipe.realtimeData,
      offlineData: recipe.offlineData,
      rev: recipe.rev,
    );
  }

  // Without a thumbnail the app shows the photo itself, which now is the
  // copy's own; the old thumbnail goes with the original.
  String? _thumbnailFor(RecipeCore core) {
    final old = core.thumbnailUrl;
    if (old == null) return null;
    final firstPhoto = core.imageUrls.firstOrNull;
    return _newUrls[old] ?? (_newUrls.containsKey(firstPhoto) ? null : old);
  }
}
