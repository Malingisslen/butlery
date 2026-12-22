/// The words for what a post points to: a recipe, video, book, blog or link.
///
/// None may be a food: "bok choy", "korvlänkar" and "breakfast links" are.
abstract final class PostPublishedWords {
  static final _recipe = RegExp(r'^(?:\S*recept(?:et|en)?|recipes?)$');
  static final _other = RegExp(
    r'^(?:\S*blogg?(?:en|ar|s)?|\S*videos?|\S*video(?:n|r|rna|klipp)|'
    r'\S*(?:bok|boken|böcker|books?)|'
    // Not "korvlänkar".
    '(?:(?:video|recept|blogg?|köp|webb|annons|reklam|produkt|butiks?|rabatt|'
    r'affiliate|youtube|insta(?:gram)?)-?)?länk(?:en|ar|arna)?)$',
  );
  static final _link = RegExp(r'^links?$');

  static const _meats = {
    'breakfast', 'sausage', 'pork', 'smoked', 'italian', 'maple', 'beef', //
    'turkey', 'chicken', 'chorizo', 'vegan', 'andouille',
  };
  static const _where = {
    'to', 'below', 'above', 'bio', 'description', 'comments', 'comment', //
    'caption', 'profile', 'blog', 'video', 'here',
  };

  /// The recipe itself, which also is the dish.
  static bool isRecipe(String word) => _recipe.hasMatch(word);

  static bool isAt(List<String> words, int i, bool Function(int) isFood) {
    if (i < 0 || i >= words.length) return false;
    final word = words[i];
    if (_recipe.hasMatch(word)) return true;
    if (_other.hasMatch(word)) {
      final next = i + 1 < words.length ? words[i + 1] : '';
      return !const {'choy', 'choi', 'choys'}.contains(next);
    }
    // "Links" are sausages too, so they need to say where they lead.
    return _link.hasMatch(word) &&
        !(i > 0 && (_meats.contains(words[i - 1]) || isFood(i - 1))) &&
        words.skip(i + 1).take(4).any(_where.contains);
  }
}
