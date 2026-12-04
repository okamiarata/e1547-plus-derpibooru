import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:provider/provider.dart';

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
  });

  final CharacterRepository repository;

  final CharacterImage image;

  final double? height;

  final double? width;

  final BoxFit fit;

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
          return Image.file(file, height: height, width: width, fit: fit);
        },
      );
    }
    // The cache manager comes from the tree, like every other
    // image in the app: the test cache manager serves no images,
    // and the real one is the app's configured cache.
    return CachedNetworkImage(
      imageUrl: image.path,
      cacheManager: context.read<BaseCacheManager>(),
      height: height,
      width: width,
      fit: fit,
      placeholder: (context, url) => _placeholder(context),
      errorWidget: (context, url, error) => _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) => Container(
    height: height,
    width: width,
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: const Icon(Icons.image_outlined, size: 48),
  );
}
