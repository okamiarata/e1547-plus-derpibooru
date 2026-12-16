import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Shows one of a character's images: a local file from the
/// characters folder, or a remote image (e.g. the linked
/// publication's image) through the app's image cache.
class CharacterImageView extends StatelessWidget {
  const CharacterImageView({
    super.key,
    required this.repository,
    required this.image,
    this.height,
    this.width,
    this.fit = BoxFit.cover,
    this.interactive = false,
  });

  final CharacterRepository repository;

  final CharacterImage image;

  final double? height;

  final double? width;

  final BoxFit fit;

  /// True where the image itself is content (character detail):
  /// tap opens the shared media viewer. False for avatars and
  /// card thumbnails, where the surrounding tap navigates.
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    if (image.isLocal) {
      return FutureBuilder<File?>(
        future: repository.localImageFile(image.path),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) {
            return _placeholder(context);
          }
          final Widget view = Image.file(
            file,
            height: height,
            width: width,
            fit: fit,
            // Task 14: a sized thumbnail decodes at its
            // display size, never at full resolution.
            cacheWidth: _decodeSize(context, width),
            cacheHeight: _decodeSize(context, height),
          );
          if (!interactive) return view;
          return InkWell(
            onTap: () => openMediaViewer(context, file: file, title: context.tr('Image')),
            child: view,
          );
        },
      );
    }
    // The cache manager comes from the tree, like every other
    // image in the app: the test cache manager serves no images,
    // and the real one is the app's configured cache.
    final Widget view = CachedNetworkImage(
      imageUrl: image.path,
      httpHeaders: mediaHttpHeaders(image.path),
      cacheManager: context.read<BaseCacheManager>(),
      height: height,
      width: width,
      fit: fit,
      memCacheWidth: _decodeSize(context, width),
      memCacheHeight: _decodeSize(context, height),
      placeholder: (context, url) => _placeholder(context),
      errorWidget: (context, url, error) => _placeholder(context),
    );
    if (!interactive) return view;
    return InkWell(
      onTap: () =>
          openMediaViewer(context, imageUrl: image.path, title: context.tr('Image')),
      child: view,
    );
  }

  /// Decode bound for a sized thumbnail: display size ×
  /// device pixel ratio, or null (full decode) when no size
  /// was given, as in the detail header.
  int? _decodeSize(BuildContext context, double? size) => size == null
      ? null
      : (size * MediaQuery.devicePixelRatioOf(context)).ceil();

  Widget _placeholder(BuildContext context) => Container(
    height: height,
    width: width,
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: const Icon(Icons.image_outlined, size: 48),
  );
}

/// One character's image as a circle, like a contact's avatar
/// ([ContactAvatar]): the character's main image when there is
/// one, the character's initials on a tinted circle when there
/// is not (or when the image cannot be loaded). Use it wherever
/// a character is picked — the picker rows match the contact
/// rows (circular avatar, name, type • species/franchise).
class CharacterAvatar extends StatelessWidget {
  const CharacterAvatar({
    super.key,
    required this.character,
    this.repository,
    this.radius = 20,
  });

  final StudioCharacter character;

  /// Needed to read a local image file; without it a local
  /// image falls back to the initials.
  final CharacterRepository? repository;

  final double radius;

  /// The character's initials for the avatar placeholder: the
  /// first letters of the first two words of the name — the
  /// same rule as [Contact.initials].
  String get initials {
    final List<String> words = character.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words.first[0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final CharacterImage? image = character.mainImage;
    if (image == null) return _initials(context);
    if (image.isLocal) {
      final CharacterRepository? repository = this.repository;
      if (repository == null) return _initials(context);
      return FutureBuilder<File?>(
        future: repository.localImageFile(image.path),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) return _initials(context);
          return _circle(
            context,
            Image.file(
              file,
              fit: BoxFit.cover,
              cacheWidth: _avatarDecodeSize(context),
              cacheHeight: _avatarDecodeSize(context),
            ),
          );
        },
      );
    }
    return _circle(
      context,
      CachedNetworkImage(
        imageUrl: image.path,
        httpHeaders: mediaHttpHeaders(image.path),
        fit: BoxFit.cover,
        // Task 14: an avatar decodes at avatar size.
        memCacheWidth: _avatarDecodeSize(context),
        memCacheHeight: _avatarDecodeSize(context),
        cacheManager: context.read<BaseCacheManager>(),
        placeholder: (context, url) => _initials(context),
        errorWidget: (context, url, error) => _initials(context),
      ),
    );
  }

  int _avatarDecodeSize(BuildContext context) =>
      (radius * 2 * MediaQuery.devicePixelRatioOf(context)).ceil();

  Widget _circle(BuildContext context, Widget child) => Container(
    decoration: const BoxDecoration(shape: BoxShape.circle),
    clipBehavior: Clip.antiAlias,
    width: radius * 2,
    height: radius * 2,
    child: child,
  );

  Widget _initials(BuildContext context) => Container(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Theme.of(context).colorScheme.primaryContainer,
    ),
    clipBehavior: Clip.antiAlias,
    width: radius * 2,
    height: radius * 2,
    child: Center(
      child: Text(
        initials,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: Theme.of(context).colorScheme.onPrimaryContainer,
          fontSize: radius * 0.8,
        ),
      ),
    ),
  );
}

/// The subtitle for a character row in a picker: its type,
/// then species and franchise when it has them — the same
/// "category • detail" shape as a contact row's
/// `categoryLabel • methodsSummary`.
String characterPickerSubtitle(StudioCharacter character) {
  return [
    character.type.label,
    if (character.species.isNotEmpty) character.species,
    if (character.franchise != null && character.franchise!.isNotEmpty)
      character.franchise!,
  ].join(' • ');
}
