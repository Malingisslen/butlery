import 'package:butlery/services/extraction/bot_challenge_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const challenge = '''
<!DOCTYPE html><html lang="en-US"><head><title>Just a moment...</title>
<meta http-equiv="refresh" content="390">
<style>body{margin:0}</style></head>
<body><div class="main-wrapper"><noscript>Enable JavaScript and cookies to continue</noscript></div>
<script>window._cf_chl_opt={cvId:'3',cZone:'sallysbakingaddiction.com'};</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js"></script>
</body></html>''';

  group('isBotChallengePage', () {
    test('recognises a Cloudflare check page', () {
      expect(isBotChallengePage(challenge), isTrue);
    });

    test('recognises "Checking your browser"', () {
      expect(
        isBotChallengePage(
          '<html><head><title>Checking your browser</title></head>'
          '<body>Please wait</body></html>',
        ),
        isTrue,
      );
    });

    test('a recipe page that carries the check script is not a check', () {
      final recipe = '''
<html><head><title>Kladdkaka</title>
<script type="application/ld+json">{"@context":"https://schema.org","@type":"Recipe","name":"Kladdkaka"}</script>
<script>window._cf_chl_opt={};</script></head><body>${'Smält smöret. ' * 10}</body></html>''';
      expect(isBotChallengePage(recipe), isFalse);
    });

    test('a long page that merely mentions the marker is not a check', () {
      final page =
          '<html><head><title>Blogg</title></head><body>'
          '${'En lång text om bakning. ' * 100}_cf_chl_opt</body></html>';
      expect(isBotChallengePage(page), isFalse);
    });

    test('a rate-limit page without the markers is not a check', () {
      expect(
        isBotChallengePage('<html><body>429 Too Many Requests</body></html>'),
        isFalse,
      );
    });

    test('an ordinary page is not a check', () {
      expect(isBotChallengePage('<html><body>Hej</body></html>'), isFalse);
    });
  });
}
