import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§456/§457 Multimedia asks each source for its type', () {
    expect(
      multimediaGalleryTypeQuery('https://inkbunny.net', music: true),
      'type:music',
    );
    expect(
      multimediaGalleryTypeQuery('https://www.sofurry.com', music: true),
      'category:music',
    );
    expect(
      multimediaGalleryTypeQuery('https://www.furaffinity.net', music: true),
      'type:music',
    );
    expect(
      multimediaGalleryTypeQuery('https://inkbunny.net', music: false),
      'type:video',
    );
    expect(
      multimediaGalleryTypeQuery('https://www.sofurry.com', music: false),
      'category:video',
    );
    expect(
      multimediaGalleryTypeQuery('https://derpibooru.org', music: false),
      'animated:true',
    );
    expect(
      multimediaGalleryTypeQuery('https://e621.net', music: false),
      'filetype:webm',
    );
    expect(multimediaGalleryTypeQuery('https://bsky.app', music: false), '');
  });
}
