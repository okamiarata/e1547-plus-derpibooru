import 'package:e1547/client/client.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// §714: MangaDex manga id behind a post, if any.
String? mangaDexMangaIdForPost(Post post) {
  final MangaDexRef? ref = mangaDexRefForId(post.id);
  return ref?.mangaId ??
      (ref?.kind == 'manga' ? ref?.id : null) ??
      post.sources
          .map(parseMangaDexLink)
          .whereType<MangaDexLink>()
          .firstOrNull
          ?.id;
}

String? toonkotsuCodeForPost(Post post) {
  final ToonkotsuRef? ref = toonkotsuRefForId(post.id);
  if (ref != null && (ref.kind == 'manga' || ref.kind == 'pool')) {
    return ref.code;
  }
  for (final String source in post.sources) {
    final Uri? uri = Uri.tryParse(source);
    if (uri != null &&
        isToonkotsuHost(uri.host) &&
        uri.pathSegments.length >= 2 &&
        uri.pathSegments.first == 'manga') {
      return uri.pathSegments[1];
    }
  }
  return null;
}

/// §720: MangaDex has no likes (Okami 2026-12-19), so
/// the heart slot on a MangaDex manga is this Status
/// button instead; Bookmarks stays as it was. Guest
/// saves locally, signed-in syncs the Library (§714).
bool postIsMangaDexManga(BuildContext context, Post post) =>
    isMangaDexHost(context.read<Client>().identity.host) &&
    mangaDexMangaIdForPost(post) != null;

/// §720: ToonKotsu does have likes — its Library has a
/// Liked category (§714) — so its manga keep a heart
/// (Favourites = Liked) and also get the Status button.
bool postIsToonkotsuManga(BuildContext context, Post post) =>
    isToonkotsuHost(context.read<Client>().identity.host) &&
    toonkotsuCodeForPost(post) != null;

bool toonkotsuPostLiked(List<String> rows, String code) =>
    toonkotsuLibraryRows(rows).any((row) => row.code == code && row.liked);

/// Toggle the ToonKotsu Liked flag, keeping any reading
/// status the manga already has. Local Library (§714);
/// no account sync is faked.
bool toggleToonkotsuLike(BuildContext context, Post post) {
  final String? code = toonkotsuCodeForPost(post);
  if (code == null) return false;
  final Settings settings = context.read<Settings>();
  final bool liked = !toonkotsuPostLiked(
    settings.toonkotsuLibraryLocalStatuses.value,
    code,
  );
  settings.toonkotsuLibraryLocalStatuses.value = toonkotsuLibraryRowsWith(
    settings.toonkotsuLibraryLocalStatuses.value,
    code: code,
    title: post.description.split('\n').first,
    cover: post.preview ?? post.sample ?? post.file,
    liked: liked,
  );
  return liked;
}

class ToonkotsuLikeButton extends StatelessWidget {
  const ToonkotsuLikeButton({
    super.key,
    required this.post,
    this.compact = false,
  });

  final Post post;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!postIsToonkotsuManga(context, post)) {
      return const SizedBox.shrink();
    }
    final Settings settings = context.read<Settings>();
    final String code = toonkotsuCodeForPost(post)!;
    return ValueListenableBuilder<List<String>>(
      valueListenable: settings.toonkotsuLibraryLocalStatuses,
      builder: (context, rows, _) {
        final bool liked = toonkotsuPostLiked(rows, code);
        return IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: compact
              ? const BoxConstraints.tightFor(width: 36, height: 36)
              : null,
          icon: Icon(
            liked ? Icons.favorite : Icons.favorite_border,
            color: liked ? Colors.pinkAccent : null,
          ),
          tooltip: context.tr('Liked'),
          onPressed: () => toggleToonkotsuLike(context, post),
        );
      },
    );
  }
}

/// Status button for MangaDex and ToonKotsu manga
/// (§720: MangaDex instead of a heart, ToonKotsu as
/// well as its Liked heart).
class MangaDexStatusButton extends StatelessWidget {
  const MangaDexStatusButton({
    super.key,
    required this.post,
    this.compact = false,
  });

  final Post post;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!postHasMangaLibraryStatus(context, post)) {
      return const SizedBox.shrink();
    }
    return IconButton(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: compact
          ? const BoxConstraints.tightFor(width: 36, height: 36)
          : null,
      icon: const Icon(Icons.menu_book),
      tooltip: context.tr('Reading status'),
      onPressed: () => showMangaLibraryStatusPicker(context, post),
    );
  }
}

bool postHasMangaLibraryStatus(BuildContext context, Post post) {
  final String host = context.read<Client>().identity.host;
  return (isMangaDexHost(host) && mangaDexMangaIdForPost(post) != null) ||
      (isToonkotsuHost(host) && toonkotsuCodeForPost(post) != null) ||
      // §1121: sources with no verified account Library
      // route (Hanimu Manga and siblings) keep status
      // local on this device, never MangaDex copy/sync.
      isLocalMangaStatusHost(host);
}

/// Assign a Library status from any manga tile/detail.
/// Guest saves locally; signed-in syncs the account.
Future<void> showMangaLibraryStatusPicker(
  BuildContext context,
  Post post,
) async {
  final String host = context.read<Client>().identity.host;
  if (isToonkotsuHost(host)) {
    await showToonkotsuLibraryStatusPicker(context, post);
    return;
  }
  if (isLocalMangaStatusHost(host)) {
    await showLocalMangaStatusPicker(context, post);
    return;
  }
  final String? mangaId = mangaDexMangaIdForPost(post);
  if (mangaId == null) return;
  await showMangaDexLibraryStatusPicker(context, mangaId);
}

/// §720: same picker by manga id, for the manga folder
/// page (no post in hand there).
Future<void> showMangaDexLibraryStatusPicker(
  BuildContext context,
  String mangaId,
) async {
  final MangaLibraryStatus?
  status = await showModalBottomSheet<MangaLibraryStatus>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(context.tr('Reading status')),
            subtitle: Text(
              context.tr(
                'None, Reading, On Hold, Dropped, Plan to read, Completed or Re-Reading.',
              ),
            ),
          ),
          for (final MangaLibraryStatus candidate in MangaLibraryStatus.values)
            ListTile(
              leading: const Icon(Icons.menu_book),
              title: Text(context.tr(candidate.label)),
              onTap: () => Navigator.of(context).pop(candidate),
            ),
        ],
      ),
    ),
  );
  if (status == null || !context.mounted) return;
  await setMangaLibraryStatus(context, mangaId: mangaId, status: status);
}

Future<void> setMangaLibraryStatus(
  BuildContext context, {
  required String mangaId,
  required MangaLibraryStatus status,
}) async {
  final Client client = context.read<Client>();
  final Settings settings = context.read<Settings>();
  // §789: renew from the saved refresh token when
  // the access JWT aged out, so Status syncs to the
  // account instead of saving guest-local.
  final String? bearer = await mangaDexResolveBearerToken(
    client.dio,
    client.identity.headers,
  );
  // §1393: a saved cookie jar without the auth token
  // is not guest — name it, so the next log says
  // reconnect-once instead of a plain sign-in prompt.
  final bool storedNoToken =
      bearer == null &&
      !mangaDexHeadersHaveToken(client.identity.headers) &&
      hasCustomHostSession(client.identity.headers);
  Logger('MangaDexStatus').info(
    'MangaDexStatus leg outcome=${bearer == null ? 'local' : 'sync'} '
    'stored=${storedNoToken
        ? 'cookie-only'
        : bearer == null
        ? 'guest'
        : 'token'}',
  );
  try {
    if (bearer == null) {
      settings.mangaLibraryLocalStatuses.value = mangaLibraryLocalRowsWith(
        settings.mangaLibraryLocalStatuses.value,
        mangaId: mangaId,
        status: status,
      );
    } else {
      await mangaDexSetLibraryStatus(
        client.dio,
        mangaId: mangaId,
        status: status,
        bearerToken: bearer,
      );
      // §720: with the heart gone, choosing a Status is
      // also how a manga is followed for Updates (§714:
      // None = followed, no status assigned).
      await mangaDexSetFollow(
        client.dio,
        mangaId: mangaId,
        follow: true,
        bearerToken: bearer,
      );
      settings.mangaLibraryLocalStatuses.value = mangaLibraryLocalRowsWithout(
        settings.mangaLibraryLocalStatuses.value,
        mangaId: mangaId,
      );
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            bearer == null
                ? storedNoToken
                      ? 'Saved locally in ${status.label}. Your saved MangaDex session has no auth token — reconnect it once in Edit account to sync your Library.'
                      : 'Saved locally in ${status.label}. Sign in to sync your MangaDex Library.'
                : 'Moved to ${status.label}',
          ),
        ),
      ),
    );
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// ToonKotsu categories: All, Reading, Plan to read,
/// Completed, Dropped, Liked. Local until an account
/// Library route is verified; guest usable.
Future<void> showToonkotsuLibraryStatusPicker(
  BuildContext context,
  Post post,
) async {
  final String? code = toonkotsuCodeForPost(post);
  if (code == null) return;
  final ToonkotsuLibraryStatus? status =
      await showModalBottomSheet<ToonkotsuLibraryStatus>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(context.tr('Reading status')),
                subtitle: Text(
                  context.tr(
                    'All, Reading, Plan to read, Completed, Dropped or Liked.',
                  ),
                ),
              ),
              for (final ToonkotsuLibraryStatus candidate
                  in ToonkotsuLibraryStatus.values)
                ListTile(
                  leading: Icon(
                    candidate == ToonkotsuLibraryStatus.liked
                        ? Icons.favorite
                        : Icons.menu_book,
                  ),
                  title: Text(context.tr(candidate.label)),
                  onTap: () => Navigator.of(context).pop(candidate),
                ),
            ],
          ),
        ),
      );
  if (status == null || !context.mounted) return;
  setToonkotsuLibraryStatus(context, post: post, status: status);
}

void setToonkotsuLibraryStatus(
  BuildContext context, {
  required Post post,
  required ToonkotsuLibraryStatus status,
}) {
  final String? code = toonkotsuCodeForPost(post);
  if (code == null) return;
  final Settings settings = context.read<Settings>();
  settings.toonkotsuLibraryLocalStatuses.value = toonkotsuLibraryRowsWith(
    settings.toonkotsuLibraryLocalStatuses.value,
    code: code,
    title: post.description.split('\n').first,
    cover: post.preview ?? post.sample ?? post.file,
    status: status == ToonkotsuLibraryStatus.liked ? null : status,
    liked: status == ToonkotsuLibraryStatus.liked ? true : null,
  );
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(context.tr('Saved locally in ${status.label}'))),
  );
}

/// §1121: local-only status picker for Manga sources
/// with no verified account Library route. The copy
/// names the selected source and says local; no sync
/// is faked and MangaDex is never mentioned here.
Future<void> showLocalMangaStatusPicker(BuildContext context, Post post) async {
  final String host = context.read<Client>().identity.host;
  final String source = mangaSourceDisplayName(host);
  final MangaLibraryStatus? status =
      await showModalBottomSheet<MangaLibraryStatus>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(context.tr('Reading status')),
                subtitle: Text(
                  context.tr(
                    'Saved locally on this device for $source. '
                    'This source has no verified account Library sync.',
                  ),
                ),
              ),
              for (final MangaLibraryStatus candidate
                  in MangaLibraryStatus.values)
                ListTile(
                  leading: const Icon(Icons.menu_book),
                  title: Text(context.tr(candidate.label)),
                  onTap: () => Navigator.of(context).pop(candidate),
                ),
            ],
          ),
        ),
      );
  if (status == null || !context.mounted) return;
  setLocalMangaStatus(context, post: post, status: status);
}

void setLocalMangaStatus(
  BuildContext context, {
  required Post post,
  required MangaLibraryStatus status,
}) {
  final String host = context.read<Client>().identity.host;
  final Settings settings = context.read<Settings>();
  settings.mangaSourceLocalStatuses.value = mangaLocalStatusRowsWith(
    settings.mangaSourceLocalStatuses.value,
    host: host,
    post: post,
    status: status,
  );
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(context.tr('Saved locally in ${status.label}'))),
  );
}
