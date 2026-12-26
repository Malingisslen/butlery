import 'dart:convert';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:uuid/uuid.dart';

/// BUT-910: the persistence contract for the photo-import draft — the OCR text
/// plus a pointer to the on-disk staged image. Extracted as a codec (mirroring
/// `group_draft_codec.dart`) so the JSON shape and the nothing-worth-keeping
/// rule are unit-testable independently of the ViewModel.
///
/// Image bytes deliberately do NOT live here: SharedPreferences is the wrong
/// home for megabytes of JPEG. The bytes are staged as a gzipped temp file by
/// `draft_image_store_*.dart` and only the *path* is persisted. On web there is
/// no staging, so [imagePath] is null and a restore recovers text only.
class PhotoImportDraft {
  const PhotoImportDraft({
    required this.ocrText,
    this.imagePath,
    this.aiRecipes,
    this.savedAtMs,
  });

  /// The extracted OCR text — the expensive artefact worth persisting.
  final String ocrText;

  /// Absolute path to the gzipped staged image, or null when staging was
  /// unavailable (web) or failed (best-effort).
  final String? imagePath;

  /// The recipes the AI reading found, page joins done. [ocrText] is only
  /// their preview, so a restore shows these instead of parsing it. Null when
  /// the phone read any of the pages.
  final PhotoAiRecipes? aiRecipes;

  /// Wall-clock save time (milliseconds since epoch). Not consumed yet —
  /// persisted so a future staleness cutoff doesn't need a key migration.
  final int? savedAtMs;
}

/// Encodes a draft to its persisted string, or `null` when there is no OCR
/// text. Returning null makes [AutoSaveManager] remove the key — a photo
/// without a completed extraction is not worth a draft.
String? encodePhotoImportDraft(PhotoImportDraft draft) {
  if (draft.ocrText.isEmpty) return null;
  return jsonEncode(<String, dynamic>{
    'ocrText': draft.ocrText,
    'imagePath': draft.imagePath,
    if (draft.aiRecipes case final ai?)
      'aiRecipes': {
        'recipes': [for (final r in ai.recipes) r.toJson()],
        'dropped': ai.droppedRecipeCount,
        'relatedNames': ai.relatedNames,
      },
    'savedAtMs': draft.savedAtMs,
  });
}

/// Decodes a persisted draft string. Returns null (treated as "no draft" by
/// the manager) when the blob has no usable OCR text; a corrupt blob throws
/// and is swallowed by the manager's best-effort load.
PhotoImportDraft? decodePhotoImportDraft(String raw) {
  final map = jsonDecode(raw) as Map<String, dynamic>;
  final ocrText = (map['ocrText'] as String?).orEmpty();
  if (ocrText.isEmpty) return null;
  return PhotoImportDraft(
    ocrText: ocrText,
    imagePath: map['imagePath'] as String?,
    aiRecipes: _aiRecipesFrom(map['aiRecipes']),
    savedAtMs: map['savedAtMs'] as int?,
  );
}

/// A restored recipe gets an id of its own, as a parsed one does: the first
/// may have been saved already, and must not be written over. The checksum is
/// made from the id, so it goes too.
Recipe _asNew(Map<String, dynamic> stored) => Recipe.fromJson({
  ...stored,
  'core': {
    ...stored['core'] as Map<String, dynamic>,
    'id': const Uuid().v4(),
    'dataChecksum': null,
  },
});

/// Null, so the text is parsed instead, when the recipes cannot be read back.
PhotoAiRecipes? _aiRecipesFrom(Object? stored) {
  if (stored is! Map<String, dynamic>) return null;
  try {
    final recipes = [
      for (final r in stored['recipes'] as List)
        _asNew(r as Map<String, dynamic>),
    ];
    if (recipes.isEmpty) return null;
    return PhotoAiRecipes(
      recipes,
      droppedRecipeCount: stored['dropped'] as int? ?? 0,
      relatedNames: [...?(stored['relatedNames'] as List?)?.cast<String>()],
    );
  } catch (e) {
    AppLogger.warning('Photo draft: stored recipes unreadable: $e');
    return null;
  }
}
