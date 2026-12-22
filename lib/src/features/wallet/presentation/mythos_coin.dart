// Mythos Live's coin, wherever a coin is drawn outside the claim screen: the
// header chip, the Your Coins sheet, a gift's price.
//
// A flat gold disc with an engraved rim and a star, in the app's warm gold.
// It replaces the stock dollar-sign icon, which read as real money rather
// than something to give. Ported from TwinDM's coin (which is orange with a
// heart, TwinDM's own mark); only the face differs.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

class MythosCoin extends StatelessWidget {
  /// Diameter in logical pixels.
  final double size;

  /// Turn about the vertical axis, in radians. 0 faces the viewer.
  final double spin;

  /// The disc. Defaults to the theme's gold.
  final Color? color;

  const MythosCoin({super.key, this.size = 16, this.spin = 0, this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _MythosCoinPainter(
          color: color ?? Theme.of(context).colorScheme.secondary,
          spin: spin,
        ),
      ),
    );
  }
}

class _MythosCoinPainter extends CustomPainter {
  final Color color;
  final double spin;

  _MythosCoinPainter({required this.color, required this.spin});

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    // Squash horizontally as it turns; never quite edge-on, so a small coin
    // does not vanish mid-flip.
    final squash = 0.12 + 0.88 * math.cos(spin).abs();
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(squash, 1);
    canvas.drawCircle(Offset.zero, r, Paint()..color = color);
    // The engraving is the darker gold the app uses for gold text, so the
    // face reads on the light theme where white on gold would not.
    final engraving = AppTheme.goldInkColor.withValues(alpha: 0.7);
    canvas.drawCircle(
      Offset.zero,
      r * 0.78,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, r * 0.08)
        ..color = engraving,
    );
    // A five-pointed star.
    final outer = r * 0.46;
    final inner = outer * 0.45;
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? outer : inner;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = Offset(radius * math.cos(a), radius * math.sin(a));
      if (i == 0) {
        star.moveTo(p.dx, p.dy);
      } else {
        star.lineTo(p.dx, p.dy);
      }
    }
    star.close();
    canvas.drawPath(star, Paint()..color = engraving);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MythosCoinPainter old) =>
      old.color != color || old.spin != spin;
}
