import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Pixiv ugoira player in the existing viewer (Okami
/// 2026-12-11, #143419679): fetches the frame zip with the
/// identity's session and loops the frames at their served
/// delays. Tap toggles play/pause; while loading or on
/// failure the poster frame shows, never a black box.
class PixivUgoiraPlayer extends StatefulWidget {
  const PixivUgoiraPlayer({super.key, required this.post});

  final Post post;

  @override
  State<PixivUgoiraPlayer> createState() => _PixivUgoiraPlayerState();
}

class _PixivUgoiraPlayerState extends State<PixivUgoiraPlayer> {
  PixivUgoira? _ugoira;
  Object? _error;
  int _frame = 0;
  bool _playing = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PixivUgoiraPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id) {
      _timer?.cancel();
      _ugoira = null;
      _error = null;
      _frame = 0;
      _playing = true;
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final Client? client = context.read<Client?>();
    if (client == null) {
      setState(() => _error = 'No Pixiv session transport.');
      return;
    }
    try {
      final PixivUgoira ugoira = await fetchPixivUgoira(
        client.dio,
        widget.post.id,
      );
      if (!mounted) return;
      setState(() => _ugoira = ugoira);
      _schedule();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  void _schedule() {
    _timer?.cancel();
    final PixivUgoira? ugoira = _ugoira;
    if (ugoira == null || !_playing || ugoira.frames.length < 2) return;
    _timer = Timer(ugoira.frames[_frame].delay, () {
      if (!mounted) return;
      setState(() => _frame = (_frame + 1) % ugoira.frames.length);
      _schedule();
    });
  }

  void _toggle() {
    setState(() => _playing = !_playing);
    _schedule();
  }

  @override
  Widget build(BuildContext context) {
    final Post post = widget.post;
    final PixivUgoira? ugoira = _ugoira;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: ugoira == null ? null : _toggle,
      child: AspectRatio(
        aspectRatio: post.safeAspectRatio,
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            if (ugoira != null)
              Image.memory(
                ugoira.frames[_frame].bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              )
            else
              PostImageWidget(
                post: post,
                size: PostImageSize.sample,
                fit: BoxFit.contain,
                lowResCacheSize: context.watch<ImageCacheSize?>()?.size,
              ),
            if (ugoira == null && _error == null)
              const Center(child: CircularProgressIndicator()),
            if (_error != null)
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Card(
                  elevation: 0,
                  color: Colors.black54,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      'Ugoira frames could not load: $_error',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
            if (ugoira != null && !_playing)
              const Center(
                child: Icon(
                  Icons.play_circle_fill,
                  size: 64,
                  color: Colors.white70,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
