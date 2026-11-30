import 'package:deep_pick/deep_pick.dart';
import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';

class AccountClient {
  AccountClient({
    required this.dio,
    required this.identity,
    required this.traits,
    required this.postsService,
  });

  final Dio dio;
  final Identity identity;
  final ValueNotifier<Traits> traits;
  final PostClient postsService;

  Future<void> available() async {
    if (isPhilomenaHost(identity.host)) {
      // Philomena has no `/posts.json`; a minimal image search proves the
      // host answers with the Philomena API. With an API key, prove the
      // key itself: `my:faves` only works authenticated (anonymous it is
      // a 400), while a search with a wrong key silently falls back to
      // anonymous — so a plain search would pass with a bad key.
      final String? key = philomenaApiKey(identity.headers);
      if (key != null) {
        await dio.get(
          '/api/v1/json/search/images',
          queryParameters: {
            'per_page': 1,
            'q': 'my:faves',
            'key': key,
            if (philomenaFilterId != null) 'filter_id': philomenaFilterId,
          }.toQuery(),
        );
        return;
      }
      await dio.get(
        '/api/v1/json/search/images',
        queryParameters: {'per_page': 1}.toQuery(),
      );
      return;
    }
    await dio.head('/posts.json', queryParameters: {'limit': 1});
  }

  Future<void> push({required Traits traits, CancelToken? cancelToken}) async {
    Traits previous = this.traits.value;
    this.traits.value = traits;
    if (identity.username == null) return;
    // Philomena has no `/users/:name.json` denylist endpoint; the
    // denylist stays local for Philomena identities.
    if (isPhilomenaHost(identity.host)) return;
    try {
      if (!listEquals(previous.denylist, traits.denylist)) {
        Map<String, dynamic> body = {
          'user[blacklisted_tags]': traits.denylist.join('\n'),
        };

        await dio.put(
          '/users/${identity.username}.json',
          data: FormData.fromMap(body),
          cancelToken: cancelToken,
        );
      }
    } on DioException {
      this.traits.value = this.traits.value.copyWith(
        denylist: previous.denylist,
      );
      rethrow;
    }
  }

  Future<void> pull({CancelToken? cancelToken}) =>
      get(cancelToken: cancelToken);

  Future<Account?> get({CancelToken? cancelToken}) async {
    if (identity.username == null) return null;
    // Philomena profiles are looked up by numeric user id, not by
    // username, and the app has no account page for them yet — so
    // there is no profile/avatar to pull (and no e621 endpoint to
    // call on a Philomena host).
    if (isPhilomenaHost(identity.host)) return null;

    Account result = await dio
        .get('/users/${identity.username}.json', cancelToken: cancelToken)
        .then((response) => E621Account.fromJson(response.data));

    Post? avatar;

    if (result.avatarId != null) {
      // TODO: this shouldnt be here
      avatar = await postsService.get(
        id: result.avatarId!,
        cancelToken: cancelToken,
      );
    }

    String? avatarUrl = avatar?.file;
    if (avatar != null && result.hasCroppedAvatar && !avatar.isDeleted) {
      String? reference = avatar.file ?? avatar.sample ?? avatar.preview;
      if (reference != null) {
        avatarUrl =
            croppedAvatarUrl(
              reference: reference,
              userId: result.id,
              avatarId: avatar.id,
            ) ??
            avatarUrl;
      }
    }

    traits.value = traits.value.copyWith(
      // TODO: also store "id"
      denylist: result.blacklistedTags?.split('\n').trim() ?? [],
      // TODO: also store "perPage"
      // TODO: this shouldn't be file but sample
      avatar: avatarUrl,
    );

    return result;
  }
}

extension E621Account on Account {
  static Account fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => Account(
      id: pick('id').asIntOrThrow(),
      name: pick('name').asStringOrThrow(),
      avatarId: pick('avatar_id').asIntOrNull(),
      hasCroppedAvatar: pick('has_cropped_avatar').asBoolOrFalse(),
      blacklistedTags: pick('blacklisted_tags').asStringOrNull(),
      perPage: pick('per_page').asIntOrNull(),
    ),
  );
}
