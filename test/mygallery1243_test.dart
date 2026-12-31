import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _rejectingDio() => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.reject(
        DioException(
          requestOptions: options,
          response: Response<dynamic>(
            requestOptions: options,
            statusCode: 403,
          ),
        ),
      ),
    ),
  );

void main() {
  test('§1243 profile Uploads uploader: never falls to Home', () async {
    expect(myGalleryHasUnprovenAccountTerm('uploader:someone'), isTrue);
    expect(myGalleryHasUnprovenAccountTerm('user:someone'), isTrue);
    expect(myGalleryHasUnprovenAccountTerm('fav:someone'), isTrue);
    expect(myGalleryHasUnprovenAccountTerm('fav:me'), isFalse);
    expect(myGalleryHasUnprovenAccountTerm('artist:some_one'), isFalse);
    expect(myGalleryHasUnprovenAccountTerm(''), isFalse);
    // Rejecting Dio: an honest empty proves no Home
    // request was made for the account query.
    for (final String tags in [
      'uploader:someone',
      'user:someone',
      'fav:someone',
    ]) {
      expect(
        await myGallerySearch(
          _rejectingDio(),
          'mymangagallery.com',
          tags: tags,
        ),
        isEmpty,
      );
      expect(
        await myGallerySearch(
          _rejectingDio(),
          'myhentaigallery.com',
          tags: tags,
        ),
        isEmpty,
      );
    }
  });

  test('§1243 artist: terms resolve like tag:', () {
    expect(myGalleryArtistTerms('artist:some_one'), ['some one']);
    expect(myGalleryArtistTerms('artist:"Some One" tag:furry'), ['some one']);
    expect(myGalleryArtistTerms('uploader:someone'), isEmpty);
  });
}
