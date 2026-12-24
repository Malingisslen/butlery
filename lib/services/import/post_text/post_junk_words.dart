/// Words that say nothing about a recipe, for [PostTextCleaner].
abstract final class PostJunkWords {
  // "Smörkniv", "Pastamaskin": sold beside the recipe, never eaten.
  static final tool = RegExp(
    r'\p{L}(?:kniv(?:ar)?|maskin|kvarn|press|form(?:ar)?|panna|visp|slev|'
    r'termometer|bräda|hyvel|kastrull|skärare|knife|grinder|'
    r'thermometer)$',
    unicode: true,
  );

  static const accountWords = {
    'instagram', 'insta', 'ig', 'tiktok', 'facebook', 'fb', 'youtube', //
    'pinterest', 'snapchat', 'twitter', 'threads', 'blogg', 'blog', 'hemsida',
    'website', 'web', 'webb', 'mail', 'email', 'mejl', 'e', 'min', 'mitt',
    'mina', 'my', 'och', 'and', 'på', 'on', 'följ', 'follow', 'mig', 'me',
    'oss', 'us', 'kontakt', 'contact', 'kanal', 'channel', 'konto',
  };

  static const shopWords = {
    'allt', 'hela', 'din', 'ditt', 'dina', 'första', 'köp', 'köpet', //
    'beställning', 'beställningen', 'everything', 'your', 'the', 'first',
    'order', 'all', 'any', 'site', 'sitewide', 'with', 'using', 'at', 'when',
    'use', 'code', 'discount', 'med', 'hos', 'sortimentet', 'valfri', 'on',
  };

  static const chapterWords = {
    // Swedish.
    'intro', 'introduktion', 'inledning', 'hej', 'välkommen', 'välkomna', //
    'start', 'början', 'slut', 'slutet', 'avslutning', 'sammanfattning',
    'tack', 'outro', 'ingredienser', 'ingredienserna', 'tillagning',
    'tillagningen', 'förberedelse', 'förberedelser', 'recept', 'receptet',
    'instruktioner', 'steg', 'servering', 'servera', 'uppläggning',
    'provsmakning', 'smakprov', 'smakar', 'smaka', 'resultat', 'resultatet',
    'tips', 'trix', 'bonus', 'förvaring', 'utrustning', 'redskap', 'reklam',
    'gör', 'göra', 'så', 'här', 'hur', 'man', 'vad', 'är', 'och', 'med',
    'du',
    'ni',
    'av',
    'på',
    'för',
    'till',
    'den',
    'det',
    'de',
    'vi',
    'jag',
    'en',
    'ett',
    'dags', 'nu', 'klart', 'färdig', 'färdigt', 'del', 'allt', 'ihop',
    'steka', 'stekning', 'koka', 'kokning', 'baka', 'bakning', 'grädda',
    'gräddning', 'blanda', 'skära', 'hacka', 'montera', 'montering', 'knåda',
    'knådning', 'jäsning', 'jäsa', 'vila', 'ugnen', 'forma', 'formning',
    // English.
    'the', 'an', 'to', 'of', 'in', 'on', 'for', 'with', 'how', 'what',
    'is', 'my', 'your', 'our', 'it', 'this', 'and', 'or', 'we', 'you',
    'welcome', 'introduction', 'overview', 'ingredients', 'ingredient',
    'recipe', 'method', 'directions', 'instructions', 'step', 'steps',
    'prep', 'preparation', 'preparing', 'prepare', 'making', 'make',
    'cooking', 'cook', 'baking', 'bake', 'frying', 'fry', 'boiling', 'boil',
    'mixing', 'mix', 'cutting', 'cut', 'chopping', 'chop', 'slicing',
    'adding', 'add', 'assembling', 'assembly', 'assemble', 'kneading',
    'knead', 'resting', 'rest', 'proofing', 'shaping', 'shape', 'plating',
    'serving', 'serve', 'tasting', 'taste', 'test', 'final', 'result',
    'results', 'tip', 'tricks', 'storage', 'storing', 'equipment', 'tools',
    'sponsor', 'ad', 'end', 'ending', 'conclusion', 'thanks', 'thank',
    'bye', 'first', 'second', 'last', 'next', 'part', 'everything', 'all',
    'together', 'let', 'cool', 'cooling', 'oven', 'pan',
  };
}
