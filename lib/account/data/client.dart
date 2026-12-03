import 'package:deep_pick/deep_pick.dart';
import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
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
      final int? filterId = philomenaFilterIdForHost(identity.host);
      if (key != null) {
        await dio.get(
          '/api/v1/json/search/images',
          queryParameters: {
            'per_page': 1,
            'q': 'my:faves',
            'key': key,
            if (filterId != null) 'filter_id': filterId,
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
    if (isFurAffinityHost(identity.host)) {
      // The home page is the login form without a session, so a 200
      // says nothing about the account; the read layer itself
      // refuses unsigned requests with a plain message (see
      // PostClient._faGetDocument). A challenge response is not
      // "available" and is thrown so the resolver is offered.
      final Response response = await dio.get(
        '/',
        options: Options(responseType: ResponseType.plain),
      );
      if (isCloudflareChallenge(response)) {
        throw DioException(
          requestOptions: response.requestOptions,
          response: response,
        );
      }
      return;
    }
    if (isTwitterHost(identity.host)) {
      // Twitter is guest-only and has no account: the FxTwitter
      // proxy answers the probe instead of x.com itself (the app
      // never contacts x.com).
      await dio.get('$fxTwitterApiBase/2/trends');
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
    // FurAffinity has no per-account settings the app manages.
    if (isFurAffinityHost(identity.host)) return;
    // Twitter has no account at all: there is nothing to push.
    if (isTwitterHost(identity.host)) return;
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
    if (isPhilomenaHost(identity.host)) {
      // Philomena profiles are looked up by numeric user id, not by
      // username, so the name is resolved through the image search
      // (first upload by that user carries its id), then the profile
      // is fetched for the avatar URL. The avatar is stored in the
      // traits, which is what the drawer and the accounts list show.
      // The server-side denylist is not synced (see PHILOMENA.md).
      final int? id = await philomenaUserIdByName(
        dio,
        identity.headers,
        identity.username!,
      );
      if (id == null) return null;
      final Response response = await dio.get(
        '/api/v1/json/profiles/$id',
        queryParameters: philomenaAuthQuery(identity.headers),
        cancelToken: cancelToken,
      );
      final Map<String, dynamic> profile =
          (response.data as Map<String, dynamic>)['user']
              as Map<String, dynamic>;
      final String? avatarUrl = profile['avatar_url'] as String?;
      if (avatarUrl != null) {
        traits.value = traits.value.copyWith(avatar: avatarUrl);
      }
      return Account(
        id: id,
        name: identity.username!,
        avatarId: null,
        blacklistedTags: null,
        perPage: null,
      );
    }
    if (isFurAffinityHost(identity.host)) {
      // FurAffinity user ids are UUIDs, not integers, so the
      // account id is 0 and the username is the identity. The
      // avatar comes from the user's own page.
      final Response response = await dio.get(
        '/user/${identity.username}/',
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      final String html = response.data as String? ?? '';
      if (isCloudflareChallenge(response) || isFurAffinityChallengeHtml(html)) {
        throw DioException(
          requestOptions: response.requestOptions,
          response: response,
        );
      }
      final User user = furAffinityUserPage(
        furAffinityParseHtml(html),
        name: identity.username!,
      );
      if (user.avatarUrl != null) {
        traits.value = traits.value.copyWith(avatar: user.avatarUrl);
      }
      return Account(
        id: 0,
        name: user.name,
        avatarId: null,
        blacklistedTags: null,
        perPage: null,
      );
    }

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
