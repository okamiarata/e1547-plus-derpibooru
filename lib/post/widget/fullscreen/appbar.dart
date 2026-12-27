import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

class PostFullscreenAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const PostFullscreenAppBar({
    super.key,
    required this.post,
    this.isEditing = false,
  });

  final Post post;
  final bool isEditing;

  @override
  Size get preferredSize => const Size.fromHeight(defaultAppBarHeight);

  @override
  Widget build(BuildContext context) {
    // §1079 (Okami 2026-12-26 11:40 CST PC, Anikoto
    // fullscreen): «cuando se bugea se muestra con un
    // blur separado y el titulo no sale arriba y no
    // deja cerrarla» — detail fullscreen expanded the
    // bar (controls + timeline, no title row) but
    // this app bar carried only back + options, so
    // the title lived nowhere and the only X sat in
    // the bar's controls row. Video/audio fullscreen
    // is the Figma stage (§935): title/author on top
    // over the one blur, minimize (back) at the left,
    // close X at the right beside options — inside
    // the Navigator, always pressable, never under
    // the bar's modal IgnorePointer (§731/§1077).
    // Images keep the plain back + options bar.
    final bool playback =
        post.type == PostType.video || post.type == PostType.audio;
    if (!playback || isEditing) {
      return DismissFade(
        child: TransparentAppBar(
          child: DefaultAppBar(
            actions: isEditing
                ? null
                : [
                    // §1055: options sheet, no anchored menu.
                    IconButton(
                      icon: const Icon(Icons.more_vert),
                      tooltip: context.tr('Options'),
                      onPressed: () => showPostOptionsSheet(
                        context,
                        post,
                        userActions: false,
                      ),
                    ),
                  ],
          ),
        ),
      );
    }
    final PlaylistPlayback session = PlaylistPlayback.of(context);
    return DismissFade(
      child: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final PlaylistItem? item = session.item;
          final String title = item == null
              ? ''
              : cleanMediaSessionTitle(session.nowPlaying ?? item.title);
          final String artist = item?.artist ?? '';
          return TransparentAppBar(
            child: DefaultAppBar(
              showIdentitySwitcher: false,
              title: title.isEmpty
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 8),
                            ],
                          ),
                        ),
                        if (artist.isNotEmpty)
                          Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              shadows: [
                                Shadow(color: Colors.black54, blurRadius: 8),
                              ],
                            ),
                          ),
                      ],
                    ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  tooltip: context.tr('Options'),
                  onPressed: () =>
                      showPostOptionsSheet(context, post, userActions: false),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  tooltip: context.tr('Close bar'),
                  // §1079: close for real like the bar X
                  // (§731) — pause the sounding player,
                  // clear the session (no ghost audio,
                  // no resurrection) and leave
                  // fullscreen back to the detail.
                  onPressed: () {
                    if (!session.isEmbed && session.playerKey != null) {
                      try {
                        context
                            .read<VideoService>()
                            .getVideo(
                              session.playerKey!,
                              live: session.item?.isLive ?? false,
                            )
                            .pause();
                      } on Object {
                        // Clearing is still the close.
                      }
                    }
                    session.clear(userStopped: true, pauseEmbed: true);
                    Navigator.of(context).maybePop();
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
