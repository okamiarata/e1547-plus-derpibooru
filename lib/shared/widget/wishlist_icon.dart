import 'package:flutter/material.dart';

/// §358: Wishlist is a shopping cart with a small heart —
/// never a bare heart, which reads as Favourites/like.
/// [size] is the cart size; the heart badge scales with it.
class WishlistIcon extends StatelessWidget {
  const WishlistIcon({super.key, this.size = 24, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color effective =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(Icons.shopping_cart_outlined, size: size, color: effective),
          Positioned(
            right: -size * 0.08,
            top: -size * 0.08,
            child: Icon(
              Icons.favorite,
              size: size * 0.46,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// IconData fallback for APIs that only take an [IconData]
/// (folder rows, task links): the cart alone, still never
/// the bare heart of Favourites/like.
const IconData wishlistIconData = Icons.shopping_cart_outlined;
