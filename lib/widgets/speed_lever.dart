import 'package:flutter/material.dart';

import '../art/truck_art.dart';

/// A big speed lever: slide up to go faster, down to slow and stop. It stays
/// where it is put, so there is no stop-start holding. The track shows the
/// zones: stop at the bottom, green for slow, orange for fast.
class SpeedLever extends StatelessWidget {
  /// 0 (stopped) to 1 (top speed).
  final double value;

  /// Where "slow" ends and "fast" begins, 0..1.
  final double slow;

  final ValueChanged<double> onChanged;

  const SpeedLever({super.key, required this.value, required this.onChanged, this.slow = 0.45});

  /// Values below this count as stopped.
  static const double stopZone = 0.1;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight;
      final knob = c.maxWidth * 0.66;
      double toValue(Offset p) => (1 - (p.dy - knob / 2) / (h - knob)).clamp(0.0, 1.0);
      void set(Offset p) {
        var v = toValue(p);
        if (v < stopZone) v = 0;
        onChanged(v);
      }

      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => set(e.localPosition),
        onPointerMove: (e) => set(e.localPosition),
        child: CustomPaint(
          painter: _LeverPainter(value, slow, knob),
          child: const SizedBox.expand(),
        ),
      );
    });
  }
}

class _LeverPainter extends CustomPainter {
  final double value, slow, knob;
  _LeverPainter(this.value, this.slow, this.knob);

  @override
  void paint(Canvas c, Size s) {
    final trackW = s.width * 0.56;
    final left = (s.width - trackW) / 2;
    final top = knob / 2, bottom = s.height - knob / 2;
    double yOf(double v) => bottom - (bottom - top) * v;
    final track = RRect.fromLTRBR(left, top - trackW / 2, left + trackW, bottom + trackW / 2, Radius.circular(trackW / 2));
    c.drawRRect(track, Paint()..color = Colors.white);
    c.save();
    c.clipRRect(track);
    c.drawRect(Rect.fromLTRB(left, yOf(1) - trackW, left + trackW, yOf(slow)), Paint()..color = const Color(0xFFFF8C42));
    c.drawRect(Rect.fromLTRB(left, yOf(slow), left + trackW, yOf(SpeedLever.stopZone)), Paint()..color = const Color(0xFF7BE35A));
    c.drawRect(Rect.fromLTRB(left, yOf(SpeedLever.stopZone), left + trackW, bottom + trackW), Paint()..color = const Color(0xFFE8392B));
    c.restore();
    c.drawRRect(track, Paint()
      ..color = kInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4);
    // Zone pictures: stop hand, walking (slow), lightning (fast).
    void icon(IconData d, double y) {
      final tp = TextPainter(
        text: TextSpan(
            text: String.fromCharCode(d.codePoint),
            style: TextStyle(fontSize: trackW * 0.62, fontFamily: d.fontFamily, package: d.fontPackage, color: Colors.white)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(s.width / 2 - tp.width / 2, y - tp.height / 2));
    }

    icon(Icons.front_hand_rounded, bottom + trackW * 0.1);
    icon(Icons.directions_walk_rounded, (yOf(slow) + yOf(SpeedLever.stopZone)) / 2);
    icon(Icons.bolt_rounded, (yOf(1) + yOf(slow)) / 2);

    // The handle.
    final ctr = Offset(s.width / 2, yOf(value));
    c.drawCircle(ctr + const Offset(0, 4), knob / 2, Paint()..color = kInk);
    c.drawCircle(
        ctr,
        knob / 2,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.45),
            colors: [Colors.white, fade(const Color(0xFFC9CEE8), 1)],
          ).createShader(Rect.fromCircle(center: ctr, radius: knob / 2)));
    c.drawCircle(ctr, knob / 2, Paint()
      ..color = kInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4);
    final grip = Paint()
      ..color = fade(kInk, 0.4)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final dy in [-8.0, 0.0, 8.0]) {
      c.drawLine(ctr + Offset(-knob * 0.22, dy), ctr + Offset(knob * 0.22, dy), grip);
    }
  }

  @override
  bool shouldRepaint(covariant _LeverPainter old) => old.value != value || old.slow != slow;
}
