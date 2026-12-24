import 'package:butlery/services/recipe/original_page_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pageFor', () {
    test('an ordinary recipe page is shown, http as https', () {
      expect(
        OriginalPagePolicy.pageFor('https://www.ica.se/recept/1?a=b'),
        Uri.parse('https://www.ica.se/recept/1?a=b'),
      );
      expect(
        OriginalPagePolicy.pageFor('http://matbloggen.se/kaka'),
        Uri.parse('https://matbloggen.se/kaka'),
      );
      expect(
        OriginalPagePolicy.pageFor('https://www.xn--kttbullar-07a.se/x'),
        isNotNull,
      );
    });

    for (final address in [
      null,
      '',
      'Mormors receptbok',
      'javascript:alert(1)',
      'file:///etc/passwd',
      'intent://x#Intent;end',
      'https://',
      'https://ica.se@evil.com/recept',
      'https://ica.se:8443/recept',
      'http://ica.se:8080/recept',
      'https://localhost/recept',
      'https://router/recept',
      'https://skrivare.local/recept',
      'https://192.168.1.1/recept',
      'https://8.8.8.8/recept',
      'https://2130706433/recept',
      'https://0x7f.1/recept',
      'https://[::1]/recept',
      'https://ica.se./recept',
    ]) {
      test('refuses $address', () {
        expect(OriginalPagePolicy.pageFor(address), isNull);
      });
    }

    for (final address in [
      'https://www.tiktok.com/@a/video/1',
      'https://vm.tiktok.com/x',
      'https://www.instagram.com/p/x',
      'https://m.facebook.com/x',
      'https://www.pinterest.se/pin/1',
      'https://pinterest.co.uk/pin/1',
      'https://pin.it/x',
      'https://youtu.be/x',
      'https://www.youtube.com/watch?v=x',
    ]) {
      test('leaves $address to the site\'s own app', () {
        expect(OriginalPagePolicy.pageFor(address), isNull);
      });
    }

    test('a name that only ends like a social site is an ordinary site', () {
      expect(
        OriginalPagePolicy.pageFor('https://mintiktok.com/recept'),
        isNotNull,
      );
    });
  });

  group('a step inside the page', () {
    PageStep judge(
      OriginalPageSteps steps,
      String address, {
      bool mainFrame = true,
      bool tappedOnIphone = false,
    }) => steps.judge(
      Uri.parse(address),
      mainFrame: mainFrame,
      tappedOnIphone: tappedOnIphone,
    );

    test('to another page is allowed, to another app or a network machine '
        'refused', () {
      final steps = OriginalPageSteps();
      expect(judge(steps, 'https://ica.se/2'), isA<PageStepAllowed>());
      for (final address in [
        'intent://x',
        'market://details?id=x',
        'tel:112',
        'mailto:a@b.se',
        'https://192.168.0.1/',
        'https://www.instagram.com/x',
        'data:text/html,hej',
        'about:blank',
      ]) {
        expect(judge(steps, address), isA<PageStepRefused>(), reason: address);
      }
    });

    test('to http is tried once as https, then refused', () {
      final steps = OriginalPageSteps();
      expect(
        judge(steps, 'http://ica.se/2'),
        isA<PageStepReplaced>().having(
          (s) => s.uri,
          'uri',
          Uri.parse('https://ica.se/2'),
        ),
      );
      expect(judge(steps, 'http://ica.se/2'), isA<PageStepRefused>());
    });

    test('tapped on an iPhone is opened by the app itself', () {
      expect(
        judge(OriginalPageSteps(), 'https://ica.se/2', tappedOnIphone: true),
        isA<PageStepReplaced>(),
      );
      expect(
        judge(
          OriginalPageSteps(),
          'https://ica.se/2',
          mainFrame: false,
          tappedOnIphone: true,
        ),
        isA<PageStepReplaced>(),
        reason: 'a link to a new window is not reported as the main frame',
      );
      expect(
        judge(OriginalPageSteps(), 'https://10.0.0.1/', tappedOnIphone: true),
        isA<PageStepRefused>(),
      );
    });

    test('in a frame inside the page keeps to encrypted content', () {
      final steps = OriginalPageSteps();
      expect(
        judge(steps, 'https://annons.se/x', mainFrame: false),
        isA<PageStepAllowed>(),
      );
      expect(
        judge(steps, 'about:blank', mainFrame: false),
        isA<PageStepAllowed>(),
      );
      for (final address in ['http://annons.se/x', 'intent://x', 'file:///x']) {
        expect(
          judge(steps, address, mainFrame: false),
          isA<PageStepRefused>(),
          reason: address,
        );
      }
    });

    test('without an address is refused', () {
      expect(
        OriginalPageSteps().judge(null, mainFrame: true, tappedOnIphone: false),
        isA<PageStepRefused>(),
      );
    });
  });
}
