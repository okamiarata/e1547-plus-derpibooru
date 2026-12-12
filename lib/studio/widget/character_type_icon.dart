import 'dart:math' as math;

import 'package:e1547/studio/data/character.dart';
import 'package:flutter/material.dart';

/// Horseshoe glyph for Ponysona (§157, Okami 2026-12-12).
/// Material has no horseshoe, so this is a sentinel [IconData]
/// that [CharacterTypeIcon] (and the category segmented button)
/// paint by hand instead of rendering as a font glyph.
const IconData horseshoeIcon = IconData(
  0xe001,
  fontFamily: 'FluffyHoofCustomIcons',
);

/// d20 glyph for Roleplay (§157, Okami 2026-12-12). Same
/// sentinel arrangement as [horseshoeIcon]: Material's only
/// die is the six-sided casino icon.
const IconData d20Icon = IconData(0xe002, fontFamily: 'FluffyHoofCustomIcons');

/// One distinct icon per character category (§157, Okami
/// 2026-12-12: every category had the same paw). Original,
/// Fursona and Media match the drawer (person, pets, movie);
/// Ponysona is a horseshoe and Roleplay a d20, as Okami asked.
IconData characterTypeIcon(CharacterType type) => switch (type) {
  CharacterType.oc => Icons.person,
  CharacterType.fursona => Icons.pets,
  CharacterType.ponysona => horseshoeIcon,
  CharacterType.roleplay => d20Icon,
  CharacterType.mainstream => Icons.movie,
};

/// Renders [characterTypeIcon], painting the horseshoe and
/// d20 sentinels that have no Material glyph.
class CharacterTypeIcon extends StatelessWidget {
  const CharacterTypeIcon(this.type, {super.key, this.size});

  final CharacterType type;
  final double? size;

  @override
  Widget build(BuildContext context) =>
      CharacterGlyphIcon(characterTypeIcon(type), size: size);
}

/// Renders an icon that may be one of the hand-painted
/// sentinels ([horseshoeIcon], [d20Icon]).
class CharacterGlyphIcon extends StatelessWidget {
  const CharacterGlyphIcon(this.icon, {super.key, this.size});

  final IconData icon;
  final double? size;

  @override
  Widget build(BuildContext context) {
    if (icon != horseshoeIcon && icon != d20Icon) {
      return Icon(icon, size: size);
    }
    final IconThemeData theme = IconTheme.of(context);
    final double side = size ?? theme.size ?? 24;
    return SizedBox(
      width: side,
      height: side,
      child: CustomPaint(
        painter: _GlyphPainter(
          horseshoe: icon == horseshoeIcon,
          color: theme.color ?? const Color(0xFF000000),
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({required this.horseshoe, required this.color});

  final bool horseshoe;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (horseshoe) {
      _paintHorseshoe(canvas, size);
    } else {
      _paintD20(canvas, size);
    }
  }

  void _paintHorseshoe(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height * 0.52);
    final double radius = size.shortestSide * 0.36;
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * 0.20
      ..strokeCap = StrokeCap.butt;
    // Open at the bottom: arc over the top from lower-left to
    // lower-right.
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      math.pi * 0.78,
      math.pi * 1.44,
      false,
      stroke,
    );
    // Nail holes punched through the band.
    final Paint hole = Paint()..blendMode = BlendMode.clear;
    for (int i = 0; i < 6; i++) {
      final double angle = math.pi * (0.88 + i * 0.248);
      canvas.drawCircle(
        center + Offset(math.cos(angle), math.sin(angle)) * radius,
        size.shortestSide * 0.045,
        hole,
      );
    }
    canvas.restore();
  }

  void _paintD20(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.shortestSide * 0.44;
    Offset vertex(double angle, double r) =>
        center + Offset(math.cos(angle), math.sin(angle)) * r;
    // Pointy-top hexagon outline.
    final List<Offset> corners = [
      for (int i = 0; i < 6; i++)
        vertex(-math.pi / 2 + i * math.pi / 3, radius),
    ];
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * 0.09
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(Path()..addPolygon(corners, true), stroke);
    // The front face: a triangle whose vertices point at the
    // top, lower-left and lower-right corners, with facet
    // lines out to the remaining corners.
    final List<Offset> face = [
      vertex(-math.pi / 2, radius * 0.52),
      vertex(math.pi * 5 / 6, radius * 0.52),
      vertex(math.pi / 6, radius * 0.52),
    ];
    canvas.drawPath(Path()..addPolygon(face, true), stroke);
    for (int i = 0; i < 3; i++) {
      canvas.drawLine(face[i], corners[i * 2], stroke);
      canvas.drawLine(face[i], corners[(i * 2 + 1) % 6], stroke);
      canvas.drawLine(face[(i + 1) % 3], corners[(i * 2 + 1) % 6], stroke);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.horseshoe != horseshoe || oldDelegate.color != color;
}
