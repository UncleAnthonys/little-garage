import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../art/town_art.dart';
import '../art/truck_art.dart';
import '../data/missions.dart';
import '../data/models.dart';
import '../motion/motion.dart';
import '../services/voice.dart';
import '../state/game_state.dart';

/// The hands-on part of a rescue: once the right vehicle has arrived, the
/// child does the job with their finger, like playing with a real toy.
///
/// - Fire: press and hold on the flames to spray water. (aim, sustained press)
/// - Tree: drag the crane hook to the tree, lift it, lower it on the grass.
///   (precise drag with weight)
/// - Rocks: drag each rock into the dump truck, counting. (drag and drop)
/// - Crowd: drag each friend onto the bus, counting. (drag and drop)
/// - Hurt: plaster on the knee, then a teddy for a cuddle. (place on target)
///
/// [fit] is where the 600 x 320 rescue scene is drawn on screen. [vehicle]
/// is where the parked vehicle (300 x 180 units, facing left) is drawn.
class JobPlay extends StatefulWidget {
  final Rescue rescue;
  final Rect fit;
  final Rect vehicle;
  final ValueChanged<double> onProgress;
  final VoidCallback onDone;

  const JobPlay({
    super.key,
    required this.rescue,
    required this.fit,
    required this.vehicle,
    required this.onProgress,
    required this.onDone,
  });

  /// What to say when the hands-on part starts.
  static String instruction(Rescue r) => switch (r) {
        Rescue.fire => 'Press and hold on the flames to spray the water!',
        Rescue.tree => 'Drag the hook down to the tree.',
        Rescue.rocks => 'Drag the rocks into the dump truck. Let\'s count them!',
        Rescue.crowd => 'Help everyone onto the bus. Let\'s count them!',
        Rescue.hurt => 'Put the plaster on the sore knee.',
        Rescue.brokenCar => 'Drag the hook to the car.',
      };

  /// Banner shown while playing.
  static String banner(Rescue r) => switch (r) {
        Rescue.fire => 'Spray the fire!',
        Rescue.tree => 'Lift the tree',
        Rescue.rocks => 'Load the rocks',
        Rescue.crowd => 'All aboard!',
        Rescue.hurt => 'Make it better',
        Rescue.brokenCar => 'Hook it up',
      };

  @override
  State<JobPlay> createState() => _JobPlayState();
}

/// Something the child can pick up and drop.
class _Item {
  final Offset home; // scene units
  final double size; // scene units
  final int kind;
  Offset pos = Offset.zero; // screen px
  Offset vel = Offset.zero;
  bool placed = false;
  Offset? slot; // where it rests once placed, screen px (set on drop)
  double gone = 0; // 0..1, shrinking into the bus
  _Item(this.home, this.size, this.kind);
}

class _JobPlayState extends State<JobPlay> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _time = 0;
  final Particles _fx = Particles();
  final math.Random _rnd = math.Random();
  bool _done = false;
  bool _ready = false;

  /// Whatever is being carried is over its drop spot: letting go now works.
  bool _over = false;

  // Hint hand after a pause.
  Timer? _hintTimer;
  bool _hint = false;

  // Pointer.
  Offset? _finger;
  int? _held; // index of the dragged item
  Offset _grab = Offset.zero;

  // Fire.
  final List<double> _flames = List.filled(5, 1.0);
  double _steamIn = 0;

  // Drag-and-drop jobs.
  final List<_Item> _items = [];
  int _placed = 0;

  // Crane hook.
  Offset _hook = Offset.zero;
  Offset _hookVel = Offset.zero;
  bool _hooked = false;
  bool _treeDown = false;
  Offset _tree = Offset.zero; // screen px, centre of the trunk
  Offset _treeVel = Offset.zero;

  double get _k => widget.fit.width / kSceneW;
  Offset _sc(Offset u) => widget.fit.topLeft + u * _k;

  /// A point on the parked vehicle, in its own units (it is drawn flipped).
  Offset _veh(Offset u) => Offset(
      widget.vehicle.left + (kSimpleW - u.dx) / kSimpleW * widget.vehicle.width,
      widget.vehicle.top + u.dy / kSimpleH * widget.vehicle.height);

  double get _tol => switch (GameScope.read(context).ageBand) {
        AgeBand.little => 1.5,
        AgeBand.middle => 1.15,
        AgeBand.big => 0.9,
      };

  @override
  void initState() {
    super.initState();
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _setUp();
      _restartHint();
    });
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _setUp() {
    switch (widget.rescue) {
      case Rescue.rocks:
        const rocks = [(250.0, 236.0, 30.0), (300.0, 230.0, 36.0), (350.0, 238.0, 28.0),
          (280.0, 200.0, 26.0), (326.0, 198.0, 24.0), (304.0, 172.0, 22.0)];
        for (final (x, y, r) in rocks) {
          _items.add(_Item(Offset(x, y), r, 0));
        }
      case Rescue.crowd:
        for (var i = 0; i < 5; i++) {
          _items.add(_Item(Offset(170 + i * 62.0, 272), 80 + (i % 2) * 8.0, i));
        }
      case Rescue.hurt:
        _items.add(_Item(const Offset(64, 140), 30, 0)); // plaster
      case Rescue.tree:
      case Rescue.brokenCar:
        _hook = _tip + Offset(0, _k * 70);
        _tree = _sc(const Offset(250, 236));
      case Rescue.fire:
        break;
    }
    for (final it in _items) {
      it.pos = _sc(it.home);
    }
    _ready = true;
  }

  void _restartHint() {
    _hintTimer?.cancel();
    _hint = false;
    _hintTimer = Timer(hintDelayFor(GameScope.read(context).ageBand), () {
      if (mounted && _finger == null && !_done) setState(() => _hint = true);
    });
  }

  Offset get _tip => _veh(const Offset(30, 6));
  Offset get _nozzle => _veh(const Offset(120, 112));

  /// Where dropped things must go.
  Rect get _target => switch (widget.rescue) {
        Rescue.rocks => Rect.fromPoints(_veh(const Offset(190, 54)), _veh(const Offset(10, 128))),
        Rescue.crowd => Rect.fromPoints(_veh(const Offset(292, 34)), _veh(const Offset(8, 148))),
        Rescue.hurt => _items.isNotEmpty && _items.first.placed
            ? Rect.fromCircle(center: _sc(const Offset(260, 222)), radius: 34 * _k)
            : Rect.fromCircle(center: _sc(const Offset(284, 256)), radius: 22 * _k),
        _ => Rect.fromLTWH(_sc(const Offset(60, 284)).dx, _sc(const Offset(60, 284)).dy, 300 * _k, 30 * _k),
      };

  // --- Input --------------------------------------------------------------

  void _down(Offset p) {
    if (_done || !_ready) return;
    _hintTimer?.cancel();
    setState(() {
      _hint = false;
      _finger = p;
    });
    if (_items.isNotEmpty) {
      for (var i = _items.length - 1; i >= 0; i--) {
        final it = _items[i];
        if (it.placed) continue;
        if (_hitRect(it).inflate(10 * _tol).contains(p)) {
          _held = i;
          _grab = it.pos - p;
          Sfx.tap();
          break;
        }
      }
    }
  }

  void _move(Offset p) {
    if (_finger == null) return;
    _finger = p;
  }

  void _up() {
    final held = _held;
    if (held != null) {
      final it = _items[held];
      if (_target.inflate(14 * _tol).contains(it.pos)) {
        _drop(it);
      } else {
        Voice.instance.say('Oops! Keep your finger on it and carry it to the glowing spot.');
      }
    }
    if (_hooked && !_treeDown && (widget.rescue == Rescue.tree)) {
      if (!_over) {
        Voice.instance.say('The tree is still on the hook. Touch the screen and carry it to the glowing grass.');
      } else {
        _treeDown = true;
        _hooked = false;
        Sfx.bump();
        _fx.sparkle(_tree, count: 18);
        _finish();
      }
    }
    _over = false;
    _held = null;
    _finger = null;
    if (!_done) _restartHint();
  }

  void _drop(_Item it) {
    it.placed = true;
    _placed++;
    Sfx.snap();
    _fx.sparkle(it.pos, count: 10, speed: 200);
    switch (widget.rescue) {
      case Rescue.rocks:
        final i = _placed - 1;
        final t = _target;
        it.slot = Offset(t.left + t.width * (0.2 + (i % 3) * 0.3), t.bottom - t.height * (0.3 + (i ~/ 3) * 0.35));
        Voice.instance.say(_count(_placed));
      case Rescue.crowd:
        it.slot = _veh(const Offset(268, 120));
        Voice.instance.say(_count(_placed));
      case Rescue.hurt:
        if (_placed == 1) {
          it.slot = _sc(const Offset(284, 256));
          Voice.instance.say('There! A plaster on the knee. Now give Ella her teddy for a cuddle.');
          final teddy = _Item(const Offset(100, 140), 34, 1)..pos = _sc(const Offset(100, 140));
          _items.add(teddy);
        } else {
          it.slot = _sc(const Offset(258, 226));
        }
      default:
        break;
    }
    widget.onProgress(_progress);
    if (_items.every((e) => e.placed) && !(widget.rescue == Rescue.hurt && _items.length < 2)) {
      _finish();
    }
  }

  String _count(int n) =>
      const ['One!', 'Two!', 'Three!', 'Four!', 'Five!', 'Six!', 'Seven!'][(n - 1).clamp(0, 6)];

  void _finish() {
    if (_done) return;
    _done = true;
    _hintTimer?.cancel();
    widget.onProgress(1);
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted) widget.onDone();
    });
  }

  double get _progress {
    switch (widget.rescue) {
      case Rescue.fire:
        return 1 - _flames.fold(0.0, (a, b) => a + b) / _flames.length;
      case Rescue.tree:
      case Rescue.brokenCar:
        return _treeDown ? 1 : (_hooked ? 0.4 : 0);
      case Rescue.hurt:
        return _placed / 2;
      default:
        return _items.isEmpty ? 0 : _placed / _items.length;
    }
  }

  Rect _hitRect(_Item it) {
    final s = it.size * _k;
    return switch (widget.rescue) {
      Rescue.crowd => Rect.fromLTWH(it.pos.dx - s * 0.3, it.pos.dy - s, s * 0.6, s),
      _ => Rect.fromCircle(center: it.pos, radius: s),
    };
  }

  // --- Simulation -----------------------------------------------------------

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    if (!mounted || !_ready) return;
    _time += dt;

    switch (widget.rescue) {
      case Rescue.fire:
        _tickFire(dt);
      case Rescue.tree:
      case Rescue.brokenCar:
        _tickHook(dt);
      default:
        _tickItems(dt);
    }
    _checkOver();
    _fx.step(dt);
    setState(() {});
  }

  /// Says "Let go!" the moment a carried thing reaches its drop spot.
  void _checkOver() {
    var over = false;
    if (_finger != null && !_done) {
      final held = _held;
      if (held != null) {
        over = _target.inflate(14 * _tol).contains(_items[held].pos);
      } else if (_hooked && !_treeDown) {
        over = _target.inflate(40 * _tol).contains(_tree);
      }
    }
    if (over && !_over) {
      Sfx.tap();
      Voice.instance.say('Let go!');
    }
    _over = over;
  }

  void _tickFire(double dt) {
    final aim = _finger;
    if (aim == null || _done) return;
    final from = _nozzle;
    final dir = aim - from;
    final dist = math.max(1.0, dir.distance);
    for (var i = 0; i < 3; i++) {
      final spread = Offset((_rnd.nextDouble() - 0.5) * 60, (_rnd.nextDouble() - 0.5) * 60);
      _fx.add(Particle(
        pos: from,
        vel: dir / dist * 760 + spread,
        radius: 4 + _rnd.nextDouble() * 3,
        grow: 4,
        life: dist / 760 + 0.05,
        color: const Color(0xFF4FC3FF),
        shape: ParticleShape.drop,
      ));
    }
    var hit = false;
    for (var i = 0; i < _flames.length; i++) {
      if (_flames[i] <= 0) continue;
      final c = _sc(Offset(230 + i * 34.0, 108));
      if ((aim - c).distance < 46 * _k * _tol + 18) {
        _flames[i] = math.max(0, _flames[i] - dt * 0.85);
        hit = true;
        if (_flames[i] == 0) Sfx.tap();
      }
    }
    _steamIn -= dt;
    if (hit && _steamIn <= 0) {
      _steamIn = 0.06;
      _fx.add(Particle(
        pos: aim,
        vel: Offset((_rnd.nextDouble() - 0.5) * 40, -70),
        radius: 6,
        grow: 26,
        life: 0.8,
        color: const Color(0xFFF1F3FB),
      ));
    }
    widget.onProgress(_progress);
    if (_flames.every((f) => f <= 0)) _finish();
  }

  /// Moves [pos] towards [want] on a spring, in small steps so it stays
  /// steady however slow the frame was. Returns the new (pos, vel).
  static (Offset, Offset) _spring(
      Offset pos, Offset vel, Offset want, double stiff, double damp, double dt) {
    var left = dt;
    while (left > 0) {
      final h = math.min(left, 1 / 240);
      vel += ((want - pos) * stiff - vel * damp) * h;
      pos += vel * h;
      left -= h;
    }
    return (pos, vel);
  }

  void _tickHook(double dt) {
    final rest = _tip + Offset(0, 70 * _k);
    final target = _finger ?? (_hooked ? _hook : rest);
    // The hook chases the finger on a spring, so it feels heavy.
    final (hook, hookVel) = _spring(_hook, _hookVel, target, 160, 14, dt);
    _hook = hook;
    _hookVel = hookVel;

    final grabPoint = _tree + Offset(0, -26 * _k);
    if (!_hooked && !_treeDown && _finger != null &&
        (_hook - grabPoint).distance < 44 * _k * _tol + 16) {
      _hooked = true;
      Sfx.snap();
      Voice.instance.say('Got it! Now lift the tree and put it on the grass.');
      widget.onProgress(_progress);
    }
    if (_hooked) {
      final (tree, treeVel) = _spring(_tree, _treeVel, _hook + Offset(0, 26 * _k), 90, 10, dt);
      _tree = tree;
      _treeVel = treeVel;
    } else if (_treeDown) {
      final (tree, treeVel) = _spring(_tree, _treeVel, _target.center, 120, 12, dt);
      _tree = tree;
      _treeVel = treeVel;
    }
  }

  void _tickItems(double dt) {
    for (var i = 0; i < _items.length; i++) {
      final it = _items[i];
      final held = _held == i && _finger != null;
      final want = held ? _finger! + _grab : (it.placed ? (it.slot ?? it.pos) : _sc(it.home));
      final stiff = held ? 900.0 : 260.0;
      final damp = held ? 55.0 : 16.0;
      final (pos, vel) = _spring(it.pos, it.vel, want, stiff, damp, dt);
      it.pos = pos;
      it.vel = vel;
      if (it.placed && widget.rescue == Rescue.crowd) it.gone = math.min(1, it.gone + dt * 2.5);
    }
  }

  // --- Drawing --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => _down(e.localPosition),
      onPointerMove: (e) => _move(e.localPosition),
      onPointerUp: (_) => _up(),
      onPointerCancel: (_) => _up(),
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _JobPainter(this))),
        if (_hint && !_done) _hintHand(),
      ]),
    );
  }

  Widget _hintHand() {
    final (from, to) = switch (widget.rescue) {
      Rescue.fire => (_sc(const Offset(260, 150)), _sc(const Offset(300, 108))),
      Rescue.tree || Rescue.brokenCar =>
        _hooked ? (_tree, _target.center) : (_hook, _tree + Offset(0, -26 * _k)),
      _ => () {
          final next = _items.where((e) => !e.placed).firstOrNull;
          return (next?.pos ?? Offset.zero, _target.center);
        }(),
    };
    final p = (math.sin(_time * 2.4) + 1) / 2;
    final at = Offset.lerp(from, to, Curves.easeInOut.transform(p))!;
    return Positioned(
      left: at.dx - 18,
      top: at.dy - 6,
      child: const IgnorePointer(
        child: Icon(Icons.touch_app_rounded,
            size: 56, color: Colors.white, shadows: [Shadow(color: kInk, blurRadius: 4)]),
      ),
    );
  }
}

class _JobPainter extends CustomPainter {
  final _JobPlayState s;
  _JobPainter(this.s);

  static final Paint _ink = Paint()
    ..color = kInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas c, Size size) {
    if (!s._ready) return;
    switch (s.widget.rescue) {
      case Rescue.fire:
        _fire(c);
      case Rescue.tree:
      case Rescue.brokenCar:
        _crane(c);
      case Rescue.rocks:
        _rocks(c);
      case Rescue.crowd:
        _crowd(c);
      case Rescue.hurt:
        _hurt(c);
    }
    s._fx.paint(c);
  }

  void _fire(Canvas c) {
    final k = s._k;
    for (var i = 0; i < s._flames.length; i++) {
      final hp = s._flames[i];
      if (hp <= 0) continue;
      final base = s._sc(Offset(230 + i * 34.0, 130));
      final h = (40 + 18 * math.sin(s._time * 9 + i * 1.7)) * k * (0.3 + 0.7 * hp);
      final w = 16 * k * (0.5 + 0.5 * hp);
      Path flame(double scale) => Path()
        ..moveTo(base.dx - w * scale, base.dy)
        ..quadraticBezierTo(base.dx - w * 1.1 * scale, base.dy - h * 0.6 * scale, base.dx, base.dy - h * scale)
        ..quadraticBezierTo(base.dx + w * 1.1 * scale, base.dy - h * 0.6 * scale, base.dx + w * scale, base.dy)
        ..close();
      final outer = flame(1);
      c.drawPath(outer, Paint()..color = const Color(0xFFFF5D2E));
      c.drawPath(outer, _ink..strokeWidth = 3);
      c.drawPath(flame(0.6), Paint()..color = const Color(0xFFFFD84A));
      _ink.strokeWidth = 3.5;
    }
    // Smoke from what is still burning.
    final burning = s._flames.where((f) => f > 0).length;
    if (burning > 0) {
      paintPuffs(c, s._sc(const Offset(300, 80)), s._time * 0.6);
    }
    // Hose from the reel to a nozzle pointing at the finger.
    final aim = s._finger;
    final reel = s._nozzle;
    if (aim != null && !s._done) {
      final dir = aim - reel;
      final n = dir / math.max(1, dir.distance);
      final tip = reel + n * 34;
      c.drawLine(reel, tip, Paint()
        ..color = kInk
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round);
      c.drawLine(reel, tip, Paint()
        ..color = const Color(0xFFE3E7F7)
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round);
    }
  }

  void _crane(Canvas c) {
    final k = s._k;
    // Drop zone on the grass.
    if (!s._treeDown) {
      final z = RRect.fromRectAndRadius(s._target, Radius.circular(14 * k));
      c.drawRRect(
          z,
          Paint()
            ..color = s._over
                ? fade(const Color(0xFF2FAE2A), 0.55)
                : fade(const Color(0xFFFFE14A), s._hooked ? 0.35 + 0.2 * math.sin(s._time * 6) : 0.18));
      c.drawRRect(
          z,
          Paint()
            ..color = fade(Colors.white, 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4);
    }
    // The tree: trunk and leaves, tipping as it swings.
    c.save();
    c.translate(s._tree.dx, s._tree.dy);
    c.rotate((s._treeVel.dx * 0.0012).clamp(-0.35, 0.35));
    final trunk = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(-20 * k, 0), width: 300 * k, height: 20 * k), Radius.circular(10 * k));
    c.drawRRect(trunk, Paint()..color = const Color(0xFF9A5E36));
    c.drawRRect(trunk, _ink);
    for (var i = 0; i < 4; i++) {
      final o = Offset((110 + i * 30.0) * k - 120 * k, (-10 - (i % 2) * 14.0) * k);
      c.drawCircle(o, 30 * k, Paint()..color = i.isEven ? const Color(0xFF4FC23F) : const Color(0xFF5ACD45));
      c.drawCircle(o, 30 * k, _ink);
    }
    c.restore();
    // Rope and hook from the crane tip.
    final tip = s._tip;
    c.drawLine(tip, s._hook, Paint()
      ..color = kInk
      ..strokeWidth = 4);
    final hookRect = Rect.fromCircle(center: s._hook + Offset(0, 12 * k), radius: 10 * k + 4);
    c.drawArc(hookRect, -0.3, math.pi + 1.2, false, Paint()
      ..color = kInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round);
    c.drawArc(hookRect, -0.3, math.pi + 1.2, false, Paint()
      ..color = const Color(0xFFFFD84A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round);
    c.drawCircle(s._hook, 7, Paint()..color = const Color(0xFFFFD84A));
    c.drawCircle(s._hook, 7, _ink);
  }

  void _rock(Canvas c, Offset at, double r) {
    c.drawCircle(
        at,
        r,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFC9CEE8), Color(0xFF8D93B5)],
          ).createShader(Rect.fromCircle(center: at, radius: r)));
    c.drawCircle(at, r, _ink);
    c.drawCircle(at + Offset(-r * 0.35, -r * 0.35), r * 0.18, Paint()..color = fade(Colors.white, 0.7));
  }

  void _rocks(Canvas c) {
    _zone(c);
    final k = s._k;
    // Placed rocks first (in the tipper), then the rest, the held one on top.
    final order = [
      for (var i = 0; i < s._items.length; i++)
        if (s._items[i].placed) i,
      for (var i = 0; i < s._items.length; i++)
        if (!s._items[i].placed && i != s._held) i,
      if (s._held != null) s._held!,
    ];
    for (final i in order) {
      final it = s._items[i];
      final r = it.size * k * (it.placed ? 0.7 : 1);
      _rock(c, it.pos, r);
    }
  }

  void _crowd(Canvas c) {
    _zone(c);
    final k = s._k;
    const shirts = [Color(0xFF4CC9F0), Color(0xFFFF6FB5), Color(0xFF8AC926), Color(0xFFFFB703), Color(0xFF9B5DE5)];
    const folk = [kit, ella, baker, farmer, granny];
    // Faces in the bus windows.
    var seat = 0;
    for (final it in s._items) {
      if (!it.placed || it.gone < 1) continue;
      final win = s._veh(Offset(260 - seat * 46.0, 72));
      paintTownsperson(c, folk[it.kind], win, 13 * k * 1.4, mood: 1);
      seat++;
    }
    for (var i = 0; i < s._items.length; i++) {
      final it = s._items[i];
      if (it.gone >= 1) continue;
      final scale = 1 - it.gone;
      c.save();
      c.translate(it.pos.dx, it.pos.dy);
      c.scale(scale);
      c.rotate((it.vel.dx * 0.0008).clamp(-0.3, 0.3));
      paintFigure(c, folk[it.kind], Offset.zero, it.size * k, mood: s._held == i ? 1 : 0.3, shirt: shirts[it.kind]);
      c.restore();
    }
  }

  void _hurt(Canvas c) {
    _zone(c);
    final k = s._k;
    // First-aid box the items come from.
    final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(s._sc(const Offset(36, 118)).dx, s._sc(const Offset(36, 118)).dy, 92 * k, 50 * k),
        Radius.circular(10 * k));
    c.drawRRect(box, Paint()..color = Colors.white);
    c.drawRRect(box, _ink);
    final cross = Paint()..color = const Color(0xFFE8392B);
    c.drawRect(Rect.fromCenter(center: box.outerRect.center + Offset(0, 8 * k), width: 8 * k, height: 22 * k), cross);
    c.drawRect(Rect.fromCenter(center: box.outerRect.center + Offset(0, 8 * k), width: 22 * k, height: 8 * k), cross);
    for (var i = 0; i < s._items.length; i++) {
      final it = s._items[i];
      c.save();
      c.translate(it.pos.dx, it.pos.dy);
      c.rotate((it.vel.dx * 0.001).clamp(-0.4, 0.4));
      if (it.kind == 0) {
        final p = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: 34 * k, height: 14 * k), Radius.circular(7 * k));
        c.drawRRect(p, Paint()..color = const Color(0xFFF5CFA0));
        c.drawRRect(p, _ink..strokeWidth = 2.5);
        c.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 12 * k, height: 9 * k),
                Radius.circular(3 * k)),
            Paint()..color = const Color(0xFFFFE6C7));
        _ink.strokeWidth = 3.5;
      } else {
        paintDriver(c, DriverKind.bear, Offset.zero, 13 * k * 1.3);
      }
      c.restore();
    }
  }

  /// The glowing place to drop things, while something is being carried.
  void _zone(Canvas c) {
    if (s._done) return;
    final glow = s._held != null ? 0.45 + 0.25 * math.sin(s._time * 8) : 0.15;
    final z = RRect.fromRectAndRadius(s._target, const Radius.circular(16));
    c.drawRRect(
        z,
        Paint()
          ..color = s._over ? fade(const Color(0xFF2FAE2A), 0.55) : fade(const Color(0xFFFFE14A), glow * 0.6));
    c.drawRRect(
        z,
        Paint()
          ..color = fade(Colors.white, glow + 0.3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);
  }

  @override
  bool shouldRepaint(covariant _JobPainter old) => true;
}
