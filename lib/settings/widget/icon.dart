import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:flutter/material.dart';

/// §362 in-app icon: predefined choice or the user's own
/// image (Android launcher stays a predefined alias).
class AppIcon extends StatelessWidget {
  const AppIcon({super.key, this.radius = 20});

  final double radius;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppIconChoice>(
    valueListenable: displayAppIcon,
    builder: (context, choice, _) => ValueListenableBuilder<String>(
      valueListenable: displayAppIconPath,
      builder: (context, path, _) {
        final Widget image = choice == AppIconChoice.custom && path.isNotEmpty
            ? Image.file(
                File(path),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    Image.asset('assets/icon/app/inapp.png'),
              )
            : Image.asset(
                choice.asset.isEmpty
                    ? 'assets/icon/app/inapp.png'
                    : choice.asset,
                fit: BoxFit.cover,
              );
        return Container(
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.light
                ? const Color(0xFF131313)
                : null,
            shape: BoxShape.circle,
          ),
          clipBehavior: Clip.antiAlias,
          width: radius * 2,
          height: radius * 2,
          child: image,
        );
      },
    ),
  );
}
