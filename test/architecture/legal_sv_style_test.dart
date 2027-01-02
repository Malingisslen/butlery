/// The Swedish legal texts follow the content style guide: no emoji in system
/// text, en dash as the dash, Swedish quotation marks and no exclamation marks.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('both notices explain dictation, social use and audit retention', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();
    for (final notice in [sv, en]) {
      expect(notice, contains('KB-Whisper'));
      expect(notice, contains('Crashlytics'));
      expect(notice, contains('Performance Monitoring'));
    }
    expect(sv, contains('Ljudet stannar på enheten.'));
    expect(en, contains('The recording stays on the device.'));
    expect(
      sv,
      contains(
        'Sociala funktioner som du väljer att använda | Fullgörande av avtal',
      ),
    );
    expect(
      en,
      contains('Social features you choose to use | Performance of a contract'),
    );
    expect(sv, contains('730 dagar från händelsen, även om du raderar kontot'));
    expect(
      en,
      contains('730 days from the event, even if you delete your account'),
    );
    expect(sv, contains('loggar ut en annan session | 90 dagar'));
    expect(en, contains('sign out another session | 90 days'));
    expect(sv, contains('ändringar i en profil | 180 dagar'));
    expect(en, contains('changes to a profile | 180 days'));
    expect(
      sv,
      contains(
        'Andra namn och uppgifter som kan peka ut någon kan finnas kvar.',
      ),
    );
    expect(
      en,
      contains('Other names and details that identify someone can remain.'),
    );
  });

  final emoji = RegExp(
    '[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B50}]',
    unicode: true,
  );

  for (final name in [
    'privacy_policy',
    'terms_of_service',
    'community_guidelines',
  ]) {
    test('${name}_sv.md keeps to the Swedish text style', () {
      final text = File('assets/legal/${name}_sv.md').readAsStringSync();

      expect(emoji.hasMatch(text), isFalse, reason: 'no emoji in system text');
      expect(text.contains('—'), isFalse, reason: 'em dash; use the en dash');
      expect(text.contains('"'), isFalse, reason: 'straight quotes; use ”…”');
      expect(text.contains('!'), isFalse, reason: 'no exclamation marks');
    });
  }

  test(
    'the privacy policy names the channel, the Play referrer and the daily count',
    () {
      final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
      final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

      expect(sv, contains('På Android läser appen också, från Google Play'));
      expect(
        sv,
        contains('Det görs först när du har samtyckt, och bara kanalen läses.'),
      );
      expect(
        sv,
        contains('Kanal du kom från (källa och medium) på ditt konto'),
      );
      expect(sv, contains('Anonym kanalräkning per dag'));
      expect(en, contains('On Android the app also reads, from Google Play'));
      expect(
        en,
        contains(
          'This happens only after you have consented, and only the channel is read.',
        ),
      );
      expect(
        en,
        contains(
          'The channel you came from (source and medium) on your account',
        ),
      );
      expect(en, contains('Anonymous daily channel count'));
    },
  );

  test('the privacy policy names the temporary storage of unsent photos', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(sv, contains('Bilder som väntar på att skickas'));
    expect(sv, contains('chattbilder och profilbild'));
    expect(sv, contains('slängs automatiskt efter 30 dagar'));
    expect(en, contains('Images waiting to be sent'));
    expect(en, contains('chat images and a profile picture'));
    expect(en, contains('thrown away automatically after 30 days'));
  });

  test('the privacy policy names the links waiting to be fetched', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(sv, contains('**Länkar som väntar på att hämtas:**'));
    expect(
      sv,
      contains(
        'När appen är öppen och du har nät igen hämtar den länken av sig själv.',
      ),
    );
    expect(en, contains('**Links waiting to be fetched:**'));
    expect(
      en,
      contains(
        'When the app is open and you are online again, it fetches the link by '
        'itself.',
      ),
    );
  });

  test('the privacy policy names the import in progress', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(sv, contains('**Importen som pågår:**'));
    expect(sv, contains('sparas det där tills du öppnar det för granskning'));
    expect(
      sv,
      contains(
        'hämtas länken igen när du öppnar den, ett begränsat antal gånger.',
      ),
    );
    expect(
      sv,
      contains(
        'Den tas också bort när importen misslyckas eller avbryts, när du '
        'själv loggar ut eller raderar ditt konto, och när någon annan loggar '
        'in på telefonen.',
      ),
    );
    expect(en, contains('**The import in progress:**'));
    expect(en, contains('it is saved there until you open it for review'));
    expect(
      en,
      contains('fetched again when you open it, a limited number of times.'),
    );
    expect(
      en,
      contains(
        'It is also removed when the import fails or is cancelled, when you '
        'log out yourself or delete your account, and when someone else logs '
        'in on the phone.',
      ),
    );
  });

  test('the policy and the terms say how a YouTube video is read', () {
    String read(String name) =>
        File('assets/legal/$name.md').readAsStringSync();
    final sv = read('privacy_policy_sv');
    final en = read('privacy_policy_en');

    expect(
      sv,
      contains('som skickar videons id till YouTube'),
    );
    expect(sv, contains('Texten under videon sparas inte'));
    expect(
      sv,
      contains(
        'Från text som vi hämtar med YouTubes tjänst sparar vi inga prov',
      ),
    );
    expect(sv, contains('Sidan hämtas från din enhet, så webbplatsen ser din'));
    expect(sv, contains('det är sidans adress som sparas som receptets källa'));
    expect(sv, contains('En skärmbild av en video läses däremot som'));
    expect(
      en,
      contains("sends the video's id to YouTube"),
    );
    expect(en, contains('The text under the video is not stored'));
    expect(en, contains('We store no samples of, and make no comparisons'));
    expect(
      en,
      contains('The page is fetched from your device, so the website'),
    );
    expect(en, contains("the page's address is what we store as the recipe's"));
    expect(en, contains('A screenshot of a video, however, is read like any'));
    for (final text in [sv, en]) {
      expect(text, contains('YouTube API Services'));
      expect(text, contains('(https://policies.google.com/privacy)'));
      expect(text, contains('(https://www.youtube.com/t/terms)'));
    }
    for (final name in ['terms_of_service_sv', 'terms_of_service_en']) {
      final terms = read(name);
      expect(terms, contains('YouTube API Services'), reason: name);
      expect(terms, contains('(https://www.youtube.com/t/terms)'));
    }
  });

  // What a person accepted is stored by number, so the number in the code
  // and the one in the text are the same.
  test('the stored terms version is the one the terms carry', () {
    final code = RegExp(
      r"currentTermsVersion = '([\d.]+)'",
    ).firstMatch(File('lib/services/user_service.dart').readAsStringSync());
    expect(code, isNotNull);
    for (final name in ['terms_of_service_sv', 'terms_of_service_en']) {
      expect(
        File('assets/legal/$name.md').readAsStringSync(),
        contains('\nVersion: ${code!.group(1)}\n'),
        reason: name,
      );
    }
  });

  test('the privacy policy says when pasted text goes to AI', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        'från text du klistrar in eller delar till appen när appen själv '
        'hittar högst två ingredienser i den',
      ),
    );
    expect(
      en,
      contains(
        'from text you paste or share to the app when the app itself finds at '
        'most two ingredients in it',
      ),
    );
  });

  test('the privacy policy names share links and their 14 days', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        'Kortlänken raderas automatiskt efter 14 dagar, och när du raderar kontot. '
        'Dina kortlänkar ingår i dataexporten. '
        'En länk du redan har skickat kan vi inte ta tillbaka från mottagaren.',
      ),
    );
    expect(
      sv,
      contains(
        '| Kortlänkar när du delar eller bjuder in med en länk (ditt användar-id, '
        'länkadressen och när den skapades) | 14 dagar efter att länken skapades, '
        'eller tills du raderar kontot | Fullgörande av avtal |',
      ),
    );
    expect(
      en,
      contains(
        'The short link is deleted automatically after 14 days, and when you delete '
        'your account. Your short links are included in the data export. '
        'A link you have already sent cannot be taken back from the recipient.',
      ),
    );
    expect(
      en,
      contains(
        '| Short links when you share or invite with a link (your user id, the link '
        'address and when it was created) | 14 days after the link was created, or '
        'until you delete the account | Performance of contract |',
      ),
    );
  });

  test('the privacy policy says when diner profiles are deleted (BUT-2721)', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        'tills ingen i hushållet har använt appen på två år. Då varnar vi alla i '
        'hushållet i appen, och matprofilerna raderas tidigast 30 dagar senare.',
      ),
    );
    expect(
      en,
      contains(
        'until nobody in the household has used the app for two years. We then '
        'warn everyone in the household in the app, and the diner profiles are '
        'deleted 30 days later at the earliest.',
      ),
    );
  });

  test('the privacy policy says a guest account can outlive a sign-out the '
      'server did not confirm (BUT-2727)', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        'Får appen ingen bekräftelse från servern på att det är raderat, och du '
        'loggar ut ändå, kan gästkontot finnas kvar tills det inte har använts '
        'på 30 dagar.',
      ),
    );
    expect(
      sv,
      contains(
        'De 30 dagarna gäller också om servern inte bekräftade raderingen när '
        'du loggade ut | Fullgörande av avtal |',
      ),
    );
    expect(
      en,
      contains(
        'If the app gets no confirmation from the server that it has been '
        'deleted, and you sign out anyway, the guest account can remain until '
        'it has not been used for 30 days.',
      ),
    );
    expect(
      en,
      contains(
        'The 30 days also apply if the server did not confirm the deletion '
        'when you signed out | Performance of contract |',
      ),
    );
  });

  test('the privacy policy names the household weeks and their two years', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        '| Hushållets gemensamma veckomeny (rätter, vem som äter och vem som är '
        'borta) | Två år efter veckan, då den raderas automatiskt kort därefter, '
        'eller när hushållet tas bort | Fullgörande av avtal |',
      ),
    );
    expect(
      en,
      contains(
        "| The household's shared weekly menu (dishes, who eats and who is away) "
        '| Two years after the week, when it is deleted automatically shortly '
        'after, or when the household is deleted | Performance of contract |',
      ),
    );
  });

  test(
    'the privacy policy names the household list, pantry and meal boxes '
    'and the 30 days for bought items',
    () {
      final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
      final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

      expect(
        sv,
        contains('**Hushållets inköpslista, skafferi och matlådor:**'),
      );
      expect(sv, contains('det går inte att ångra'));
      expect(
        sv,
        contains(
          '| Hushållets inköpslista (varor, rätten de kommer från, vem som lade '
          'till, ändrade och köpte dem, med namn) | En köpt vara: raderas vid den '
          'veckovisa städningen när köpet är mer än 30 dagar gammalt.',
        ),
      );
      expect(
        en,
        contains("**The household's shopping list, pantry and meal boxes:**"),
      );
      expect(
        en,
        contains(
          "| The household's shopping list (items, the dish they come from, who "
          'added, changed and bought them, with names) | A bought item: deleted '
          'by the weekly clean-up once the purchase is more than 30 days old.',
        ),
      );
    },
  );

  test('the privacy policy names the page text a link import keeps', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        'När du importerar från en länk sparar vi också sidans text, kortad '
        'om den är mycket lång',
      ),
    );
    expect(sv, isNot(contains('<!--')));
    expect(en, isNot(contains('<!--')));
    final fusedBullet = RegExp(r'\S- \*\*');
    expect(fusedBullet.hasMatch(sv), isFalse);
    expect(fusedBullet.hasMatch(en), isFalse);
    expect(
      sv,
      contains(
        'Texten sparas för sig och ingen annan användare kan läsa den, inte '
        'heller de du delar receptet med.',
      ),
    );
    expect(
      en,
      contains(
        "When you import from a link, we also save the page's text, "
        'shortened if it is very long',
      ),
    );
    expect(
      en,
      contains(
        'The text is stored separately and other users cannot read it, not '
        'even the people you share the recipe with.',
      ),
    );
  });

  // BUT-2561 del 2a: published before the household week's flag is turned on.
  test('the privacy policy names the household week change stamps', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        '| Vem i hushållet som senast ändrade en rätt eller veckan och när '
        '(enligt telefonens klocka), synligt för hushållet och ingen '
        'bevisning för vem som gjort vad |',
      ),
    );
    expect(sv, contains('mer än två dagar gammal'));
    expect(sv, contains('när personen lämnar hushållet eller raderar kontot'));
    expect(
      en,
      contains(
        '| Who in the household last changed a dish or the week, and when '
        "(by the phone's clock), visible to the household and no proof of "
        'who did what |',
      ),
    );
    expect(en, contains('more than two days old'));
    expect(en, contains('when the person leaves the household or deletes'));
  });

  // BUT-2452: no real invite is entered before these lines are published.
  test('the privacy policy names the guest list, its basis and its retention', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(sv, contains('Gästlistan under testperioden'));
    expect(
      sv,
      contains(
        '| Gästlista för inbjudna under testperioden | Berättigat intresse (Art. 6.1.f)',
      ),
    );
    expect(sv, contains('| E-postadress på gästlistan'));
    expect(en, contains('The guest list during the test period'));
    expect(
      en,
      contains(
        '| Guest list for invited people during the test period | Legitimate interest (Art. 6.1.f)',
      ),
    );
    expect(en, contains('| Email address on the guest list'));
  });

  // BUT-2483: Malin's text of 2026-12-24, in force with "Säg vad varan är".
  test('the privacy policy says where an answer about a food is kept', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(
      sv,
      contains(
        'Om du säger vad en okänd ingrediens är sparas svaret på ditt '
        'hushåll, så att alla i hushållet ser det, även de som är med '
        'via en grupp. Alla vuxna i hushållet kan ändra eller ta bort '
        'det. Svaret sparas också i de av dina recept som har '
        'ingrediensen. Är du med i två hushåll och ett sådant recept '
        'är öppet för det andra hushållet, kan medlemmarna där också '
        'läsa svaret. Svaret sparas utan uppgift om vem som gav det. '
        'Det används för allergimärkningen och näringsvärdena i era '
        'recept. Om varan innehåller en allergen visas det för alla '
        'som får se receptet, oavsett vilka allergier ni har. Svaren '
        'på hushållet tas bort när hushållet tas bort, och svaret i '
        'ett recept när receptet tas bort eller märks om.',
      ),
    );
    expect(
      en,
      contains(
        'If you say what an unknown ingredient is, the answer is saved '
        'on your household, so everyone in the household sees it, '
        'including members who joined through a group. Every adult in '
        'the household can change or remove it. The answer is also '
        'saved in those of your recipes that have the ingredient. If '
        'you belong to two households and such a recipe is open to the '
        'other household, its members can read the answer too. The '
        'answer is saved without recording who gave it.',
      ),
    );
    expect(
      en,
      contains(
        'If the food contains an allergen, that is shown to everyone '
        'who may see the recipe, whatever allergies you have. The '
        'answers on the household are deleted when the household is '
        'deleted, and the answer in a recipe when the recipe is '
        'deleted or marked again.',
      ),
    );
  });

  // BUT-2525: Malin's texts of 2026-12-24 (Swedish) and 2026-12-25 (English).
  test(
    'the privacy policy names the feed row and the count of saved copies',
    () {
      final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
      final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();
      final svLabels = File('lib/l10n/app_sv.arb').readAsStringSync();
      final enLabels = File('lib/l10n/app_en.arb').readAsStringSync();

      // The policy sends the reader to these two switches by name.
      for (final label in [
        'Visa min aktivitet i vänners flöde',
        'När jag publicerar ett nytt recept',
      ]) {
        expect(sv, contains('”$label”'));
        expect(svLabels, contains('": "$label"'));
      }
      for (final label in [
        "Show my activity in friends' feed",
        'When I publish a new recipe',
      ]) {
        expect(en, contains('"$label"'));
        expect(enLabels, contains('": "$label"'));
      }

      expect(
        sv,
        contains(
          'Dina vänner ser också i sitt flöde att du har publicerat ett nytt '
          'recept: ditt namn, receptets namn, tiden och receptets bild. '
          'Stänger du av ',
        ),
      );
      expect(
        sv,
        contains(
          'Du ser hur många som har sparat ditt recept från profilen, men '
          'inte vilka.',
        ),
      );
      expect(
        sv,
        contains(
          'För att kunna räkna sparar vi receptets id i din kopia. Det bygger '
          'på **berättigat intresse (art. 6.1 f)**',
        ),
      );
      expect(
        sv,
        contains(
          'Du kan invända genom att mejla integritet@butlery.se, och då tar vi '
          'bort receptets id ur dina kopior så att du inte räknas. Sparar du '
          'ett recept igen räknas du på nytt.',
        ),
      );
      expect(sv, contains('| Antal sparade kopior | Berättigat intresse'));
      expect(sv, contains('sparat en egen kopia med ”Spara”'));
      expect(
        en,
        contains(
          'Your friends also see in their feed that you have published a new '
          "recipe: your name, the recipe's name, the time and the recipe's "
          'photo. If you turn off ',
        ),
      );
      expect(
        en,
        contains(
          'You can see how many people have saved your recipe from your '
          'profile, but not who.',
        ),
      );
      expect(
        en,
        contains(
          "To be able to count, we store the recipe's id in your copy. This is "
          'based on **legitimate interest (Art. 6(1)(f))**',
        ),
      );
      expect(
        en,
        contains(
          'You can object by emailing integritet@butlery.se, and we will then '
          "remove the recipe's id from your copies so that you are not "
          'counted. If you save a recipe again, you are counted again.',
        ),
      );
      expect(en, contains('| Number of saved copies | Legitimate interest'));
      expect(en, contains('saved their own copy with "Save"'));
    },
  );

  test('the correction switch is named in the policy as in the app', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();
    String title(String arb) =>
        (jsonDecode(File(arb).readAsStringSync())
                as Map<String, dynamic>)['shareFoodCorrectionsTitle']
            as String;
    expect(
      sv,
      contains(
        'Du stänger av allt detta med ”${title('lib/l10n/app_sv.arb')}” i '
        'Mer → Allergener & kost → Visning.',
      ),
    );
    expect(
      en,
      contains(
        'You turn all of this off with "${title('lib/l10n/app_en.arb')}" in '
        'More → Allergens & diet → Display.',
      ),
    );
    expect(sv, contains('Rättelser av halal och kosher skickas inte.'));
    expect(en, contains('Corrections of halal and kosher are not sent.'));
  });

  test('the policy tells what a swap in a dish stores and who sees it', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(sv, contains('sparar vi på rätten vad du bytte till, men inte'));
    expect(
      sv,
      contains(
        'Appen kan också göra bytet själv när den föreslår en veckomeny',
      ),
    );
    expect(en, contains('we store on the dish what you swapped to, but not'));
    expect(
      en,
      contains(
        'The app can also make the swap itself when it suggests a weekly menu',
      ),
    );
  });

  test('the policy names the diet and allergies of a child or guest', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(sv, contains('**Barns och gästers matprofiler'));
    expect(sv, contains('kan säga något om personens hälsa eller tro'));
    expect(sv, contains('raderas allergierna och kostvalen direkt'));
    expect(en, contains("**Children's and guests' diner profiles"));
    expect(en, contains("about the person's health or beliefs"));
    expect(en, contains('dietary choices are then deleted at once'));
  });

  test('the policy lets only a child have allergies in a food profile', () {
    final sv = File('assets/legal/privacy_policy_sv.md').readAsStringSync();
    final en = File('assets/legal/privacy_policy_en.md').readAsStringSync();

    expect(sv, contains('Allergier och kostval kan du bara ange för ett barn'));
    expect(sv, contains('En vuxen delar sina allergier från sitt eget konto'));
    expect(sv, isNot(contains('barns eller en gästs')));
    expect(en, contains('can be entered for a child only'));
    expect(en, contains('An adult shares their allergies from their own'));
    expect(en, isNot(contains("child's or guest's")));
  });

  test('the guideline version in the code is the one the guidelines carry', () {
    final code = RegExp(r"kCurrentGuidelineVersion = '([\d-]+)'").firstMatch(
      File('lib/models/social/content_report.dart').readAsStringSync(),
    );
    expect(code, isNotNull);
    for (final name in ['community_guidelines_sv', 'community_guidelines_en']) {
      expect(
        File('assets/legal/$name.md').readAsStringSync(),
        contains('\nVersion: ${code!.group(1)}\n'),
        reason: name,
      );
    }
  });

  // BUT-681: Malin's texts of 2026-12-27, published before the links go on.
  test('the legal texts say what an open recipe link does', () {
    String read(String name) =>
        File('assets/legal/$name.md').readAsStringSync();
    Map<String, dynamic> labels(String lang) =>
        jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
            as Map<String, dynamic>;
    final sv = read('privacy_policy_sv');
    final en = read('privacy_policy_en');
    final svLabels = labels('sv');
    final enLabels = labels('en');

    expect(
      sv,
      contains(
        'med ”${svLabels['recipeShareSendLink']}” eller '
        '”${svLabels['recipeCopyLink']}”. Alla som har länken kan läsa '
        'receptet på en webbsida på butlery.se, utan konto',
      ),
    );
    expect(sv, contains('med ”${svLabels['recipeLinkStop']}”. Sidan kan'));
    expect(
      en,
      contains(
        'with "${enLabels['recipeShareSendLink']}" or '
        '"${enLabels['recipeCopyLink']}". Everyone who has the link can read '
        'the recipe on a web page on butlery.se, without an account',
      ),
    );
    expect(en, contains('with "${enLabels['recipeLinkStop']}". The page may'));

    expect(sv, contains('Det gäller även när den som skapar länken är 15–17'));
    expect(en, contains('the person who creates the link is 15 to 17 years'));
    expect(sv, contains('Den som är 15–17 år kan skapa en öppen länk'));
    expect(en, contains('People aged 15 to 17 can create an open link to'));

    expect(sv, contains('i 12 månader efter beslutet i ärendet och raderas'));
    expect(en, contains('for 12 months after the decision in the case and is'));
    expect(sv, contains('| Tekniska loggar när någon öppnar en öppen länk'));
    expect(en, contains('| Technical logs when someone opens an open link'));

    expect(
      read('terms_of_service_sv'),
      contains('Du kan skapa en öppen länk till ett av dina egna recept'),
    );
    expect(
      read('terms_of_service_en'),
      contains('You can create an open link to one of your own recipes'),
    );
    expect(
      read('community_guidelines_sv'),
      contains('Ett recept bakom en öppen länk anmäler du med ”Anmäl”'),
    );
    expect(
      read('community_guidelines_en'),
      contains('You report a recipe behind an open link with "Report"'),
    );
  });

  test('the policy says how long an image check result is kept', () {
    final scans = File(
      'functions/src/storage/safe-search.ts',
    ).readAsStringSync();
    expect(
      scans,
      contains('SAFE_SEARCH_TTL_MS = 180 * 24 * 60 * 60 * 1000'),
    );
    expect(
      File('assets/legal/privacy_policy_sv.md').readAsStringSync(),
      contains(
        '| Resultat av bildkontrollen (utan bild och användar-id) | '
        'Cirka 180 dagar |',
      ),
    );
    expect(
      File('assets/legal/privacy_policy_en.md').readAsStringSync(),
      contains(
        '| Result of the image check (without the image or your user id) | '
        'About 180 days |',
      ),
    );
  });
}
