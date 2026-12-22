import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = 'dQw4w9WgXcQ';

  test('every link form names its video', () {
    for (final link in [
      'https://www.youtube.com/watch?v=$id',
      'https://www.youtube.com/watch?app=desktop&v=$id&t=42s',
      'https://m.youtube.com/watch?v=$id',
      'https://music.youtube.com/watch?v=$id&list=RD1',
      'http://youtube.com/shorts/$id?feature=share',
      'https://www.youtube.com/embed/$id',
      'https://www.youtube-nocookie.com/embed/$id',
      'https://www.youtube.com/live/$id?si=abc',
      'https://youtu.be/$id?si=abc',
      'HTTPS://YOUTU.BE/$id',
      'youtu.be/$id',
      ' www.youtube.com/shorts/$id ',
    ]) {
      expect(YouTubeLink.videoIdOf(link), id, reason: link);
      expect(YouTubeLink.isYouTube(link), isTrue, reason: link);
    }
  });

  test('a page without a video is still YouTube, but names none', () {
    for (final link in [
      'https://www.youtube.com/',
      'https://www.youtube.com/@kocken',
      'https://www.youtube.com/playlist?list=PL123',
      'https://www.youtube.com/watch?v=short',
      'https://www.youtube.com/watch',
      'https://youtu.be/${id}toolong',
      'https://www.youtube.com/watch?v=%E0%A4%A',
    ]) {
      expect(YouTubeLink.videoIdOf(link), isNull, reason: link);
    }
    expect(YouTubeLink.isYouTube('https://www.youtube.com/@kocken'), isTrue);
  });

  test('other sites and texts around a link are not YouTube', () {
    for (final input in [
      '',
      'pannkakor',
      'https://notyoutube.com/watch?v=$id',
      'https://youtube.com.example.se/watch?v=$id',
      'https://example.se/?u=https://youtu.be/$id',
      'Kolla https://youtu.be/$id',
      'ftp://youtube.com/watch?v=$id',
    ]) {
      expect(YouTubeLink.isYouTube(input), isFalse, reason: input);
      expect(YouTubeLink.videoIdOf(input), isNull, reason: input);
    }
  });
}
