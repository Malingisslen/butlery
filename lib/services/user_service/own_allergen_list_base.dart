import 'package:butlery/models/user_allergen_preferences.dart';

/// The stored list an edit of the user's own allergens was made from, so a
/// save can be refused when another list has taken its place since. One is
/// shared by every edit of the same copy: a stored save moves it on, so a
/// quick second tick counts as built on the first. Whoever takes a new copy
/// of the stored list makes a new one.
class OwnAllergenListBase {
  OwnAllergenListBase(this.list);

  UserAllergenPreferences list;
}
