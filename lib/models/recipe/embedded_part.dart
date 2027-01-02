// lib/models/recipe/embedded_part.dart

/// Whether a baked-in part's ingredients and steps are in the dish yet.
enum EmbeddedPartStatus {
  /// The part's rows are in the dish's own ingredients and steps.
  ready,

  /// The dish depends on a recipe that is not in the app yet ("Senare").
  /// While any part is missing, no allergen or diet check may read the dish
  /// as safe.
  missing,

  /// No part of the dish at all: the import may have left a food on the page
  /// unread (BUT-2609). Holds back the app's "fri från" as [missing] does, but
  /// not the person's own answer. The server's copies and older apps read it
  /// as [missing], which is just as safe.
  unread,
}

/// A recipe baked into a dish as its own section (BUT-2518/2519), such as
/// "Pot au feu" inside "Dillkött".
///
/// The part's ingredient rows and steps live in the dish's own
/// `structuredIngredients`/`instructions` under [heading], so tagging,
/// the shopping list and portions read them like any other row. This record
/// only remembers where they came from and whether the part is still missing.
class EmbeddedPart {
  /// Section heading in the dish; matches `RecipeIngredient.section` and
  /// `RecipeCore.instructionSections`.
  final String heading;

  /// The original recipe, when it is one of the owner's own. Stripped on any
  /// copy that leaves the owner.
  final String? sourceRecipeId;

  /// The original's name, shown as "från Pot au feu".
  final String sourceTitle;

  /// How much of the original the dish uses: 0.5, 1 or 2 batches.
  final double scale;

  /// The original's ingredient rows and steps as they were when the part was
  /// baked in, so a later change in the original can be merged three-way.
  final List<String> sourceIngredients;
  final List<String> sourceInstructions;

  /// Content fingerprint of the original when the part was baked in.
  final String? sourceFingerprint;

  final EmbeddedPartStatus status;

  const EmbeddedPart({
    required this.heading,
    required this.sourceTitle,
    required this.status,
    this.sourceRecipeId,
    this.scale = 1,
    this.sourceIngredients = const [],
    this.sourceInstructions = const [],
    this.sourceFingerprint,
  });

  /// The signal that an import may have left a food unread.
  static const unreadFood = EmbeddedPart(
    heading: '',
    sourceTitle: '',
    status: EmbeddedPartStatus.unread,
  );

  bool get isMissing => status == EmbeddedPartStatus.missing;

  /// Whether the dish may hold food nobody has seen, so nothing may read it
  /// as free from anything.
  bool get withholdsFree => status != EmbeddedPartStatus.ready;

  EmbeddedPart copyWith({
    String? heading,
    double? scale,
    List<String>? sourceIngredients,
    List<String>? sourceInstructions,
    String? sourceFingerprint,
  }) => EmbeddedPart(
    heading: heading ?? this.heading,
    sourceRecipeId: sourceRecipeId,
    sourceTitle: sourceTitle,
    status: status,
    scale: scale ?? this.scale,
    sourceIngredients: sourceIngredients ?? this.sourceIngredients,
    sourceInstructions: sourceInstructions ?? this.sourceInstructions,
    sourceFingerprint: sourceFingerprint ?? this.sourceFingerprint,
  );

  /// Keeps what the dish needs (heading, name, amount, status) and drops what
  /// points back at the owner's own recipe.
  EmbeddedPart withoutSourceLink() => EmbeddedPart(
    heading: heading,
    sourceTitle: sourceTitle,
    status: status,
    scale: scale,
  );

  Map<String, dynamic> toMap() => {
    'heading': heading,
    'sourceTitle': sourceTitle,
    'status': status.name,
    'scale': scale,
    if (sourceRecipeId != null) 'sourceRecipeId': sourceRecipeId,
    if (sourceIngredients.isNotEmpty) 'sourceIngredients': sourceIngredients,
    if (sourceInstructions.isNotEmpty) 'sourceInstructions': sourceInstructions,
    if (sourceFingerprint != null) 'sourceFingerprint': sourceFingerprint,
  };

  /// Reads one stored part. Anything that cannot be read as a ready part reads
  /// as a missing one: a part that vanished or flipped to ready on a bad read
  /// would let the dish read allergen-free.
  factory EmbeddedPart.fromRaw(Object? raw) {
    if (raw is! Map) return _unreadable;
    final heading = raw['heading'];
    final title = raw['sourceTitle'];
    final scale = raw['scale'];
    final id = raw['sourceRecipeId'];
    final print = raw['sourceFingerprint'];
    return EmbeddedPart(
      heading: heading is String ? heading : '',
      sourceTitle: title is String ? title : '',
      status: switch (raw['status']) {
        'ready' => EmbeddedPartStatus.ready,
        'unread' => EmbeddedPartStatus.unread,
        _ => EmbeddedPartStatus.missing,
      },
      scale: scale is num && scale > 0 ? scale.toDouble() : 1,
      sourceRecipeId: id is String && id.isNotEmpty ? id : null,
      sourceIngredients: _strings(raw['sourceIngredients']),
      sourceInstructions: _strings(raw['sourceInstructions']),
      sourceFingerprint: print is String ? print : null,
    );
  }

  /// Reads the stored list. Absent means no parts; a value that is present
  /// but not a list reads as one missing part, never as none.
  static List<EmbeddedPart>? listFromRaw(Object? raw) {
    if (raw == null) return null;
    if (raw is! List) return const [_unreadable];
    return raw.map(EmbeddedPart.fromRaw).toList();
  }

  static const _unreadable = EmbeddedPart(
    heading: '',
    sourceTitle: '',
    status: EmbeddedPartStatus.missing,
  );

  static List<String> _strings(Object? raw) =>
      raw is List ? raw.whereType<String>().toList() : const [];
}
