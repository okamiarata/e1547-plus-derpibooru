import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The contact's avatar as a circle, like the app's own profile
/// avatar (`Avatar`): the contact image when there is one, the
/// contact's initials on a tinted circle when there is not (or
/// when the image cannot be loaded).
class ContactAvatar extends StatelessWidget {
  const ContactAvatar({
    super.key,
    required this.contact,
    this.repository,
    this.radius = 20,
  });

  final Contact contact;

  /// Needed to read a local image file; without it a local
  /// image falls back to the initials.
  final ContactRepository? repository;

  final double radius;

  @override
  Widget build(BuildContext context) {
    final CharacterImage? image = contact.image;
    if (image == null) return _initials(context);
    if (image.isLocal) {
      final ContactRepository? repository = this.repository;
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
              // Task 14: an avatar decodes at avatar size.
              cacheWidth: _decodeSize(context),
              cacheHeight: _decodeSize(context),
            ),
          );
        },
      );
    }
    return _circle(
      context,
      CachedNetworkImage(
        imageUrl: image.path,
        fit: BoxFit.cover,
        memCacheWidth: _decodeSize(context),
        memCacheHeight: _decodeSize(context),
        cacheManager: context.read<BaseCacheManager>(),
        placeholder: (context, url) => _initials(context),
        errorWidget: (context, url, error) => _initials(context),
      ),
    );
  }

  int _decodeSize(BuildContext context) =>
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
        contact.initials,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: Theme.of(context).colorScheme.onPrimaryContainer,
          fontSize: radius * 0.8,
        ),
      ),
    ),
  );
}

/// The contact's image as a rectangular cover (for grid cards,
/// like the Custom Templates mosaic): the image filling the
/// area, or the initials avatar centered on a muted background
/// when there is no image.
class ContactImageView extends StatelessWidget {
  const ContactImageView({super.key, required this.contact, this.repository});

  final Contact contact;

  /// Needed to read a local image file; without it a local
  /// image falls back to the initials.
  final ContactRepository? repository;

  @override
  Widget build(BuildContext context) {
    final CharacterImage? image = contact.image;
    if (image == null) return _placeholder(context);
    if (image.isLocal) {
      final ContactRepository? repository = this.repository;
      if (repository == null) return _placeholder(context);
      return FutureBuilder<File?>(
        future: repository.localImageFile(image.path),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) return _placeholder(context);
          return Image.file(file, fit: BoxFit.cover);
        },
      );
    }
    return CachedNetworkImage(
      imageUrl: image.path,
      fit: BoxFit.cover,
      cacheManager: context.read<BaseCacheManager>(),
      placeholder: (context, url) => _placeholder(context),
      errorWidget: (context, url, error) => _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(child: ContactAvatar(contact: contact, radius: 32)),
  );
}
