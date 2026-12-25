import 'package:butlery/models/admin/food_correction.dart';

/// The admin's queue of nameless corrections (BUT-2483).
abstract class FoodCorrectionRepository {
  /// Submissions needed before a correction is shown.
  static const int minCount = 3;
  static const int maxShown = 50;

  /// The most sent corrections first. A malformed document is left out.
  Future<List<FoodCorrection>> fetchQueue();

  /// Takes a reviewed correction out of the queue, on the server.
  Future<void> resolve(String id);
}
