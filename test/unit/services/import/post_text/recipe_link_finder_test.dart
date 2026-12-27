/// BUT-2609 B.4: which link in a post is the recipe's. The texts are invented.
library;

import 'package:butlery/services/import/post_text/recipe_link_finder.dart';
import 'package:butlery/services/import/post_text/recipe_place_phrases.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page = 'https://testkocken.example.com/kramig-pasta';

  test('a link beside, or right under, a word for the recipe is found', () {
    for (final text in [
      'Recept: $page',
      'Hela receptet: $page',
      'Hela receptet:\n$page',
      'Full recipe here:\n\n$page',
      'Ingredienser och mått: $page.',
      '📝 Get the recipe ($page)',
    ]) {
      expect(RecipeLinkFinder.find(text)?.url, page, reason: text);
    }
  });

  test('a shared recipe link is never read as a page', () {
    for (final link in [
      'https://butlery.se/r/abcdefghijklmnopqrstuv',
      'https://app.butlery.se/s/abcdefghijklmnopqrstuv',
    ]) {
      expect(RecipeLinkFinder.find('Hela receptet: $link'), isNull);
    }
  });

  test('a link without such a word is not followed', () {
    for (final text in [
      page,
      'Min blogg: $page',
      'Recept nedan!\n2 dl grädde\nMin blogg: $page',
      'Fler recept: $page',
      'Min kokbok med recept: $page',
      'More recipes: $page',
    ]) {
      expect(RecipeLinkFinder.find(text), isNull, reason: text);
    }
  });

  test('social apps, shops, shorteners, link collections and front pages are '
      'skipped, and the next recipe link is taken', () {
    for (final skipped in [
      'https://www.instagram.com/p/abc',
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      'https://youtu.be/dQw4w9WgXcQ',
      'https://www.amazon.se/dp/123',
      'https://bit.ly/abc',
      'https://linktr.ee/testkocken',
      'https://testkocken.example.com/',
      'https://testkocken.example.com/shop/panna',
      'https://user:pw@testkocken.example.com/x',
    ]) {
      expect(
        RecipeLinkFinder.find('Recept: $skipped'),
        isNull,
        reason: skipped,
      );
      expect(
        RecipeLinkFinder.find('Recept: $skipped\nRecept: $page')?.url,
        page,
        reason: skipped,
      );
    }
  });

  test('the link said to hold the whole recipe wins over an earlier one', () {
    final link = RecipeLinkFinder.find(
      'Recept på brödet i videon https://example.com/brod\n'
      'Hela receptet: $page',
    );
    expect(link?.url, page);
    expect(link?.holdsWholeRecipe, isTrue);
  });

  test('a text that points elsewhere for the whole recipe says so', () {
    for (final text in [
      'Hela receptet: $page',
      'Hela receptet: https://bit.ly/abc',
      'Hela receptet finns på bloggen',
      'Full recipe in bio',
      'Se videon för hela tillagningen',
      'Watch the video for the full method',
      'Full recipe on my blog, link below',
      'Want the full recipe? Link in bio',
      'Full recipe with measurements is on the website',
      'Hela receptet finns här, länk i bio',
      'Hela receptet i kommentarerna nedan',
      'Receptet ligger i den fästa kommentaren',
      'Recipe is on my blog',
      'Recipe in bio!',
      'På bloggen hittar du hela receptet',
      'Head to my blog for the full recipe',
    ]) {
      expect(
        RecipeLinkFinder.saysRecipeIsElsewhere(text),
        isTrue,
        reason: text,
      );
    }
  });

  test('a text that holds its own recipe does not', () {
    for (final text in [
      'Hela receptet nedan! Min blogg: $page',
      'Full recipe below',
      'Recept\n2 dl grädde\nKoka upp.',
      'Fler recept på bloggen',
      'Mer på min blogg: $page',
      'Full recipe video with ingredients below',
      'Try this full recipe video',
      'Watch the full recipe video here: https://youtu.be/dQw4w9WgXcQ',
      'Prova hela receptet och skriv en kommentar',
      'Recipe is in the description, comment below!',
      'Try the full recipe and tell me in the comments',
      'Hela receptet finns här, berätta i kommentarerna vad du tycker',
      'Hela receptet finns nedan, skriv gärna i kommentarerna',
      'Full recipe in the video description',
      'Full recipe on my blog and below',
      'Watch the video to see how to fold the dumplings',
      'Se videon för hur du flätar brödet',
      'Here is the full recipe from my cookbook',
    ]) {
      expect(
        RecipeLinkFinder.saysRecipeIsElsewhere(text),
        isFalse,
        reason: text,
      );
    }
  });

  test('phrases written after the rule: the recipe is elsewhere', () {
    expect([
      for (final text in _elsewhere)
        if (!RecipeLinkFinder.saysRecipeIsElsewhere(text)) text,
    ], isEmpty);
  });

  test('phrases written after the rule: the text is read', () {
    expect([
      for (final text in _here)
        if (RecipeLinkFinder.saysRecipeIsElsewhere(text)) text,
    ], isEmpty);
  });

  test('a long line does not stall the reading', () {
    final clock = Stopwatch()..start();
    for (final part in ['full recipe with ', 'hela receptet finns ', 'my ']) {
      RecipeLinkFinder.saysRecipeIsElsewhere(part * 1000);
    }
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
  });

  for (final line in [
    'Tryck på länken i min profil för recept',
    'Hela receptskrivningen hittar ni via länken i min profil',
  ]) {
    test('"$line" says the recipe is elsewhere', () {
      expect(RecipePlacePhrases.isElsewhere(line), isTrue);
    });
  }
}

const _elsewhere = [
  'Fullständigt recept hittar ni på hemsidan',
  'Hela receptet ligger uppe på min blogg nu!',
  'Komplett recept finns i appen',
  'Receptet finns såklart i min nya kokbok',
  '👉 Hela receptet: länk i profilen',
  'Vill du ha hela receptet? Länken finns i bion',
  'Gå in på min hemsida för hela receptet',
  'Hela receptet finns i videon',
  'Utförligt recept med mått på alla ingredienser finns på bloggen',
  'Kolla in videon för hela receptet',
  'Hela receptet hittas via länken i min bio',
  'Se klippet för exakta mängder',
  'You can find the full recipe on my website',
  'The complete recipe is up on the blog now',
  'Full printable recipe at my site',
  'Full written recipe is available on Patreon',
  'Grab the full recipe - linked in my profile',
  'Full recipe is pinned in the comments',
  'The recipe can be found in my cookbook',
  'For the full recipe, check my blog',
  'Visit our website to get the full recipe',
  'Watch the video for the rest of the recipe',
  'Entire recipe over on my blog 🥰',
  'Full recipe is in the first comment',
  'För hela receptet, gå in på min blogg',
];

const _here = [
  'Hela receptet kommer här, spara videon!',
  'Här är hela receptet från min nya kokbok:',
  'Hela receptet står i texten, glöm inte kommentera',
  'Laga hela receptet och tagga mig i din video',
  'Fullständigt recept nedanför, mer på min blogg',
  'Dubbla hela receptet om ni är många, tips i kommentarerna uppskattas',
  'Hela receptet räcker till fyra, se videon för hur degen ska kännas',
  'Receptet är en favorit på bloggen',
  'Jag delar hela receptet i den här texten. Följ min blogg!',
  'Hela receptet tar 30 minuter, filmen är snabbspolad',
  'Receptet finns i beskrivningen',
  'Se videon för tips',
  'Full recipe in the description box',
  'Here comes the full recipe, video at the top',
  'This full recipe serves four, comments welcome',
  'Full recipe (as seen in my cookbook):',
  'I halved the full recipe in this one, let me know in the comments if you want more',
  'Save the full recipe and share this video',
  'Full recipe card below, more on my blog',
  'The recipe is easy, on my profile you find more',
  'Complete recipe and method:',
  'This recipe is one of the most loved on my website',
  'Leave a comment if you try the full recipe',
  'Watch the video to see the texture you want',
  'Full recipe written out here, plus a video on my profile',
];
