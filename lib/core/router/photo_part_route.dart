import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/gap_text_reader.dart';

/// `settings.arguments` for `Routes.photoImport` when it reads one missing
/// part of a dish: [name] is the part ("Vaniljkräm"), [dish] the recipe that
/// needs it.
class PhotoPartRouteArgs {
  const PhotoPartRouteArgs({required this.name, required this.dish});

  final String name;
  final String dish;
}

/// `settings.arguments` for `Routes.photoImport` when it reads one gap of the
/// recipe under review.
class PhotoGapRouteArgs {
  const PhotoGapRouteArgs(this.gap);

  final ImportGap gap;
}

/// What the photo screen hands back when it was opened for a gap. No answer
/// (back, a cancelled camera) changes nothing.
sealed class PhotoGapOutcome {
  const PhotoGapOutcome();
}

class PhotoGapRead extends PhotoGapOutcome {
  const PhotoGapRead({required this.recipe, required this.text});

  /// The recipe read from the picture; null when the text gave none.
  final Recipe? recipe;
  final String text;
}

/// The picture could not be used, so the user writes it in by hand.
class PhotoGapWriteIn extends PhotoGapOutcome {
  const PhotoGapWriteIn();
}

/// `settings.arguments` for `Routes.photoImport` when a photo is the next step
/// of an import already begun, so that it does not count as a guest's second.
class PhotoContinuesImportRouteArgs {
  const PhotoContinuesImportRouteArgs({this.sourceUrl});

  /// The video the picture is taken from: it becomes the recipe's source, and
  /// the photo picker opens at once.
  final String? sourceUrl;
}

/// The video a screenshot is being taken of, while the screen that asked for
/// it is open. Pictures shared into the app then open on top of that screen
/// and carry nothing but their paths. Only the first of them get the video:
/// a later picture may be of anything.
abstract final class AwaitedScreenshot {
  static String? _videoUrl;

  @visibleForTesting
  static String? get videoUrl => _videoUrl;

  /// The awaited video, given to one set of pictures and then forgotten.
  static String? take() {
    final videoUrl = _videoUrl;
    _videoUrl = null;
    return videoUrl;
  }

  static void expect(String videoUrl) => _videoUrl = videoUrl;

  static void end(String videoUrl) {
    if (_videoUrl == videoUrl) _videoUrl = null;
  }
}

/// What the photo screen hands back when it was opened for a part. No answer
/// (back, a cancelled camera) means the part stays missing.
sealed class PhotoPartOutcome {
  const PhotoPartOutcome();
}

/// The recipe the photographed page gave for the part.
class PhotoPartRead extends PhotoPartOutcome {
  const PhotoPartRead(this.recipe);

  final Recipe recipe;
}

/// The page could not be read, so the user writes the part in by hand.
class PhotoPartWriteIn extends PhotoPartOutcome {
  const PhotoPartWriteIn();
}
