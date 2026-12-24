import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/allergen_diet_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/services/recipe_suggestion_content.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';

/// Why a typed tag was not added to a suggestion.
enum SuggestedTagRefusal {
  tooShort,
  tooLong,
  alreadyThere,
  tooMany,
  ownersOnly,
}

/// The suggested photo did not reach the server, so nothing was sent.
class SuggestionPhotoNotSent implements Exception {
  const SuggestionPhotoNotSent();
}

/// What someone invited to a recipe can suggest besides its text (BUT-2660):
/// tags and one photo. The photo stays on the device until the suggestion is
/// sent.
class RecipeSuggestionDraft {
  RecipeSuggestionDraft({
    required this.original,
    required RecipeFormState state,
    required void Function() notify,
    required StorageService? Function() storage,
  }) : _state = state,
       _notify = notify,
       _storage = storage;

  /// As many photos as the owner's own editor lets a recipe have.
  static const _maxPhotos = 5;

  /// The invited copy as it was when the form was opened.
  final Recipe original;
  final RecipeFormState _state;
  final void Function() _notify;
  final StorageService? Function() _storage;

  ({Uint8List bytes, String name})? _photo;

  Uint8List? get photo => _photo?.bytes;

  bool get canSuggestPhoto => original.imageUrls.length < _maxPhotos;

  /// Whether a tag or the photo differs from the recipe.
  bool get hasChanges => _photo != null || _changes.hasTags;

  Recipe get _edited => original.copyWith(tagOverrides: _state.tagOverrides);

  RecipeSuggestionChanges get _changes =>
      RecipeSuggestionChanges.between(original, _edited);

  List<String> get tags => RecipeSuggestionContent.tagsOf(_edited);

  /// Null when [typed] was added.
  SuggestedTagRefusal? addTag(String typed) {
    final tag = typed.trim().toLowerCase();
    if (tag.length < 2) return SuggestedTagRefusal.tooShort;
    if (tag.length > RecipeSuggestionChanges.maxTagLength) {
      return SuggestedTagRefusal.tooLong;
    }
    if (isAllergenOrDietTag(tag)) return SuggestedTagRefusal.ownersOnly;
    if (RecipeSuggestionChanges.effectiveTags(_edited).contains(tag)) {
      return SuggestedTagRefusal.alreadyThere;
    }
    if (_changes.tagsAdded.length >= RecipeSuggestionChanges.maxTags) {
      return SuggestedTagRefusal.tooMany;
    }
    _setTags((o) => o.withTagAdded(tag, editedBy: ''));
    return null;
  }

  void removeTag(String tag) =>
      _setTags((o) => o.withTagRemoved(tag, editedBy: ''));

  void _setTags(TagOverrides Function(TagOverrides) change) => _state
      .setTagOverrides(change(_state.tagOverrides ?? const TagOverrides()));

  /// Throws when [file] cannot be read; the photo picked before then stays.
  Future<void> pickPhoto(File file) async {
    final bytes = await file.readAsBytes();
    _photo = (bytes: bytes, name: file.path);
    _notify();
  }

  void removePhoto() {
    _photo = null;
    _notify();
  }

  /// Sends [edited], uploading the photo first; the upload is taken back when
  /// the suggestion is not kept.
  Future<RecipeSuggestion> send(
    RecipeSuggestionService service, {
    required Recipe edited,
    required String ownerId,
    required String suggesterId,
  }) async {
    final photo = _photo;
    final url = photo == null ? null : await _upload(photo, suggesterId);
    try {
      return await service.suggestEdit(
        edited: edited.copyWith(imageUrls: [?url, ...original.imageUrls]),
        ownerId: ownerId,
        suggesterId: suggesterId,
        original: original,
      );
    } catch (_) {
      if (url != null) unawaited(_takeBack(url));
      rethrow;
    }
  }

  Future<String> _upload(
    ({Uint8List bytes, String name}) photo,
    String userId,
  ) async {
    String? url;
    try {
      url = await _storage()?.uploadImageBytes(
        photo.bytes,
        userId,
        photo.name,
        prefix: RecipePhotoCopier.suggestionStem,
      );
    } catch (e) {
      AppLogger.warning('Suggested photo not uploaded: ${e.runtimeType}');
    }
    if (url == null) throw const SuggestionPhotoNotSent();
    return url;
  }

  Future<void> _takeBack(String url) async {
    try {
      await _storage()?.deleteImage(url);
    } catch (e) {
      AppLogger.warning('Suggested photo not taken back: ${e.runtimeType}');
    }
  }
}
