// Which links lead to an Instagram post, and what of its page is read.

import 'package:butlery/services/import/pipelines/instagram_post_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// The page as Instagram serves it: its own words around the caption, the
/// value escaped, `property` before `content`.
String _page(String content, {String quote = '"'}) =>
    '<html lang="sv"><head><meta property="og:title" content="x">'
    '<meta property=${quote}og:description$quote content=$quote$content$quote>'
    '</head></html>';

String _wrapped(String caption) =>
    '3,599 likes, 131 comments - someuser December 17, 2020: '
    '&quot;$caption&quot;. ';

void main() {
  group('addressOf', () {
    final posts = {
      'https://www.instagram.com/p/AbC_1-2/':
          'https://www.instagram.com/p/AbC_1-2/',
      'https://www.instagram.com/reel/XYZ/':
          'https://www.instagram.com/reel/XYZ/',
      'https://www.instagram.com/reels/XYZ/':
          'https://www.instagram.com/reel/XYZ/',
      'https://www.instagram.com/tv/XYZ': 'https://www.instagram.com/tv/XYZ/',
      'https://www.instagram.com/some.user/p/ABC/':
          'https://www.instagram.com/p/ABC/',
      'https://www.instagram.com/some_user/reel/ABC/':
          'https://www.instagram.com/reel/ABC/',
      'https://instagr.am/p/ABC': 'https://www.instagram.com/p/ABC/',
      'https://WWW.Instagram.COM/p/ABC/': 'https://www.instagram.com/p/ABC/',
      'instagram.com/p/ABC': 'https://www.instagram.com/p/ABC/',
      'Kolla (https://www.instagram.com/p/ABC/). Gott!':
          'https://www.instagram.com/p/ABC/',
      'https://www.instagram.com/p/ABC/?igsh=abc123&utm_source=x':
          'https://www.instagram.com/p/ABC/',
      'http://m.instagram.com/p/ABC/': 'https://www.instagram.com/p/ABC/',
      'https://www.instagram.com/share/p/XyZ':
          'https://www.instagram.com/share/p/XyZ/',
    };

    for (final entry in posts.entries) {
      test('${entry.key} is ${entry.value}', () {
        expect('${InstagramPostPage.addressOf(entry.key)}', entry.value);
      });
    }

    for (final other in [
      'https://www.instagram.com/someuser/',
      'https://www.instagram.com/explore/tags/recept/',
      'https://www.instagram.com/stories/someuser/123/',
      'https://www.tiktok.com/@a/video/7',
      'https://notinstagram.com/p/x',
      'notinstagram.com/p/x',
      'https://evil.example/?u=instagram.com/p/x',
      'https://instagram.com.evil.example/p/x',
      '',
      'inte en länk',
    ]) {
      test('"$other" leads to no post', () {
        expect(InstagramPostPage.addressOf(other), isNull);
      });
    }
  });

  group('captionOf', () {
    test('takes the text between Instagram\'s own words', () {
      expect(
        InstagramPostPage.captionOf(_page(_wrapped('Kanelbullar till fikat'))),
        'Kanelbullar till fikat',
      );
    });

    test('keeps the lines and reads the entities', () {
      final caption = InstagramPostPage.captionOf(
        _page(
          _wrapped(
            'Bär &amp; grädde\nMormor&#39;s r&#xE5;g\n'
            'Sm&ouml;r och ägg 🥚',
          ),
        ),
      );

      expect(caption, "Bär & grädde\nMormor's råg\nSmör och ägg 🥚");
    });

    test('keeps quotes, a colon before a quote and ">" in the caption', () {
      const caption = 'Så här: &quot;lagom&quot; salt\nSteg 1 -&gt; 2 "> klart';

      expect(
        InstagramPostPage.captionOf(
          _page(_wrapped(caption.replaceAll('">', '&quot;&gt;'))),
        ),
        'Så här: "lagom" salt\nSteg 1 -> 2 "> klart',
      );
    });

    test('reads a tag with a raw ">" inside a quoted value', () {
      expect(
        InstagramPostPage.captionOf(
          _page(_wrapped('Vispa -> grädda')),
        ),
        'Vispa -> grädda',
      );
    });

    test('reads content before property and single-quoted attributes', () {
      expect(
        InstagramPostPage.captionOf(
          '<meta content="${_wrapped('Soppa')}" property="og:description">',
        ),
        'Soppa',
      );
      expect(
        InstagramPostPage.captionOf(_page(_wrapped('Gryta'), quote: "'")),
        'Gryta',
      );
    });

    final unreadable = {
      'a post without a caption': _page(
        '3 likes, 0 comments - someuser December 1, 2026',
      ),
      'a login page': '<html><head><title>Logga in</title></head></html>',
      'only the name="description" tag':
          '<meta name="description" content="${_wrapped('Paj')}">',
      'a cut description': _page(
        '1 likes, 0 comments - someuser December 1, 2026: '
        '&quot;Paj med 3 ägg och',
      ),
      'an empty caption': _page(_wrapped('  ')),
    };

    for (final entry in unreadable.entries) {
      test('${entry.key} gives nothing', () {
        expect(InstagramPostPage.captionOf(entry.value), isNull);
      });
    }
  });

  group('ownAddressOf', () {
    test('the post the page names, without the account', () {
      expect(
        InstagramPostPage.ownAddressOf(
          '<meta property="og:url" '
          'content="https://www.instagram.com/someuser/reel/ABC123/">',
        ),
        Uri.parse('https://www.instagram.com/reel/ABC123/'),
      );
    });

    test('null when the page names another kind of address, or none', () {
      expect(
        InstagramPostPage.ownAddressOf(
          '<meta property="og:url" content="https://www.instagram.com/">',
        ),
        isNull,
      );
      expect(InstagramPostPage.ownAddressOf('<html></html>'), isNull);
    });
  });

  group('isLoaded', () {
    test('is true once the description is there, caption or not', () {
      expect(InstagramPostPage.isLoaded(_page('Instagram')), isTrue);
    });

    test('is false before that', () {
      expect(
        InstagramPostPage.isLoaded(
          '<meta name="description" content="x"><div>og:description</div>',
        ),
        isFalse,
      );
    });
  });
}
