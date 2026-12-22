import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import 'truck_art.dart';

/// Where the road sits on screen, as fractions of height. Shared so the
/// truck can be placed on the lane.
class RoadLayout {
  static double top(Size s) => s.height * 0.64;
  static double height(Size s) => s.height * 0.24;
  static double lane(Size s) => top(s) + height(s) * 0.42;
}

/// Outdoor scene with parallax. [scroll] is world pixels travelled.
///
/// [rise] lifts the road at a screen x (pixels, never negative) so the road
/// can roll over hills. Without it the road is level.
class SceneryPainter extends CustomPainter {
  final double scroll;
  final bool night;
  final double Function(double screenX)? rise;
  SceneryPainter({this.scroll = 0, this.night = false, this.rise});

  static final Paint _line = Paint()
    ..color = kInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final roadTop = RoadLayout.top(s);
    final roadH = RoadLayout.height(s);
    double up(double x) => rise?.call(x) ?? 0;

    // Sky.
    c.drawRect(
        Offset.zero & s,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: night
                ? const [Color(0xFF1B1F5E), Color(0xFF3B3F9E)]
                : const [Color(0xFF4FC3FF), Color(0xFFC6EFFF)],
          ).createShader(Offset.zero & s));

    // Sun or moon.
    final orb = Offset(w * 0.84, h * 0.2);
    if (night) {
      c.drawCircle(orb, h * 0.07, Paint()..color = const Color(0xFFFFF3B0));
      c.drawCircle(orb + Offset(h * 0.03, -h * 0.015), h * 0.06,
          Paint()..color = const Color(0xFF262B78));
      final rnd = math.Random(7);
      for (var i = 0; i < 40; i++) {
        final p = Offset(rnd.nextDouble() * w, rnd.nextDouble() * h * 0.45);
        c.drawPath(starPath(p, 2 + rnd.nextDouble() * 3),
            Paint()..color = const Color(0xFFFFE066));
      }
    } else {
      c.drawCircle(orb, h * 0.1,
          Paint()
            ..color = fade(const Color(0xFFFFE066), 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18));
      c.drawCircle(orb, h * 0.07, Paint()..color = const Color(0xFFFFD84A));
    }

    // Clouds (slow parallax), white with a soft blue underside.
    if (!night) {
      final cloud = Paint()..color = Colors.white;
      final under = Paint()..color = const Color(0xFFDDF3FF);
      for (var i = 0; i < 4; i++) {
        final x = ((i * w * 0.33 - scroll * 0.05) % (w * 1.3)) - w * 0.15;
        final y = h * (0.1 + 0.07 * (i % 2));
        c.drawCircle(Offset(x, y), h * 0.035, cloud);
        c.drawCircle(Offset(x + h * 0.04, y - h * 0.02), h * 0.045, cloud);
        c.drawCircle(Offset(x + h * 0.09, y), h * 0.035, cloud);
        c.drawRRect(
            RRect.fromLTRBR(x - h * 0.03, y, x + h * 0.12, y + h * 0.03,
                Radius.circular(h * 0.015)),
            cloud);
        c.drawRRect(
            RRect.fromLTRBR(x - h * 0.015, y + h * 0.018, x + h * 0.105, y + h * 0.03,
                Radius.circular(h * 0.006)),
            under);
      }
    }

    // Far town skyline (very slow parallax).
    final towerOff = scroll * 0.12;
    final tw = h * 0.2;
    final firstTower = (towerOff / tw).floor() - 1;
    for (var i = firstTower; i < firstTower + w / tw + 3; i++) {
      final x = i * tw - towerOff;
      final th = h * (0.14 + 0.12 * (((i * 37) % 11) / 10));
      final bw = tw * (0.5 + 0.3 * (((i * 13) % 7) / 6));
      c.drawRRect(
          RRect.fromLTRBR(x, roadTop - h * 0.12 - th, x + bw, roadTop,
              const Radius.circular(5)),
          Paint()..color = night ? const Color(0xFF2E3375) : const Color(0xFFA9DDF7));
      final win = Paint()..color = night ? const Color(0xFFFFE680) : const Color(0xFFC4E9FB);
      for (var r = 0; r < 3; r++) {
        for (var q = 0; q < 2; q++) {
          c.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromLTWH(x + bw * (0.18 + q * 0.42), roadTop - h * 0.1 - th + h * (0.03 + r * 0.05),
                      bw * 0.22, h * 0.025),
                  const Radius.circular(2)),
              win);
        }
      }
    }

    // Far hills, outlined.
    final hill = Path()..moveTo(-10, roadTop + 4);
    for (var x = -10.0; x <= w + 10; x += 10) {
      final wx = x + scroll * 0.2;
      hill.lineTo(x, roadTop - h * 0.14 - math.sin(wx / 140) * h * 0.04);
    }
    hill
      ..lineTo(w + 10, roadTop + 4)
      ..close();
    c.drawPath(hill,
        Paint()..color = night ? const Color(0xFF2F6B3A) : const Color(0xFF8EE06A));
    c.drawPath(hill, _line);

    // Round trees (mid parallax).
    const spacing = 150.0;
    final treeOffset = scroll * 0.5;
    final first = (treeOffset / spacing).floor() - 1;
    for (var i = first; i < first + w / spacing + 3; i++) {
      final x = i * spacing - treeOffset;
      final tall = h * (0.16 + 0.06 * ((i * 7) % 3) / 2);
      final base = roadTop - h * 0.02;
      final green = i % 3 != 0;
      final leaf = night
          ? (green ? const Color(0xFF1E5631) : const Color(0xFF8A4B2A))
          : (green ? const Color(0xFF4FC23F) : const Color(0xFFFF9A3C));
      final trunk = RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 4, base - tall * 0.4, 8, tall * 0.4), const Radius.circular(3));
      c.drawRRect(trunk, Paint()..color = const Color(0xFF9A5E36));
      c.drawRRect(trunk, _line);
      Path blob(Offset o, double r) => Path()..addOval(Rect.fromCircle(center: o, radius: r));
      final crown = Path.combine(
          PathOperation.union,
          Path.combine(PathOperation.union, blob(Offset(x, base - tall * 0.62), tall * 0.3),
              blob(Offset(x - tall * 0.18, base - tall * 0.46), tall * 0.2)),
          blob(Offset(x + tall * 0.18, base - tall * 0.46), tall * 0.2));
      c.drawPath(crown, Paint()..color = leaf);
      c.drawPath(crown, _line);
      c.drawCircle(Offset(x - tall * 0.1, base - tall * 0.72), tall * 0.06,
          Paint()..color = fade(Colors.white, 0.45));
    }

    // A band that follows the road's rise between two flat-road heights.
    Path band(double y0, double y1) {
      final p = Path()..moveTo(-10, y0 - up(-10));
      for (var x = -10.0; x <= w + 12; x += 12) {
        p.lineTo(x, y0 - up(x));
      }
      for (var x = w + 12; x >= -10; x -= 12) {
        p.lineTo(x, y1 - up(x));
      }
      return p..close();
    }

    Path edge(double y0) {
      final p = Path()..moveTo(-10, y0 - up(-10));
      for (var x = -10.0; x <= w + 12; x += 12) {
        p.lineTo(x, y0 - up(x));
      }
      return p;
    }

    // Grass below the road reaches the bottom of the screen.
    final grass = Path()..moveTo(-10, roadTop + roadH - up(-10));
    for (var x = -10.0; x <= w + 12; x += 12) {
      grass.lineTo(x, roadTop + roadH - up(x));
    }
    grass
      ..lineTo(w + 12, h + 10)
      ..lineTo(-10, h + 10)
      ..close();
    c.drawPath(
        grass,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: night
                ? const [Color(0xFF3E7A2E), Color(0xFF2E5E22)]
                : const [Color(0xFF7BE35A), Color(0xFF3FB83A)],
          ).createShader(Rect.fromLTWH(0, roadTop + roadH, w, h - roadTop - roadH)));

    // Verge.
    c.drawPath(band(roadTop - h * 0.03, roadTop),
        Paint()..color = night ? const Color(0xFF3E7A2E) : const Color(0xFF5ACD45));

    // Road with a pale kerb and ink edge.
    c.drawPath(band(roadTop, roadTop + roadH),
        Paint()..color = night ? const Color(0xFF3F4468) : const Color(0xFF5D6487));
    c.drawPath(
        edge(roadTop + 4),
        Paint()
          ..color = night ? const Color(0xFFB7B3CC) : const Color(0xFFE9E4F2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8);
    c.drawPath(edge(roadTop - 1), _line);
    c.drawPath(edge(roadTop + roadH), _line);

    // Centre dashes, tilted to follow the slope.
    final dash = Paint()
      ..color = fade(Colors.white, night ? 0.6 : 0.95)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    const dashW = 60.0, gap = 50.0;
    final start = -(scroll % (dashW + gap));
    for (var x = start; x < w; x += dashW + gap) {
      final y = roadTop + roadH / 2;
      c.drawLine(Offset(x + 4, y - up(x + 4)), Offset(x + dashW - 4, y - up(x + dashW - 4)), dash);
    }
  }

  @override
  bool shouldRepaint(covariant SceneryPainter old) => true;
}

/// Indoor garage: purple workshop wall, window, pegboard of tools, a shelf
/// of oil cans and tyres, hanging lamps and a tiled floor.
class GaragePainter extends CustomPainter {
  const GaragePainter();

  static final Paint _line = Paint()
    ..color = kInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  static void _box(Canvas c, RRect r, Color top, Color bottom) {
    c.drawRRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, bottom],
          ).createShader(r.outerRect));
    c.drawRRect(r, _line);
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final floorY = h * 0.72;

    // Wall with panel seams and a darker skirting band.
    c.drawRect(
        Rect.fromLTWH(0, 0, w, floorY),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF7B86F2), Color(0xFF5A65D9)],
          ).createShader(Rect.fromLTWH(0, 0, w, floorY)));
    final seam = Paint()..color = const Color(0xFF6E79EA);
    for (var x = 0.0; x < w; x += w / 4) {
      c.drawRect(Rect.fromLTWH(x, 0, 6, floorY), seam);
    }
    c.drawRect(Rect.fromLTWH(0, floorY - h * 0.1, w, h * 0.1),
        Paint()..color = const Color(0xFF5059C8));

    // Window with sky and clouds.
    final win = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w * 0.5, h * 0.2), width: h * 0.38, height: h * 0.22),
        const Radius.circular(12));
    _box(c, win, const Color(0xFF4FC3FF), const Color(0xFFC6EFFF));
    final cloud = Paint()..color = Colors.white;
    c.drawCircle(win.outerRect.topLeft + Offset(h * 0.08, h * 0.07), h * 0.025, cloud);
    c.drawCircle(win.outerRect.topLeft + Offset(h * 0.11, h * 0.06), h * 0.03, cloud);
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(win.left + h * 0.055, win.top + h * 0.07, h * 0.09, h * 0.025),
            const Radius.circular(8)),
        cloud);
    c.drawLine(Offset(win.outerRect.center.dx, win.top), Offset(win.outerRect.center.dx, win.bottom), _line);
    c.drawLine(Offset(win.left, win.outerRect.center.dy), Offset(win.right, win.outerRect.center.dy), _line);
    _box(
        c,
        RRect.fromRectAndRadius(
            Rect.fromLTWH(win.left - 8, win.bottom - 2, win.width + 16, h * 0.025),
            const Radius.circular(6)),
        const Color(0xFFE3E7F7),
        const Color(0xFFAEB5D6));

    // Pegboard of tools on the left.
    final board = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.03, h * 0.26, h * 0.34, h * 0.28), const Radius.circular(12));
    _box(c, board, const Color(0xFFF2B66E), const Color(0xFFD98F45));
    final dot = Paint()..color = fade(const Color(0xFFB97534), 0.5);
    for (var y = board.top + 14; y < board.bottom - 8; y += 18) {
      for (var x = board.left + 14; x < board.right - 8; x += 18) {
        c.drawCircle(Offset(x, y), 2.4, dot);
      }
    }
    final b = board.outerRect;
    final handle = RRect.fromRectAndRadius(
        Rect.fromLTWH(b.left + b.width * 0.48, b.top + b.height * 0.15, b.width * 0.08, b.height * 0.36),
        const Radius.circular(5));
    _box(c, handle, const Color(0xFFFF6B57), const Color(0xFFE8392B));
    c.drawLine(Offset(handle.center.dx, handle.bottom), Offset(handle.center.dx, b.top + b.height * 0.78),
        _line..strokeWidth = 5);
    _line.strokeWidth = 3.5;
    final head = RRect.fromRectAndRadius(
        Rect.fromLTWH(b.left + b.width * 0.68, b.top + b.height * 0.14, b.width * 0.2, b.height * 0.12),
        const Radius.circular(5));
    _box(c, head, const Color(0xFFE3E7F7), const Color(0xFFAEB5D6));
    c.drawLine(Offset(head.center.dx, head.bottom), Offset(head.center.dx, b.top + b.height * 0.8),
        _line..strokeWidth = 6);
    _line.strokeWidth = 3.5;
    final spanner = Path()
      ..moveTo(b.left + b.width * 0.14, b.top + b.height * 0.2)
      ..lineTo(b.left + b.width * 0.36, b.top + b.height * 0.55);
    c.drawPath(spanner, Paint()
      ..color = kInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round);
    c.drawPath(spanner, Paint()
      ..color = const Color(0xFFC9CEE8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round);
    final toolbox = RRect.fromRectAndRadius(
        Rect.fromLTWH(b.left + b.width * 0.1, b.top + b.height * 0.66, b.width * 0.3, b.height * 0.2),
        const Radius.circular(6));
    _box(c, toolbox, const Color(0xFFFFD84A), const Color(0xFFFFB300));

    // Shelf with oil cans and spare tyres on the right.
    final shelfY = h * 0.34;
    final shelfL = w * 0.78, shelfW = w * 0.19;
    final cans = [
      (const Color(0xFFFF6B57), const Color(0xFFE8392B)),
      (const Color(0xFFFFD84A), const Color(0xFFFFB300)),
      (const Color(0xFF7BE35A), const Color(0xFF2FAE2A)),
      (const Color(0xFF8FE0FF), const Color(0xFF1E9BEB)),
    ];
    for (var i = 0; i < cans.length; i++) {
      final ch = h * (0.07 + 0.025 * (i % 2));
      final cw = shelfW * 0.17;
      final x = shelfL + shelfW * 0.05 + i * shelfW * 0.24;
      _box(c, RRect.fromRectAndRadius(Rect.fromLTWH(x, shelfY - ch, cw, ch), const Radius.circular(6)),
          cans[i].$1, cans[i].$2);
      c.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x + cw * 0.3, shelfY - ch - 8, cw * 0.4, 9),
              const Radius.circular(3)),
          Paint()..color = kInk);
    }
    _box(c, RRect.fromRectAndRadius(Rect.fromLTWH(shelfL, shelfY, shelfW, 12), const Radius.circular(5)),
        const Color(0xFFF2B66E), const Color(0xFFD98F45));
    final shelf2 = h * 0.5;
    for (var i = 0; i < 3; i++) {
      paintWheel(c, Offset(shelfL + shelfW * (0.18 + i * 0.32), shelf2 - h * 0.05), h * 0.05,
          WheelStyle.values[i], 0);
    }
    _box(c, RRect.fromRectAndRadius(Rect.fromLTWH(shelfL, shelf2, shelfW, 12), const Radius.circular(5)),
        const Color(0xFFF2B66E), const Color(0xFFD98F45));

    // Soften the wall decor so the game in front always reads first.
    c.drawRect(Rect.fromLTWH(0, 0, w, floorY), Paint()..color = const Color(0x4D6B76E6));

    // Hanging lamps with soft light cones.
    for (final x in [w * 0.26, w * 0.7]) {
      final beam = Path()
        ..moveTo(x - h * 0.04, h * 0.14)
        ..lineTo(x - h * 0.24, floorY)
        ..lineTo(x + h * 0.24, floorY)
        ..lineTo(x + h * 0.04, h * 0.14)
        ..close();
      c.drawPath(beam, Paint()..color = fade(Colors.white, 0.12));
      c.drawLine(Offset(x, 0), Offset(x, h * 0.1), _line);
      final shadeP = Path()
        ..moveTo(x - h * 0.05, h * 0.14)
        ..quadraticBezierTo(x, h * 0.07, x + h * 0.05, h * 0.14)
        ..close();
      c.drawPath(
          shadeP,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFA24A), Color(0xFFFF7A1A)],
            ).createShader(Rect.fromLTWH(x - h * 0.05, h * 0.07, h * 0.1, h * 0.07)));
      c.drawPath(shadeP, _line);
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(x, h * 0.145), width: h * 0.05, height: h * 0.018),
              const Radius.circular(6)),
          Paint()..color = const Color(0xFFFFF3A0));
    }

    // Floor with tile lines running towards the viewer.
    final floor = Rect.fromLTWH(0, floorY, w, h - floorY);
    c.drawRect(
        floor,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF454A8A), Color(0xFF30346A)],
          ).createShader(floor));
    final tile = Paint()
      ..color = const Color(0xFF4F5596)
      ..strokeWidth = 3;
    for (var i = -4; i <= 4; i++) {
      final top = w / 2 + i * w * 0.14;
      c.drawLine(Offset(top, floorY), Offset(w / 2 + i * w * 0.3, h), tile);
    }
    c.drawLine(Offset(0, floorY + (h - floorY) * 0.45), Offset(w, floorY + (h - floorY) * 0.45), tile);
    c.drawLine(Offset(0, floorY), Offset(w, floorY), _line..strokeWidth = 4);
    _line.strokeWidth = 3.5;
  }

  @override
  bool shouldRepaint(covariant GaragePainter old) => false;
}
