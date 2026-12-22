import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared motion toolkit: springs, particles and camera shake.
///
/// Everything here is plain maths stepped by a screen's own ticker, so the
/// game logic stays exactly as it was and only the picture gains weight,
/// bounce and follow-through.

/// A damped spring that chases a target. Overshoots and settles like a
/// real suspension or a wobbling part.
class Spring {
  double value;
  double velocity = 0;
  final double stiffness;
  final double damping;

  Spring(this.value, {this.stiffness = 180, this.damping = 13});

  /// Advances by [dt] seconds towards [target]. Large steps are split so the
  /// spring never explodes on a slow frame.
  double step(double target, double dt) {
    var left = dt;
    while (left > 0) {
      final h = math.min(left, 1 / 120);
      velocity += (stiffness * (target - value) - damping * velocity) * h;
      value += velocity * h;
      left -= h;
    }
    return value;
  }

  /// Gives the spring a shove, as from a bump or a landing.
  void kick(double v) => velocity += v;

  void snap(double v) {
    value = v;
    velocity = 0;
  }
}

/// A pendulum hanging from a moving point, such as a crane hook.
class Pendulum {
  /// Angle from straight down, in radians. Positive swings forward (+x).
  double angle = 0;
  double velocity = 0;
  final double length;
  final double damping;

  Pendulum({this.length = 60, this.damping = 1.6});

  /// [accel] is the sideways acceleration of the hanging point in px/s².
  void step(double accel, double dt, {double gravity = 1400}) {
    var left = dt;
    while (left > 0) {
      final h = math.min(left, 1 / 120);
      velocity += (-(gravity / length) * math.sin(angle) -
              (accel / length) * math.cos(angle) -
              damping * velocity) *
          h;
      angle = (angle + velocity * h).clamp(-1.2, 1.2);
      left -= h;
    }
  }
}

enum ParticleShape { puff, star, drop }

class Particle {
  Offset pos;
  Offset vel;
  double radius;
  final double grow;
  final double gravity;
  final double life;
  double age = 0;
  final Color color;
  final ParticleShape shape;
  double spin;

  Particle({
    required this.pos,
    required this.vel,
    required this.radius,
    required this.color,
    this.grow = 0,
    this.gravity = 0,
    this.life = 0.8,
    this.shape = ParticleShape.puff,
    this.spin = 0,
  });

  double get fade => (1 - age / life).clamp(0.0, 1.0);
}

/// Dust, exhaust, sparkles and splashes. Positions are in whatever space the
/// owner paints them in (usually world pixels).
class Particles {
  final List<Particle> items = [];
  final math.Random rnd = math.Random();
  final int max;

  Particles({this.max = 240});

  void add(Particle p) {
    if (items.length < max) items.add(p);
  }

  void step(double dt) {
    for (var i = items.length - 1; i >= 0; i--) {
      final p = items[i];
      p.age += dt;
      if (p.age >= p.life) {
        items.removeAt(i);
        continue;
      }
      p.vel = Offset(p.vel.dx * (1 - 1.5 * dt), p.vel.dy + p.gravity * dt);
      p.pos += p.vel * dt;
      p.radius = math.max(0.5, p.radius + p.grow * dt);
      p.spin += dt * 4;
    }
  }

  /// A ring of spinning stars, for collecting a star or finishing a job.
  void sparkle(Offset at, {int count = 14, double speed = 260, Color? color}) {
    for (var i = 0; i < count; i++) {
      final a = i / count * math.pi * 2 + rnd.nextDouble() * 0.3;
      final s = speed * (0.7 + rnd.nextDouble() * 0.5);
      add(Particle(
        pos: at,
        vel: Offset(math.cos(a), math.sin(a)) * s,
        radius: 7 + rnd.nextDouble() * 4,
        grow: -8,
        gravity: 320,
        life: 0.6,
        color: color ??
            const [Color(0xFFFFD84A), Color(0xFFFFFFFF), Color(0xFFFFB300)][i % 3],
        shape: ParticleShape.star,
      ));
    }
  }

  void paint(Canvas c) {
    for (final p in items) {
      final a = p.fade;
      switch (p.shape) {
        case ParticleShape.puff:
          c.drawCircle(p.pos, p.radius,
              Paint()..color = p.color.withAlpha((a * 0.85 * 255).round()));
          c.drawCircle(
              p.pos,
              p.radius,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = const Color(0xFF24264F).withAlpha((a * 0.28 * 255).round()));
        case ParticleShape.drop:
          c.drawCircle(p.pos, p.radius,
              Paint()..color = p.color.withAlpha((a * 255).round()));
        case ParticleShape.star:
          c.save();
          c.translate(p.pos.dx, p.pos.dy);
          c.rotate(p.spin);
          final path = Path();
          for (var i = 0; i < 10; i++) {
            final r = i.isEven ? p.radius : p.radius * 0.45;
            final ang = -math.pi / 2 + i * math.pi / 5;
            final pt = Offset(math.cos(ang), math.sin(ang)) * r;
            if (i == 0) {
              path.moveTo(pt.dx, pt.dy);
            } else {
              path.lineTo(pt.dx, pt.dy);
            }
          }
          path.close();
          c.drawPath(path, Paint()..color = p.color.withAlpha((a * 255).round()));
          c.restore();
      }
    }
  }
}

/// Short camera shake that dies away.
class Shake {
  double amount = 0;
  final math.Random _rnd = math.Random();

  void hit(double strength) => amount = math.max(amount, strength);

  void step(double dt) => amount = math.max(0, amount - dt * 30);

  Offset get offset => amount <= 0
      ? Offset.zero
      : Offset((_rnd.nextDouble() - 0.5) * amount, (_rnd.nextDouble() - 0.5) * amount);
}

/// Eases a value towards a target at a rate that does not depend on frame
/// rate. Good for camera follow.
double follow(double current, double target, double rate, double dt) =>
    current + (target - current) * (1 - math.exp(-rate * dt));

/// True when the player has asked the system to reduce motion.
bool calmMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;
