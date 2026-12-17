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

/// §361/§382: the account's own profile image, persisted
/// per account/source in traits and painted instantly
/// (offline too) from that stored URL — never re-fetched
/// just to open Accounts. Guest shows the original white
/// hexagon placeholder adapted with an eared avatar
/// silhouette inside it; a named account with no saved
/// session/avatar yet shows the same hexagon with a
/// question mark beside it.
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

/// §382: the original white hexagon placeholder, adapted —
/// not replaced — with an avatar silhouette inside it
/// (head + shoulders, like a default profile icon): floppy
/// dog ears, cat ears with whiskers, or longer wolf ears.
/// Optional question mark beside it for a named account
/// missing its session/avatar; guests never get one.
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

  /// §483: the hexagon stays white in every theme, so the
  /// silhouette must stay dark in every theme too. The old
  /// `onSurfaceVariant` silhouette turned near-white in the
  /// dark theme and vanished into the white hexagon,
  /// leaving a blank hexagon in Accounts.
  static const Color hexagonColor = Colors.white;
  static const Color silhouetteColor = Color(0xFF4A4A57);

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
            key: const ValueKey('hexagon-avatar-placeholder'),
            painter: _EaredAvatarPainter(
              ears: ears,
              // §382/§483: the hexagon itself stays white, as
              // the original placeholder, and the silhouette
              // stays dark enough to read on white in light
              // and dark themes alike; only the inner ear
              // carries the theme accent, darkened so a pale
              // accent (yellow) still shows on white.
              hexagon: hexagonColor,
              silhouette: silhouetteColor,
              inner: Color.lerp(
                scheme.primary,
                Colors.black,
                0.38,
              )!.withValues(alpha: 0.85),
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
    required this.hexagon,
    required this.silhouette,
    required this.inner,
  });

  final IdentityAvatarEars ears;

  /// Fill of the original hexagon placeholder (white).
  final Color hexagon;

  /// Avatar silhouette painted inside the hexagon.
  final Color silhouette;
  final Color inner;

  /// Pointy-top hexagon, same proportions as the original
  /// placeholder / hexagonal loading shape.
  static Path hexagonPath(Size size) {
    final double s = size.width / 48;
    return Path()
      ..moveTo(24 * s, 2 * s)
      ..lineTo(43 * s, 13 * s)
      ..lineTo(43 * s, 35 * s)
      ..lineTo(24 * s, 46 * s)
      ..lineTo(5 * s, 35 * s)
      ..lineTo(5 * s, 13 * s)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path hex = hexagonPath(size);
    canvas.drawPath(hex, Paint()..color = hexagon);
    canvas.save();
    canvas.clipPath(hex);
    final Paint sil = Paint()..color = silhouette;
    final Paint innerPaint = Paint()..color = inner;
    // Ears first, behind the head — avatar-icon style, like
    // the examples Okami sent: silhouette head + shoulders.
    switch (ears) {
      case IdentityAvatarEars.dog:
        // Floppy ears hanging beside the head + a tail.
        for (final double side in [-1, 1]) {
          canvas.save();
          canvas.translate(w / 2 + side * w * 0.27, h * 0.40);
          canvas.rotate(side * 0.30);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: w * 0.22,
              height: h * 0.44,
            ),
            sil,
          );
          canvas.restore();
        }
        final Path tail = Path()
          ..moveTo(w * 0.78, h * 0.98)
          ..quadraticBezierTo(w * 0.92, h * 0.72, w * 0.86, h * 0.52)
          ..quadraticBezierTo(w * 0.98, h * 0.74, w * 0.94, h * 0.98)
          ..close();
        canvas.drawPath(tail, sil);
      case IdentityAvatarEars.cat:
      case IdentityAvatarEars.wolf:
        final double tall = ears == IdentityAvatarEars.wolf ? 0.30 : 0.24;
        for (final double side in [-1, 1]) {
          final double baseX = w / 2 + side * w * 0.19;
          final Path ear = Path()
            ..moveTo(baseX - side * w * 0.12, h * 0.36)
            ..lineTo(baseX + side * w * 0.03, h * (0.36 - tall))
            ..lineTo(baseX + side * w * 0.15, h * 0.38)
            ..close();
          canvas.drawPath(ear, sil);
          final Path innerEar = Path()
            ..moveTo(baseX - side * w * 0.04, h * 0.34)
            ..lineTo(baseX + side * w * 0.03, h * (0.38 - tall * 0.68))
            ..lineTo(baseX + side * w * 0.09, h * 0.36)
            ..close();
          canvas.drawPath(innerEar, innerPaint);
        }
    }
    // Head + shoulders silhouette.
    canvas.drawCircle(Offset(w / 2, h * 0.46), w * 0.235, sil);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 1.02),
        width: w * 0.72,
        height: h * 0.62,
      ),
      sil,
    );
    if (ears == IdentityAvatarEars.cat) {
      // Whiskers, as in the cat avatar example.
      final Paint whisker = Paint()
        ..color = silhouette
        ..strokeWidth = math.max(1.2, w * 0.035)
        ..strokeCap = StrokeCap.round;
      for (final double side in [-1, 1]) {
        for (int i = -1; i <= 1; i++) {
          canvas.drawLine(
            Offset(w / 2 + side * w * 0.20, h * (0.50 + i * 0.045)),
            Offset(w / 2 + side * w * 0.38, h * (0.50 + i * 0.085)),
            whisker,
          );
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EaredAvatarPainter old) =>
      ears != old.ears ||
      hexagon != old.hexagon ||
      silhouette != old.silhouette ||
      inner != old.inner;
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
                cacheKey: mediaCacheKeyForUrl(url),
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
