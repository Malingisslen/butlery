/// Activity event model for the social activity feed.
library;

import 'package:clock/clock.dart';
import 'package:uuid/uuid.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/types/app_timestamp.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/social/published_recipe.dart';

/// Type of social activity event.
///
/// New types MUST use `.name` serialization to match the existing wire format.
enum ActivityEventType {
  cooked,
  shared,
  addedIngredient,
  startedCooking,

  /// BUT-2525: recipes put on a profile, one row per person and day. Only the
  /// server writes it.
  published;

  /// Null for a type this version does not know, so the row can be skipped
  /// instead of being shown as something it is not.
  static ActivityEventType? tryParse(String value) =>
      ActivityEventType.values.asNameMap()[value];
}

/// A single activity event in the social feed.
class ActivityEvent {
  final String id;
  final String actorId;
  final String actorDisplayName;
  final ActivityEventType type;
  final String recipeId;
  final String recipeTitle;
  final Map<String, dynamic> extraData;
  final DateTime createdAt;

  ActivityEvent({
    required this.id,
    required this.actorId,
    required this.actorDisplayName,
    required this.type,
    required this.recipeId,
    required this.recipeTitle,
    this.extraData = const {},
    DateTime? createdAt,
  }) : createdAt = createdAt ?? clock.now();

  factory ActivityEvent.create({
    required String actorId,
    required String actorDisplayName,
    required ActivityEventType type,
    required String recipeId,
    required String recipeTitle,
    Map<String, dynamic>? extraData,
    String? id,
    DateTime? createdAt,
  }) {
    return ActivityEvent(
      id: id ?? const Uuid().v4(),
      actorId: actorId,
      actorDisplayName: actorDisplayName,
      type: type,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      extraData: extraData ?? const {},
      createdAt: createdAt ?? clock.now(),
    );
  }

  /// The feed row for [actorId] cooking [recipeId] on the day of [cookedAt].
  /// The same for the cooked mark and for a photo of that cook, so the two
  /// share one row without either having to look the other up.
  static String cookedId(String actorId, String recipeId, DateTime cookedAt) {
    final at = cookedAt.toLocal();
    final day = [
      at.year.toString().padLeft(4, '0'),
      at.month.toString().padLeft(2, '0'),
      at.day.toString().padLeft(2, '0'),
    ].join('-');
    return 'cooked_${actorId}_${recipeId}_$day';
  }

  Map<String, dynamic> toFirestore() {
    return {
      'actorId': actorId,
      'actorDisplayName': actorDisplayName,
      'type': type.name,
      'recipeId': recipeId,
      'recipeTitle': recipeTitle,
      'extraData': extraData,
      'createdAt': AppTimestamp.fromDateTime(createdAt).toFirestore(),
    };
  }

  /// Null when the event is of a type this version does not know.
  static ActivityEvent? tryFromMap(String id, Map<String, dynamic> data) {
    final type = ActivityEventType.tryParse(
      SerializationUtils.safeString(data, 'type'),
    );
    if (type == null) return null;
    final extraData = data['extraData'];
    return ActivityEvent(
      id: id,
      actorId: SerializationUtils.safeString(data, 'actorId'),
      actorDisplayName: SerializationUtils.safeString(
        data,
        'actorDisplayName',
        defaultValue: '?',
      ),
      type: type,
      recipeId: SerializationUtils.safeString(data, 'recipeId'),
      recipeTitle: SerializationUtils.safeString(data, 'recipeTitle'),
      extraData: extraData is Map ? Map.from(extraData) : const {},
      createdAt:
          SerializationUtils.safeDateTime(data, 'createdAt') ?? clock.now(),
    );
  }

  /// CookSnap cover photo URL, if this is a cooked event with a photo.
  String? get photoUrl => extraData['photoUrl'] as String?;

  /// BUT-949: the full cook-snap album, cover-first. Falls back to the
  /// singular [photoUrl] for legacy events written before albums existed.
  /// Empty when the event has no photo at all.
  List<String> get photoUrls {
    final raw = extraData['photoUrls'];
    if (raw is List) {
      final urls = raw
          .map((e) => (e?.toString()).orEmpty())
          .where((u) => u.trim().isNotEmpty)
          .toList();
      if (urls.isNotEmpty) return urls;
    }
    final cover = photoUrl;
    return (cover != null && cover.trim().isNotEmpty) ? [cover] : const [];
  }

  /// The recipe's own picture, carried on events that have no cook-snap photo
  /// so the feed can still show the dish. Empty string reads as absent.
  String? get recipeImageUrl {
    final raw = extraData['recipeImageUrl'];
    if (raw is! String) return null;
    return raw.trim().isEmpty ? null : raw;
  }

  /// The recipes of a [ActivityEventType.published] row, newest first; empty
  /// for every other type. A row whose list cannot be read still names its
  /// newest recipe.
  late final List<PublishedRecipe> publishedRecipes = _publishedRecipes();

  List<PublishedRecipe> _publishedRecipes() {
    if (type != ActivityEventType.published) return const [];
    final recipes = PublishedRecipe.listFromRaw(extraData['recipes']);
    if (recipes.isNotEmpty || recipeId.isEmpty) return recipes;
    return [PublishedRecipe(id: recipeId, title: recipeTitle)];
  }

  /// CookSnap caption, if present.
  String? get caption => extraData['caption'] as String?;

  /// Number of members a recipe was shared with.
  int? get memberCount => extraData['memberCount'] as int?;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is ActivityEvent && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'ActivityEvent(id: $id, actor: $actorDisplayName, type: ${type.name}, recipe: $recipeTitle)';
}
