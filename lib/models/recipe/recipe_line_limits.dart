/// The lengths the recipe form saves. The form's field validators and the
/// import's step splitter read the same numbers, so an import never hands the
/// form a step it will refuse for length.
abstract final class RecipeLineLimits {
  static const int ingredient = 200;
  static const int step = 500;
  static const int titleMin = 3;
  static const int title = 100;
  static const int description = 500;
}
