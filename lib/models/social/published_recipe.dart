import 'package:butlery/core/utils/serialization_utils.dart';

/// One recipe in a `published` feed row (BUT-2525): what the row needs to draw
/// it and to open the copy on the owner's profile. The server writes the list
/// (functions/src/recipes/published-activity.ts).
class PublishedRecipe {
  const PublishedRecipe({
    required this.id,
    required this.title,
    this.imageUrl,
    this.publishedAt,
  });

  final String id;
  final String title;

  /// The profile copy's own photo, which stops working when the recipe is
  /// taken off the profile.
  final String? imageUrl;
  final DateTime? publishedAt;

  /// Reads the stored list, oldest first, and returns it newest first. An entry
  /// without an id or a title is left out rather than failing the row.
  static List<PublishedRecipe> listFromRaw(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final entry in raw.reversed)
        if (entry case {
          'id': final String id,
          'title': final String title,
        } when id.isNotEmpty && title.trim().isNotEmpty)
          PublishedRecipe(
            id: id,
            title: title,
            imageUrl: switch (entry['imageUrl']) {
              final String url when url.trim().isNotEmpty => url,
              _ => null,
            },
            publishedAt: SerializationUtils.parseDateTimeValue(
              entry['publishedAt'],
            ),
          ),
    ];
  }
}
