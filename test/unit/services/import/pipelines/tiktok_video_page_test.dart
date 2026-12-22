import 'package:butlery/services/import/pipelines/tiktok_video_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tiktok_page_fixture.dart';

void main() {
  group('read', () {
    for (final scope in [
      'webapp.reflow.video.detail',
      'webapp.video-detail',
    ]) {
      test('takes caption, author and cover from the scope $scope', () {
        final video = TikTokVideoPage.read(
          tikTokPage(tikTokItem(desc: '  Ugnspannkaka  '), scope: scope),
        );

        expect(video!.caption, 'Ugnspannkaka');
        expect(video.authorName, 'Testkocken');
        expect(video.coverUrl, 'https://cdn.example/cover.jpg');
      });
    }

    test(
      'turns the Unicode line and paragraph separators into line breaks',
      () {
        final video = TikTokVideoPage.read(
          tikTokPage(tikTokItem(desc: '3 ägg\u20285 dl mjölk\u2029salt')),
        );

        expect(video!.caption, '3 ägg\n5 dl mjölk\nsalt');
      },
    );

    test('a video without text has an empty caption and keeps its cover', () {
      final video = TikTokVideoPage.read(tikTokPage(tikTokItem(desc: '')));

      expect(video!.caption, isEmpty);
      expect(video.coverUrl, 'https://cdn.example/cover.jpg');
    });

    test('a page that holds no video reads as null', () {
      const script = '<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__">';
      final pages = {
        'no script': '<html><body>Bekräfta att du är en människa</body></html>',
        'broken JSON': '$script{"__DEFAULT_SCOPE__":</script>',
        'not an object': '$script[1, 2]</script>',
        'no itemStruct': tikTokPage(null),
        'desc is not a string': tikTokPage(tikTokItem(desc: 7)),
      };

      for (final entry in pages.entries) {
        expect(TikTokVideoPage.read(entry.value), isNull, reason: entry.key);
      }
    });
  });

  group('addressOf', () {
    test(
      'gives the https address on TikTok\'s own host, without the query',
      () {
        const cases = {
          'https://www.tiktok.com/@a/video/71?_t=8xyz&u=123':
              'https://www.tiktok.com/@a/video/71',
          'https://m.tiktok.com/v/71.html': 'https://m.tiktok.com/v/71.html',
          'https://vm.tiktok.com/ZAbc12/': 'https://vm.tiktok.com/ZAbc12/',
          'https://vt.tiktok.com/ZSxy9/': 'https://vt.tiktok.com/ZSxy9/',
          'https://www.tiktok.com/t/ZT8abc/':
              'https://www.tiktok.com/t/ZT8abc/',
          'https://www.tiktok.com/@a/photo/71':
              'https://www.tiktok.com/@a/photo/71',
          'https://www.tiktok.com/embed/71': 'https://www.tiktok.com/embed/71',
          'https://www.tiktok.com/embed/v2/71':
              'https://www.tiktok.com/embed/v2/71',
          'http://www.tiktok.com/@a/video/71':
              'https://www.tiktok.com/@a/video/71',
          'HTTPS://WWW.TikTok.com/@a/video/71':
              'https://www.tiktok.com/@a/video/71',
          'vm.tiktok.com/ZAbc12': 'https://vm.tiktok.com/ZAbc12',
          'Testa den här! https://vm.tiktok.com/ZAbc12/ så god':
              'https://vm.tiktok.com/ZAbc12/',
        };

        for (final entry in cases.entries) {
          expect(
            TikTokVideoPage.addressOf(entry.key)?.toString(),
            entry.value,
            reason: entry.key,
          );
        }
      },
    );

    test('refuses what is not a video link on TikTok', () {
      const refused = [
        '',
        'bara text',
        'https://www.tiktok.com/@testkocken',
        'https://www.tiktok.com/search?q=recept',
        'https://www.youtube.com/watch?v=abc123',
        'https://evil.example/?u=vm.tiktok.com/abc',
        'https://nottiktok.com/@a/video/1',
        'https://evil-tiktok.com/@a/video/1',
        'https://evil.example/https://tiktok.com/t/x',
        'https://tiktok.com.evil.example/@a/video/1',
      ];

      for (final input in refused) {
        expect(TikTokVideoPage.addressOf(input), isNull, reason: input);
      }
    });
  });

  test('a link right after a colon or a curly quote is found', () {
    for (final text in [
      'Kolla:https://vm.tiktok.com/abc',
      '\u201Chttps://vm.tiktok.com/abc\u201D',
    ]) {
      expect(
        '${TikTokVideoPage.addressOf(text)}',
        'https://vm.tiktok.com/abc',
        reason: text,
      );
    }
  });
}
