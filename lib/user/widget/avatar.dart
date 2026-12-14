import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/data/client.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_sub/flutter_sub.dart';

/// §361: the account's own profile image, persisted per
/// account/source in traits and painted instantly (offline
/// too) from that stored URL — never re-fetched just to open
/// Accounts. Guest shows an eared placeholder; a named
/// account with no saved session/avatar yet shows the same
/// placeholder with a question mark beside it.
class IdentityAvatar extends StatelessWidget {
  const IdentityAvatar(this.identity, {super.key, this.radius = 20});

  final Identity identity;
  final double radius;

  String? _fallbackUrl() {
    final String? username = identity.username?.trim();
    if (username == null || username.isEmpty) return null;
    final String? registered = authorAvatarFor(
      host: identity.host,
      username: username,
    );
    if (registered != null) return registered;
    if (isFurAffinityHost(identity.host)) {
      return furAffinityAvatarUrl(username);
    }
    if (isFListHost(identity.host)) return fListAvatarUrl(username);
    final JsonGallerySpec? spec = jsonGallerySpecForHost(identity.host);
    if (spec != null &&
        spec.artistAvatar.isNotEmpty &&
        (jsonGallerySameArtist(spec.artist, username) ||
            jsonGallerySameArtist(spec.profileArtist, username)) &&
        spec.sections.isNotEmpty) {
      return Uri.parse(
        spec.sections.first.jsonUrl,
      ).resolve(spec.artistAvatar).toString();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<TraitsClient>(
      builder: (context, client, child) => SubStream(
        create: () => client.getOrNull(identity.id).stream,
        builder: (context, snapshot) {
          final String? url = snapshot.data?.avatar ?? _fallbackUrl();
          final IdentityAvatarKind kind = identityAvatarKind(
            identity,
            avatarUrl: url,
          );
          final Widget placeholder = EaredAvatarPlaceholder(
            radius: radius,
            ears: identityAvatarEars(identity),
            question: kind == IdentityAvatarKind.signedInMissing,
            questionTop: identitySourceKind(identity) != null,
          );
          final Widget avatar = Avatar(
            url,
            radius: radius,
            fallback: placeholder,
          );
          final IdentitySourceKind? sourceKind = identitySourceKind(identity);
          if (sourceKind == null) return avatar;
          // §361 DEV/CUSTOM badge, bottom-right of the
          // profile image/placeholder (never both).
          return Stack(
            clipBehavior: Clip.none,
            children: [
              avatar,
              Positioned(
                right: -radius * 0.28,
                bottom: -radius * 0.14,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: radius * 0.22,
                    vertical: radius * 0.06,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(radius * 0.32),
                    border: Border.all(
                      color: Theme.of(context).canvasColor,
                      width: 1.2,
                    ),
                  ),
                  child: Text(
                    sourceKind.label,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: sourceKind == IdentitySourceKind.custom
                          ? radius * 0.34
                          : radius * 0.46,
                      fontWeight: FontWeight.bold,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// §361 eared placeholder character: floppy dog ears, cat
/// ears, or longer wolf ears, with an optional question mark
/// beside it for a named account missing its session/avatar.
class EaredAvatarPlaceholder extends StatelessWidget {
  const EaredAvatarPlaceholder({
    super.key,
    this.radius = 20,
    this.ears = IdentityAvatarEars.cat,
    this.question = false,
    this.questionTop = false,
  });

  final double radius;
  final IdentityAvatarEars ears;
  final bool question;
  final bool questionTop;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: radius * 2,
      height: radius * 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CustomPaint(
            size: Size.square(radius * 2),
            painter: _EaredAvatarPainter(
              ears: ears,
              background: scheme.surfaceContainerHighest,
              fur: scheme.onSurfaceVariant.withValues(alpha: 0.55),
              inner: scheme.primary.withValues(alpha: 0.45),
              face: scheme.onSurfaceVariant,
            ),
          ),
          if (question)
            Positioned(
              right: -radius * 0.18,
              top: questionTop ? -radius * 0.12 : null,
              bottom: questionTop ? null : -radius * 0.12,
              child: Container(
                width: radius * 0.82,
                height: radius * 0.82,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).canvasColor,
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  '?',
                  style: TextStyle(
                    color: scheme.onPrimary,
                    fontSize: radius * 0.62,
                    fontWeight: FontWeight.bold,
                    height: 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EaredAvatarPainter extends CustomPainter {
  const _EaredAvatarPainter({
    required this.ears,
    required this.background,
    required this.fur,
    required this.inner,
    required this.face,
  });

  final IdentityAvatarEars ears;
  final Color background;
  final Color fur;
  final Color inner;
  final Color face;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint bg = Paint()..color = background;
    canvas.drawCircle(Offset(w / 2, h / 2), w / 2, bg);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromLTWH(0, 0, w, h)));
    final Paint furPaint = Paint()..color = fur;
    final Paint innerPaint = Paint()..color = inner;
    // Ears first, behind the head.
    switch (ears) {
      case IdentityAvatarEars.dog:
        // Floppy ears hanging beside the head.
        for (final double side in [-1, 1]) {
          final double cx = w / 2 + side * w * 0.34;
          canvas.save();
          canvas.translate(cx, h * 0.42);
          canvas.rotate(side * 0.35);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: w * 0.24,
              height: h * 0.52,
            ),
            furPaint,
          );
          canvas.restore();
        }
      case IdentityAvatarEars.cat:
      case IdentityAvatarEars.wolf:
        final double tall = ears == IdentityAvatarEars.wolf ? 0.34 : 0.26;
        for (final double side in [-1, 1]) {
          final double baseX = w / 2 + side * w * 0.24;
          final Path ear = Path()
            ..moveTo(baseX - side * w * 0.13, h * 0.34)
            ..lineTo(baseX + side * w * 0.05, h * (0.34 - tall))
            ..lineTo(baseX + side * w * 0.16, h * 0.36)
            ..close();
          canvas.drawPath(ear, furPaint);
          final Path innerEar = Path()
            ..moveTo(baseX - side * w * 0.05, h * 0.32)
            ..lineTo(baseX + side * w * 0.05, h * (0.36 - tall * 0.72))
            ..lineTo(baseX + side * w * 0.10, h * 0.34)
            ..close();
          canvas.drawPath(innerEar, innerPaint);
        }
    }
    // Head + muzzle.
    canvas.drawCircle(Offset(w / 2, h * 0.58), w * 0.30, furPaint);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 0.72),
        width: w * 0.34,
        height: h * 0.24,
      ),
      Paint()..color = background.withValues(alpha: 0.75),
    );
    final Paint facePaint = Paint()..color = face;
    for (final double side in [-1, 1]) {
      canvas.drawCircle(
        Offset(w / 2 + side * w * 0.12, h * 0.54),
        math.max(1.2, w * 0.035),
        facePaint,
      );
    }
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 0.68),
        width: w * 0.11,
        height: h * 0.07,
      ),
      facePaint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EaredAvatarPainter old) =>
      ears != old.ears ||
      background != old.background ||
      fur != old.fur ||
      inner != old.inner ||
      face != old.face;
}

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.id,
    required this.userId,
    required this.hasCroppedAvatar,
    this.avatarUrl,
    this.radius = 20,
    this.onTap,
  });

  final int? id;
  final int userId;
  final bool hasCroppedAvatar;

  /// Direct avatar image URL, when the host serves one (Philomena
  /// profiles have `avatar_url`). Shown as-is, with no avatar post
  /// to load or open.
  final String? avatarUrl;
  final double radius;
  final VoidCallback? onTap;

  String? _cropped(int id, String? reference) =>
      !hasCroppedAvatar || reference == null
      ? null
      : croppedAvatarUrl(reference: reference, userId: userId, avatarId: id);

  @override
  Widget build(BuildContext context) {
    final String? avatarUrl = this.avatarUrl;
    if (avatarUrl != null) {
      return Avatar(avatarUrl, radius: radius, onTap: onTap);
    }
    final int? id = this.id;
    if (id == null) return Avatar(null, radius: radius, onTap: onTap);
    final VoidCallback open = onTap ?? () => pushPostLoadingPage(context, id);
    final Client client = context.watch<Client>();
    return QueryBuilder(
      query: client.posts.useGet(id: id),
      builder: (context, state) {
        final Post? post = state.data;
        return Avatar(
          switch (post) {
            null => null,
            final post when !post.isDeleted =>
              _cropped(id, post.sample ?? post.preview ?? post.file) ??
                  post.sample,
            final post => post.sample,
          },
          radius: radius,
          onTap: onTap ?? (post == null ? null : open),
        );
      },
    );
  }
}

class UserSummaryAvatar extends StatelessWidget {
  const UserSummaryAvatar({
    super.key,
    required this.userId,
    this.radius = 20,
    this.onTap,
  });

  final int userId;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (isSkeleton(context)) {
      return Bone.circle(size: radius * 2);
    }
    final Client client = context.watch<Client>();
    return QueryBuilder(
      query: client.users.usePartial(id: userId),
      builder: (context, state) => UserAvatar(
        id: state.data?.avatarId,
        userId: userId,
        hasCroppedAvatar: state.data?.hasCroppedAvatar ?? false,
        avatarUrl: state.data?.avatarUrl,
        radius: radius,
        onTap: onTap,
      ),
    );
  }
}

class PostAvatar extends StatelessWidget {
  const PostAvatar({
    super.key,
    required this.id,
    required this.userId,
    required this.hasCroppedAvatar,
  });

  final int? id;
  final int userId;
  final bool hasCroppedAvatar;

  @override
  Widget build(BuildContext context) {
    if (id == null) {
      return const EmptyAvatar();
    }
    return UserAvatar(
      id: id,
      userId: userId,
      hasCroppedAvatar: hasCroppedAvatar,
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(
    this.url, {
    super.key,
    this.onTap,
    this.radius = 20,
    this.fallback,
  });

  final String? url;
  final double radius;
  final VoidCallback? onTap;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) => MouseCursorRegion(
    onTap: onTap,
    child: switch (url) {
      final url? => Container(
        decoration: const BoxDecoration(shape: BoxShape.circle),
        clipBehavior: Clip.antiAlias,
        width: radius * 2,
        height: radius * 2,
        // §279: a local profile image chosen by file.
        child: url.startsWith('file://')
            ? Image.file(
                File(Uri.parse(url).toFilePath()),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) =>
                    fallback ?? EmptyAvatar(radius: radius),
              )
            : CachedNetworkImage(
                // §347 profile avatars (Pixiv pximg etc.) need
                // the same Referer/session headers as media;
                // cache key stays the bare URL.
                imageUrl: resolveMediaUrl(url),
                cacheKey: url,
                httpHeaders: mediaHttpHeaders(url),
                fit: BoxFit.cover,
                cacheManager: context.read<BaseCacheManager>(),
                placeholder: (context, url) =>
                    fallback ?? EmptyAvatar(radius: radius),
                errorWidget: (context, url, error) =>
                    fallback ?? EmptyAvatar(radius: radius),
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
              ),
      ),
      null => fallback ?? EmptyAvatar(radius: radius),
    },
  );
}

class EmptyAvatar extends StatelessWidget {
  const EmptyAvatar({super.key, this.radius = 20});

  final double radius;

  @override
  Widget build(BuildContext context) => EaredAvatarPlaceholder(radius: radius);
}
