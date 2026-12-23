import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../art/town_art.dart';
import '../art/town_map_art.dart';
import '../art/truck_art.dart';
import '../data/missions.dart';
import '../data/projects.dart';
import '../motion/motion.dart';
import '../services/voice.dart';
import '../state/game_state.dart';

/// World units for a building site: about 600 wide, 290 tall, ground at
/// y = 0, up is negative. The site sits left of centre, the working vehicle
/// drives in on the right and faces it.
const double kWorkW = 600;
const double kWorkH = 290;
const double kSiteX = -70;
const double _vs = 0.75; // vehicle box scale
const double _boxLeft = 80;
const double _boxTop = -170 * _vs;

/// Maps between screen pixels and site world units.
class WorkFrame {
  final double s;
  final Offset origin;
  WorkFrame(Size size)
      : s = math.min(size.width / kWorkW, size.height / kWorkH),
        origin = Offset(size.width / 2, size.height * 0.82);
  Offset toWorld(Offset p) => (p - origin) / s;
  Offset toScreen(Offset w) => origin + w * s;
}

/// Where the big rocks sit for the smash job, in world units: (x, y, radius).
const smashRocks = [
  (kSiteX - 26, -86.0, 30.0),
  (kSiteX + 30, -84.0, 28.0),
  (kSiteX - 60, -34.0, 34.0),
  (kSiteX + 0, -40.0, 42.0),
  (kSiteX + 60, -32.0, 32.0),
];

/// Where the digger's bucket teeth are, relative to its wrist.
const Offset bucketTipOffset = Offset(-14, 26);

/// A building site with its working vehicle. When [step] is given the child
/// operates the vehicle with their finger to do the job; otherwise the site
/// is shown as it stands after [done] steps.
class SiteWork extends StatefulWidget {
  final TownProject project;
  final int done;
  final ProjectStep? step;
  final VoidCallback? onDone;

  const SiteWork({super.key, required this.project, required this.done, this.step, this.onDone});

  @override
  State<SiteWork> createState() => _SiteWorkState();
}

class _Rock {
  final Offset home;
  final double r;
  Offset pos;
  Offset vel = Offset.zero;
  int hp = 2;
  double cool = 0;
  bool placed = false;
  Offset? slot;
  _Rock(this.home, this.r) : pos = home;
}

class _SiteWorkState extends State<SiteWork> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _time = 0;
  final Particles _fx = Particles();
  final Shake _shake = Shake();
  final math.Random _rnd = math.Random();
  WorkFrame? _frame;
  GameState? _game;

  /// A vehicle's look with the child's own paint.
  CarLook look(VehicleType v, {double? t}) =>
      CarLook(type: v, wheelTurn: _wheelTurn, t: t ?? _time, custom: _game?.vehicleColors[v]);

  bool _finished = false;
  bool _hint = false;
  Timer? _hintTimer;

  /// Vehicle sliding in (and away for the truck), world units.
  double _arrive = 0;
  double _leave = 0;
  double _wheelTurn = 0;

  Offset? _finger; // world units

  // Digger.
  Offset _wrist = const Offset(60, -40);
  Offset _wristVel = Offset.zero;
  double _bucketAngle = 0.9;
  double _bucketVel = 0;
  bool _bucketFull = false;
  double _dumping = 0;
  int _scoops = 0;
  final List<_Rock> _rocks = [];

  // Dump truck.
  double _tipper = 0;
  double _tipperVel = 0;
  double? _grabY;
  double _poured = 0;
  int? _held;
  Offset _grab = Offset.zero;

  // Mixer.
  double _turns = 0;
  double? _lastAngle;
  bool _cranking = false;
  Offset _chute = Offset.zero;
  Offset _chuteVel = Offset.zero;
  final List<double> _legs = [0, 0];

  // Crane.
  Offset _hook = Offset.zero;
  Offset _hookVel = Offset.zero;
  bool _hooked = false;
  bool _placed = false;
  Offset _load = Offset.zero; // grab point (top centre) of the load
  Offset _loadVel = Offset.zero;

  /// What is being carried is over its drop spot: letting go now works.
  bool _over = false;

  Job? get _job => widget.step?.job;
  double get _dx => (1 - Curves.easeOutCubic.transform(_arrive.clamp(0.0, 1.0))) * 460 + _leave;
  Offset _box(Offset u) => Offset(_boxLeft + _dx + u.dx * _vs, _boxTop + u.dy * _vs);

  double get _tol => switch (GameScope.read(context).ageBand) {
        AgeBand.little => 1.5,
        AgeBand.middle => 1.15,
        AgeBand.big => 0.9,
      };

  int get _scoopsNeeded => 4;

  /// Places to dig for the scoop job, world units: (centre, radius).
  List<(Offset, double)> get _digZones => switch (widget.project.id) {
        'river_bridge' => const [(Offset(kSiteX - 80, 4), 36.0), (Offset(kSiteX + 80, 4), 36.0)],
        'riverside_park' => const [
            (Offset(kSiteX - 100, -4), 46.0),
            (Offset(kSiteX, -6), 54.0),
            (Offset(kSiteX + 100, -4), 44.0)
          ],
        _ => const [(Offset(kSiteX, 4), 90.0)],
      };

  Offset get _heap => const Offset(62, -4);

  /// Where the bucket must be lifted to before it tips: up above the heap.
  Offset get _dumpSpot => _heap + const Offset(0, -70);
  Offset get _shoulder => _box(const Offset(150, 96));
  Offset get _bucketTip => _wrist + bucketTipOffset;
  List<double> get _holeX => const [kSiteX - 80, kSiteX + 80];
  Offset get _drum => _box(const Offset(104, 82));
  Offset get _chuteBase => _box(const Offset(18, 92));
  Offset get _boomBase => _box(const Offset(110, 104));
  static const double _armA = 180, _armB = 172;

  /// Telescopic crane: how high the boom tip sits above the hook, and its
  /// limits, so it always stays on screen.
  static const double _ropeDrop = 70;
  bool get _isDeck => widget.project.id == 'river_bridge';
  Offset get _loadTarget => _isDeck ? const Offset(kSiteX, -36) : const Offset(kSiteX - 45, -110);
  /// Where the load rides on the crane truck before it is hooked.
  Offset get _loadHome =>
      _isDeck ? _box(const Offset(150, 96)) + const Offset(0, -16) : _box(const Offset(170, 104)) + const Offset(0, -112);
  Rect get _tipperRect => Rect.fromPoints(_box(const Offset(10, 58)), _box(const Offset(190, 128)));

  @override
  void initState() {
    super.initState();
    if (_job == null) {
      _arrive = 1;
    } else {
      _ticker.start();
      _setUp();
      _restartHint();
    }
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _setUp() {
    switch (_job) {
      case Job.smash:
        for (final (x, y, r) in smashRocks) {
          _rocks.add(_Rock(Offset(x, y), r));
        }
      case Job.loadTruck:
        const spots = [(-90.0, -14.0), (-50.0, -18.0), (-10.0, -12.0), (30.0, -16.0), (-70.0, -40.0), (-20.0, -42.0)];
        for (final (x, y) in spots) {
          _rocks.add(_Rock(Offset(kSiteX + x, y), 15));
        }
      default:
        break;
    }
  }

  void _restartHint() {
    _hintTimer?.cancel();
    _hint = false;
    final delay = hintDelayFor(GameScope.read(context).ageBand) + const Duration(milliseconds: 1400);
    _hintTimer = Timer(delay, () {
      if (mounted && _finger == null && !_finished) setState(() => _hint = true);
    });
  }

  // --- Input --------------------------------------------------------------

  void _down(Offset screen) {
    final f = _frame;
    if (f == null || _finished || _arrive < 0.9) return;
    final p = f.toWorld(screen);
    _finger = p;
    _hintTimer?.cancel();
    _hint = false;
    switch (_job) {
      case Job.loadTruck:
        for (var i = _rocks.length - 1; i >= 0; i--) {
          final r = _rocks[i];
          if (!r.placed && (r.pos - p).distance < r.r + 16 * _tol) {
            _held = i;
            _grab = r.pos - p;
            Sfx.tap();
            break;
          }
        }
      case Job.tip:
        if (_tipperRect.inflate(60).contains(p)) _grabY = p.dy + _tipper * 150;
      case Job.pour:
        _cranking = _turns < 2 && (p - _drum).distance < 110 * _tol;
        _lastAngle = null;
      default:
        break;
    }
  }

  void _move(Offset screen) {
    final f = _frame;
    if (f == null || _finger == null) return;
    _finger = f.toWorld(screen);
  }

  void _up() {
    if (_job == Job.loadTruck && _held != null) {
      final r = _rocks[_held!];
      if (_tipperRect.inflate(20 * _tol).contains(r.pos)) {
        _over = false;
        r.placed = true;
        final n = _rocks.where((e) => e.placed).length;
        final t = _tipperRect;
        r.slot = Offset(t.left + t.width * (0.15 + ((n - 1) % 3) * 0.32),
            t.top + 4 - ((n - 1) ~/ 3) * 18 + (_rnd.nextDouble() - 0.5) * 4);
        Sfx.snap();
        _fx.sparkle(r.pos, count: 8, speed: 160);
        Voice.instance.say(const ['One!', 'Two!', 'Three!', 'Four!', 'Five!', 'Six!'][(n - 1).clamp(0, 5)]);
        if (n == _rocks.length) {
          Voice.instance.say('All loaded! Off it goes to tip them out.');
          _complete(delay: 2600);
        }
      } else {
        Voice.instance.say('Oops! Keep your finger on the rock and carry it to the truck.');
      }
    }
    if (_job == Job.lift && _hooked && !_placed) {
      if (!_over) {
        Voice.instance.say('It\'s still on the hook. Touch the screen and carry it to the glowing spot.');
      } else {
        _placed = true;
        _hooked = false;
        Sfx.bump();
        _shake.hit(5);
        _fx.sparkle(_load + const Offset(0, 10), count: 18);
        _complete();
      }
    }
    _over = false;
    _held = null;
    _grabY = null;
    _cranking = false;
    _lastAngle = null;
    _finger = null;
    if (!_finished) _restartHint();
  }

  void _complete({int delay = 1100}) {
    if (_finished) return;
    _finished = true;
    _hintTimer?.cancel();
    Future<void>.delayed(Duration(milliseconds: delay), () {
      if (mounted) widget.onDone?.call();
    });
  }

  // --- Simulation -----------------------------------------------------------

  static (Offset, Offset) _spring(Offset pos, Offset vel, Offset want, double k, double c, double dt) {
    var left = dt;
    while (left > 0) {
      final h = math.min(left, 1 / 240);
      vel += ((want - pos) * k - vel * c) * h;
      pos += vel * h;
      left -= h;
    }
    return (pos, vel);
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    if (!mounted) return;
    _time += dt;
    final wasArriving = _arrive < 1;
    _arrive = math.min(1, _arrive + dt / 1.3);
    if (wasArriving) _wheelTurn -= dt * 8 * (1 - _arrive);
    if (wasArriving && _arrive >= 1) {
      _wrist = _shoulder + const Offset(-150, 30);
      _chute = _chuteBase + const Offset(-20, 40);
      _hook = _boomBase + const Offset(-80, 40);
      _load = _loadHome;
    }
    if (_arrive >= 1) {
      switch (_job) {
        case Job.smash:
        case Job.scoop:
          _tickDigger(dt);
        case Job.loadTruck:
          _tickLoad(dt);
        case Job.tip:
          _tickTip(dt);
        case Job.pour:
          _tickPour(dt);
        case Job.lift:
          _tickLift(dt);
        case null:
          break;
      }
    }
    _checkOver();
    _shake.step(dt);
    _fx.step(dt);
    setState(() {});
  }

  /// Says "Let go!" the moment a carried thing reaches its drop spot.
  void _checkOver() {
    var over = false;
    if (_finger != null && !_finished) {
      if (_job == Job.loadTruck && _held != null) {
        over = _tipperRect.inflate(20 * _tol).contains(_rocks[_held!].pos);
      } else if (_job == Job.lift && _hooked && !_placed) {
        over = (_load - _loadTarget).distance < 46 * _tol;
      }
    }
    if (over && !_over) {
      Sfx.tap();
      Voice.instance.say('Let go!');
    }
    _over = over;
  }

  void _tickDigger(double dt) {
    final s = _shoulder;
    var want = _finger ?? (s + const Offset(-150, 30));
    // Keep the bucket within the arm's reach and not deep underground.
    const l1 = _armA, l2 = _armB;
    var d = want - s;
    final dist = d.distance.clamp(80.0, l1 + l2 - 4);
    d = d / math.max(1, d.distance) * dist;
    want = s + d;
    if (want.dy > 24) want = Offset(want.dx, 24);
    final before = _wrist;
    final (w, v) = _spring(_wrist, _wristVel, want, 220, 24, dt);
    _wrist = w;
    _wristVel = v;
    final vy = dt > 0 ? (_wrist.dy - before.dy) / dt : 0.0;

    // Bucket curls up when full, tips over when dumping.
    _dumping = math.max(0, _dumping - dt);
    final targetAngle = _dumping > 0 ? 2.3 : (_bucketFull ? -0.25 : 0.85);
    _bucketVel += ((targetAngle - _bucketAngle) * 160 - _bucketVel * 16) * dt;
    _bucketAngle += _bucketVel * dt;

    if (_job == Job.smash) {
      for (final r in _rocks) {
        r.cool = math.max(0, r.cool - dt);
        if (r.hp <= 0 || r.cool > 0) continue;
        if ((_bucketTip - r.pos).distance < r.r + 12 * _tol && vy > 200 / _tol) {
          r.hp--;
          r.cool = 0.35;
          Sfx.bump();
          _shake.hit(r.hp == 0 ? 9 : 5);
          _chips(r.pos, r.hp == 0 ? 16 : 7);
          if (r.hp == 0) {
            final left = _rocks.where((e) => e.hp > 0).length;
            if (left == 0) {
              Voice.instance.say('Smash! All the big rocks are broken up.');
              _complete();
            } else {
              Voice.instance.say(const ['Crash!', 'Smash!', 'Crunch!'][left % 3]);
            }
          }
        }
      }
      return;
    }

    // Scoop: push into the ground to fill, swing to the heap to dump.
    if (!_bucketFull && _finger != null && _dumping <= 0) {
      for (final (c, r) in _digZones) {
        if ((_bucketTip - c).distance < r * _tol) {
          _bucketFull = true;
          Sfx.bump();
          _dirt(_bucketTip, 10);
          break;
        }
      }
    } else if (_bucketFull && (_bucketTip - _dumpSpot).distance < 44 * _tol) {
      _bucketFull = false;
      _dumping = 0.55;
      _scoops++;
      Sfx.snap();
      _dirt(_bucketTip, 14, falling: true);
      if (_scoops >= _scoopsNeeded) {
        Voice.instance.say('Brilliant digging!');
        _complete();
      } else {
        Voice.instance.say(const ['One scoop!', 'Two scoops!', 'Three scoops!'][(_scoops - 1).clamp(0, 2)]);
      }
    }
  }

  void _tickLoad(double dt) {
    for (var i = 0; i < _rocks.length; i++) {
      final r = _rocks[i];
      final held = _held == i && _finger != null;
      final want = held ? _finger! + _grab : (r.placed ? r.slot! + Offset(_leave, 0) : r.home);
      final (p, v) = _spring(r.pos, r.vel, want, held ? 900 : 260, held ? 55 : 16, dt);
      r.pos = p;
      r.vel = v;
    }
    if (_finished) {
      _leave += dt * 260 * math.min(1, (_leave + 20) / 120);
      _wheelTurn += dt * 8;
      if (_rnd.nextDouble() < 0.4) {
        _fx.add(Particle(
          pos: _box(const Offset(260, 168)),
          vel: Offset(-40 - _rnd.nextDouble() * 40, -20 - _rnd.nextDouble() * 30),
          radius: 5,
          grow: 22,
          life: 0.6,
          color: const Color(0xFFEADFC9),
        ));
      }
    }
  }

  void _tickTip(double dt) {
    final g = _grabY;
    final f = _finger;
    final target = _finished
        ? 0.0
        : (g != null && f != null ? ((g - f.dy) / 150).clamp(0.0, 0.95) : _tipper * 0.995);
    _tipperVel += ((target - _tipper) * 120 - _tipperVel * 14) * dt;
    _tipper = (_tipper + _tipperVel * dt).clamp(0.0, 1.0);
    if (!_finished && _tipper > 0.3 && _poured < 1) {
      _poured = math.min(1, _poured + dt * 0.42 * (_tipper / 0.95));
      final lip = _tipperPoint(const Offset(10, 70));
      for (var i = 0; i < 2; i++) {
        _fx.add(Particle(
          pos: lip + Offset(_rnd.nextDouble() * 6, _rnd.nextDouble() * 10),
          vel: Offset(-40 - _rnd.nextDouble() * 50, 20 + _rnd.nextDouble() * 30),
          radius: 4 + _rnd.nextDouble() * 3,
          gravity: 600,
          life: 0.7,
          color: const Color(0xFFF2D7B6),
          shape: ParticleShape.drop,
        ));
      }
      if (_poured >= 1) {
        Voice.instance.say('All the sand is out!');
        Sfx.snap();
        _complete(delay: 1300);
      }
    }
  }

  /// A point on the tipper (vehicle box units) after it has tipped.
  Offset _tipperPoint(Offset u) {
    final pivot = _box(const Offset(24, 128));
    final p = _box(u) - pivot;
    final a = -_tipper;
    return pivot + Offset(p.dx * math.cos(a) - p.dy * math.sin(a), p.dx * math.sin(a) + p.dy * math.cos(a));
  }

  void _tickPour(double dt) {
    final f = _finger;
    if (_cranking && f != null && _turns < 2) {
      final a = math.atan2(f.dy - _drum.dy, f.dx - _drum.dx);
      final last = _lastAngle;
      if (last != null) {
        var d = a - last;
        if (d > math.pi) d -= 2 * math.pi;
        if (d < -math.pi) d += 2 * math.pi;
        _turns += d.abs() / (2 * math.pi);
        if (_turns >= 2) {
          _cranking = false;
          Sfx.snap();
          Voice.instance.say('Mixed! Now drag the chute over the holes to pour.');
        }
      }
      _lastAngle = a;
    }
    // The chute end follows the finger once the concrete is mixed.
    var want = _chuteBase + const Offset(-20, 40);
    if (_turns >= 2 && f != null && !_cranking) {
      var d = f - _chuteBase;
      final len = d.distance.clamp(50.0, 320.0);
      d = d / math.max(1, d.distance) * len;
      want = _chuteBase + d;
      if (want.dy < _chuteBase.dy - 30) want = Offset(want.dx, _chuteBase.dy - 30);
      if (want.dy > -30) want = Offset(want.dx, -30);
    }
    final (c, v) = _spring(_chute, _chuteVel, want, 200, 22, dt);
    _chute = c;
    _chuteVel = v;
    if (_turns >= 2 && f != null && !_cranking && !_finished) {
      for (var i = 0; i < 2; i++) {
        if (_legs[i] < 1 && (_chute.dx - _holeX[i]).abs() < 26 * _tol) {
          _legs[i] = math.min(1, _legs[i] + dt * 0.45);
          if (_legs[i] >= 1) {
            Sfx.snap();
            Voice.instance.say(_legs.every((l) => l >= 1) ? 'Both legs are full of concrete!' : 'One leg done! Now the other side.');
          }
        }
      }
      if (_rnd.nextDouble() < 0.7) {
        _fx.add(Particle(
          pos: _chute + Offset((_rnd.nextDouble() - 0.5) * 6, 4),
          vel: Offset((_rnd.nextDouble() - 0.5) * 10, 120),
          radius: 4,
          gravity: 900,
          life: 0.35,
          color: const Color(0xFFADB5BD),
          shape: ParticleShape.drop,
        ));
      }
      if (_legs.every((l) => l >= 1)) _complete();
    }
  }

  void _tickLift(double dt) {
    final base = _boomBase;
    var want = _finger ?? (_hooked ? _hook : base + const Offset(-80, 40));
    want = Offset(want.dx.clamp(base.dx - 330, base.dx + 60), want.dy.clamp(-170.0, 10.0));
    final (h, hv) = _spring(_hook, _hookVel, want, 120, 12, dt);
    _hook = h;
    _hookVel = hv;
    if (!_hooked && !_placed && _finger != null && (_hook - _load).distance < 40 * _tol + 10) {
      _hooked = true;
      Sfx.snap();
      Voice.instance.say(_isDeck
          ? 'Hooked! Lift the bridge and lower it onto the legs.'
          : 'Hooked! Lift the slide and lower it onto its spot.');
    }
    if (_hooked) {
      final (l, lv) = _spring(_load, _loadVel, _hook + const Offset(0, 14), 90, 10, dt);
      _load = l;
      _loadVel = lv;
    } else if (_placed) {
      final (l, lv) = _spring(_load, _loadVel, _loadTarget, 140, 16, dt);
      _load = l;
      _loadVel = lv;
    }
  }

  void _chips(Offset at, int n) {
    for (var i = 0; i < n; i++) {
      final a = -math.pi * (0.1 + _rnd.nextDouble() * 0.8);
      final sp = 120 + _rnd.nextDouble() * 200;
      _fx.add(Particle(
        pos: at,
        vel: Offset(math.cos(a), math.sin(a)) * sp,
        radius: 3 + _rnd.nextDouble() * 5,
        gravity: 800,
        life: 0.7,
        color: const Color(0xFF9AA0BE),
        shape: ParticleShape.drop,
      ));
    }
  }

  void _dirt(Offset at, int n, {bool falling = false}) {
    for (var i = 0; i < n; i++) {
      _fx.add(Particle(
        pos: at + Offset((_rnd.nextDouble() - 0.5) * 20, 0),
        vel: falling
            ? Offset((_rnd.nextDouble() - 0.5) * 60, 40 + _rnd.nextDouble() * 60)
            : Offset((_rnd.nextDouble() - 0.5) * 160, -80 - _rnd.nextDouble() * 120),
        radius: 3 + _rnd.nextDouble() * 4,
        gravity: 700,
        life: 0.7,
        color: const Color(0xFF8A5A3A),
        shape: ParticleShape.drop,
      ));
    }
  }

  /// How far the site itself has come, for the shared site drawing.
  double get _siteProgress => switch (_job) {
        Job.smash => 1,
        Job.loadTruck => 1,
        Job.scoop => _scoops / _scoopsNeeded,
        Job.tip => _poured,
        Job.pour => 0,
        Job.lift => _placed ? 1 : 0,
        null => 0,
      };

  // --- Drawing --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _game = GameScope.of(context);
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      _frame = WorkFrame(size);
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _down(e.localPosition),
        onPointerMove: (e) => _move(e.localPosition),
        onPointerUp: (_) => _up(),
        onPointerCancel: (_) => _up(),
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _SitePainter(this))),
          if (_hint && !_finished) _hintHand(),
        ]),
      );
    });
  }

  Widget _hintHand() {
    final f = _frame!;
    final (Offset from, Offset to) = switch (_job) {
      Job.smash => () {
          final r = _rocks.firstWhere((e) => e.hp > 0, orElse: () => _rocks.first);
          return (r.pos + const Offset(0, -110), r.pos);
        }(),
      Job.scoop => _bucketFull ? (_wrist, _dumpSpot - bucketTipOffset) : (_wrist, _digZones.first.$1),
      Job.loadTruck => () {
          final r = _rocks.firstWhere((e) => !e.placed, orElse: () => _rocks.first);
          return (r.pos, _tipperRect.center);
        }(),
      Job.tip => (_tipperRect.center, _tipperRect.center + const Offset(0, -120)),
      Job.pour => _turns < 2
          ? (_drum + Offset(math.cos(_time * 3) * 50, math.sin(_time * 3) * 30), _drum + Offset(math.cos(_time * 3 + 0.4) * 50, math.sin(_time * 3 + 0.4) * 30))
          : (_chute, Offset(_holeX[_legs[0] < 1 ? 0 : 1], -40)),
      Job.lift => _hooked ? (_load, _loadTarget) : (_hook, _load),
      null => (Offset.zero, Offset.zero),
    };
    final p = (math.sin(_time * 2.4) + 1) / 2;
    final at = f.toScreen(Offset.lerp(from, to, Curves.easeInOut.transform(p))!);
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

class _SitePainter extends CustomPainter {
  final _SiteWorkState s;
  _SitePainter(this.s);

  static final Paint _ink = Paint()
    ..color = kInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.5
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas c, Size size) {
    final f = WorkFrame(size);
    c.save();
    c.translate(f.origin.dx + s._shake.offset.dx, f.origin.dy + s._shake.offset.dy);
    c.scale(f.s);

    // Ground and the site as it stands.
    c.drawRect(const Rect.fromLTRB(-3000, 0, 3000, 600), Paint()..color = const Color(0xFF7BCB55));
    c.drawLine(const Offset(-3000, 0), const Offset(3000, 0), _ink);
    c.save();
    c.translate(kSiteX, 0);
    final step = s.widget.step;
    paintProjectSite(c, s.widget.project, s.widget.done, step == null ? 0 : s._siteProgress, s._time);
    c.restore();

    switch (s._job) {
      case Job.smash:
        _bigRocks(c);
        _digger(c);
      case Job.scoop:
        if (s.widget.project.id != 'bramble_house') _heap(c);
        _digZoneGlow(c);
        _digger(c);
      case Job.loadTruck:
        if (s._held != null) {
          c.drawRRect(
              RRect.fromRectAndRadius(s._tipperRect.inflate(10), const Radius.circular(14)),
              Paint()
                ..color = s._over
                    ? fade(const Color(0xFF2FAE2A), 0.55)
                    : fade(const Color(0xFFFFE14A), 0.35 + 0.2 * math.sin(s._time * 8)));
        }
        _truck(c, load: false);
        _looseRocks(c);
      case Job.tip:
        _truck(c, load: true);
      case Job.pour:
        _legsDraw(c);
        _mixer(c);
      case Job.lift:
        _targetGhost(c);
        _crane(c);
      case null:
        break;
    }
    s._fx.paint(c);
    c.restore();
  }

  void _inBox(Canvas c, void Function() draw) {
    c.save();
    c.translate(_boxLeft + s._dx, _boxTop);
    c.scale(_vs);
    draw();
    c.restore();
  }

  void _shaded(Canvas c, Path p, Color fill) {
    final b = p.getBounds();
    c.drawPath(
        p,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [shade(fill, 0.09), shade(fill, -0.06)],
          ).createShader(b));
    c.drawPath(p, _ink);
  }

  void _limb(Canvas c, Offset a, Offset b, double w, Color color) {
    c.drawLine(a, b, Paint()
      ..color = kInk
      ..strokeWidth = w + 7
      ..strokeCap = StrokeCap.round);
    c.drawLine(a, b, Paint()
      ..color = color
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round);
    final d = b - a;
    final n = d / math.max(1, d.distance);
    c.drawLine(a + Offset(n.dy, -n.dx) * w * 0.22 + n * w * 0.5, b + Offset(n.dy, -n.dx) * w * 0.22 - n * w * 0.5,
        Paint()
          ..color = fade(Colors.white, 0.45)
          ..strokeWidth = w * 0.22
          ..strokeCap = StrokeCap.round);
  }

  void _rockShape(Canvas c, Offset at, double r, {bool cracked = false}) {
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
    if (cracked) {
      final crack = Path()
        ..moveTo(at.dx - r * 0.1, at.dy - r * 0.95)
        ..lineTo(at.dx + r * 0.15, at.dy - r * 0.3)
        ..lineTo(at.dx - r * 0.2, at.dy + r * 0.1)
        ..lineTo(at.dx + r * 0.1, at.dy + r * 0.9);
      c.drawPath(crack, _ink..strokeWidth = 3);
      _ink.strokeWidth = 3.5;
    }
  }

  void _bigRocks(Canvas c) {
    for (final r in s._rocks) {
      if (r.hp <= 0) continue;
      _rockShape(c, r.pos, r.r, cracked: r.hp == 1);
    }
  }

  void _looseRocks(Canvas c) {
    final order = [
      for (var i = 0; i < s._rocks.length; i++)
        if (i != s._held) i,
      if (s._held != null) s._held!,
    ];
    for (final i in order) {
      final r = s._rocks[i];
      _rockShape(c, r.pos, r.r);
    }
  }

  void _heap(Canvas c) {
    final n = s._scoops;
    if (n == 0) return;
    final w = 40.0 + n * 14, h = 14.0 + n * 7;
    final heap = Path()
      ..moveTo(s._heap.dx - w / 2, 0)
      ..quadraticBezierTo(s._heap.dx, -h * 2, s._heap.dx + w / 2, 0)
      ..close();
    _shaded(c, heap, const Color(0xFF9C6B4E));
  }

  void _digZoneGlow(Canvas c) {
    if (s._finished || s._bucketFull) {
      // Show where to dump.
      if (!s._finished) {
        c.drawCircle(s._dumpSpot, 44,
            Paint()..color = fade(const Color(0xFFFFE14A), 0.25 + 0.15 * math.sin(s._time * 7)));
      }
      return;
    }
    for (final (ctr, r) in s._digZones) {
      c.drawOval(Rect.fromCenter(center: ctr, width: r * 2, height: r * 0.7),
          Paint()..color = fade(const Color(0xFFFFE14A), 0.18 + 0.1 * math.sin(s._time * 5)));
    }
  }

  void _digger(Canvas c) {
    final look = s.look(VehicleType.digger);
    _inBox(c, () {
      paintVehiclePart(c, VehicleType.digger, 'tracks', look);
      paintVehiclePart(c, VehicleType.digger, 'body', look);
    });
    // Arm: two bones solved to reach the bucket.
    final sh = s._shoulder;
    var w = s._wrist;
    if (s._arrive < 1) w = sh + const Offset(-150, 30);
    const l1 = _SiteWorkState._armA, l2 = _SiteWorkState._armB;
    final d = (w - sh).distance.clamp(20.0, l1 + l2 - 1);
    final base = math.atan2(w.dy - sh.dy, w.dx - sh.dx);
    final cosA = ((l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)).clamp(-1.0, 1.0);
    final a = math.acos(cosA);
    var elbow = sh + Offset(math.cos(base + a), math.sin(base + a)) * l1;
    final other = sh + Offset(math.cos(base - a), math.sin(base - a)) * l1;
    if (other.dy < elbow.dy) elbow = other; // elbow bends upwards
    final yellow = look.main(const Color(0xFFFFB703));
    _limb(c, sh, elbow, 22, yellow);
    // Hydraulic ram along the boom.
    c.drawLine(sh + (elbow - sh) * 0.1 + const Offset(0, 14), sh + (elbow - sh) * 0.7 + const Offset(0, 10),
        Paint()
          ..color = const Color(0xFFC9CEE8)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round);
    _limb(c, elbow, w, 18, yellow);
    c.drawCircle(elbow, 9, Paint()..color = Colors.white);
    c.drawCircle(elbow, 9, _ink);

    // Bucket.
    c.save();
    c.translate(w.dx, w.dy);
    c.rotate(s._bucketAngle);
    final bucket = Path()
      ..moveTo(6, -6)
      ..lineTo(-40, -10)
      ..quadraticBezierTo(-50, 24, -18, 36)
      ..lineTo(10, 26)
      ..close();
    if (s._bucketFull || s._dumping > 0.3) {
      c.drawCircle(const Offset(-18, -12), 18, Paint()..color = const Color(0xFF8A5A3A));
      c.drawCircle(const Offset(-18, -12), 18, _ink..strokeWidth = 3);
      _ink.strokeWidth = 3.5;
    }
    _shaded(c, bucket, const Color(0xFF8D93B5));
    for (var i = 0; i < 4; i++) {
      c.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(-46 + i * 1.0, -12 + i * 7.0, 8, 5), const Radius.circular(2)),
          Paint()..color = kInk);
    }
    c.restore();
    c.drawCircle(w, 7, Paint()..color = Colors.white);
    c.drawCircle(w, 7, _ink);
  }

  void _truck(Canvas c, {required bool load}) {
    final look = s.look(VehicleType.dumpTruck);
    _inBox(c, () {
      // Tipper hinged at the back, lifting at the front.
      c.save();
      c.translate(24, 128);
      c.rotate(-s._tipper);
      c.translate(-24, -128);
      if (load && s._poured < 1) {
        final k = 1 - s._poured;
        final mound = Path()
          ..moveTo(16, 62)
          ..quadraticBezierTo(100, 62 - 70 * k, 186, 62)
          ..close();
        _shaded(c, mound, const Color(0xFFF2D7B6));
      }
      final tipper = Path()
        ..moveTo(10, 60)
        ..lineTo(190, 60)
        ..lineTo(180, 128)
        ..lineTo(24, 128)
        ..close();
      _shaded(c, tipper, const Color(0xFF8D99AE));
      for (var i = 0; i < 3; i++) {
        c.drawLine(Offset(40 + i * 50.0, 70), Offset(40 + i * 50.0, 118),
            Paint()
              ..color = fade(kInk, 0.35)
              ..strokeWidth = 3);
      }
      c.restore();
      // Ram that pushes the tipper up.
      if (s._tipper > 0.02) {
        c.drawLine(const Offset(150, 128), Offset(150 - 20 * s._tipper, 128 - 120 * s._tipper),
            Paint()
              ..color = const Color(0xFFC9CEE8)
              ..strokeWidth = 8);
      }
      paintVehiclePart(c, VehicleType.dumpTruck, 'cab', look);
      paintVehiclePart(c, VehicleType.dumpTruck, 'chassis', look);
    });
  }

  void _legsDraw(Canvas c) {
    for (var i = 0; i < 2; i++) {
      final l = s._legs[i];
      if (l <= 0) continue;
      final x = s._holeX[i];
      final r = Rect.fromLTRB(x - 14, 24 - 60 * l, x + 14, 24);
      c.drawRect(r, Paint()..color = const Color(0xFFCED4DA));
      c.drawRect(r, _ink);
    }
    if (s._turns >= 2 && !s._finished) {
      for (var i = 0; i < 2; i++) {
        if (s._legs[i] >= 1) continue;
        c.drawOval(Rect.fromCenter(center: Offset(s._holeX[i], 6), width: 60, height: 22),
            Paint()..color = fade(const Color(0xFFFFE14A), 0.3 + 0.15 * math.sin(s._time * 6)));
      }
    }
  }

  void _mixer(Canvas c) {
    final look = s.look(VehicleType.mixer, t: s._turns * 1.6 + (s._turns >= 2 ? s._time * 0.4 : 0));
    _inBox(c, () {
      paintVehiclePart(c, VehicleType.mixer, 'drum', look);
      paintVehiclePart(c, VehicleType.mixer, 'cab', look);
      paintVehiclePart(c, VehicleType.mixer, 'chassis', look);
    });
    // Mixing meter on the drum until it is ready.
    if (s._turns < 2) {
      final ctr = s._drum;
      c.drawArc(Rect.fromCircle(center: ctr, radius: 30), -math.pi / 2, 2 * math.pi * (s._turns / 2), false,
          Paint()
            ..color = const Color(0xFF2FAE2A)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9
            ..strokeCap = StrokeCap.round);
      c.drawCircle(ctr, 30, Paint()
        ..color = fade(kInk, 0.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
    }
    // Chute out to where the child points it.
    final base = s._chuteBase;
    final tip = s._arrive < 1 ? base + const Offset(-20, 40) : s._chute;
    _limb(c, base, tip, 12, const Color(0xFFAEB5D6));
    // Concrete stream.
    if (s._turns >= 2 && s._finger != null && !s._cranking && !s._finished) {
      c.drawLine(tip, Offset(tip.dx, 6),
          Paint()
            ..color = const Color(0xFFADB5BD)
            ..strokeWidth = 9
            ..strokeCap = StrokeCap.round);
    }
  }

  void _load(Canvas c, Offset grab, {double tilt = 0, bool ghost = false}) {
    c.save();
    c.translate(grab.dx, grab.dy);
    c.rotate(tilt);
    final alpha = ghost ? 0.35 : 1.0;
    if (s._isDeck) {
      final deck = RRect.fromRectAndRadius(const Rect.fromLTRB(-140, 0, 140, 18), const Radius.circular(4));
      c.drawRRect(deck, Paint()..color = fade(const Color(0xFFB08968), alpha));
      c.drawRRect(deck, Paint()
        ..color = fade(kInk, ghost ? 0.5 : 1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5);
      if (!ghost) {
        for (var x = -130.0; x <= 130; x += 26) {
          c.drawLine(Offset(x, 4), Offset(x + 14, 4), Paint()
            ..color = fade(Colors.white, 0.5)
            ..strokeWidth = 3);
        }
      }
    } else {
      // The slide, drawn around its top corner.
      c.translate(45, 110);
      final post = Paint()
        ..color = fade(const Color(0xFFE63946), alpha)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      c.drawLine(const Offset(-60, -8), const Offset(-60, -110), post);
      c.drawLine(const Offset(-30, -8), const Offset(-30, -110), post);
      c.drawLine(const Offset(-60, -110), const Offset(-30, -110), post);
      c.drawLine(const Offset(-30, -110), const Offset(70, -10),
          Paint()
            ..color = fade(const Color(0xFFFFB703), alpha)
            ..strokeWidth = 14
            ..strokeCap = StrokeCap.round);
    }
    c.restore();
  }

  void _targetGhost(Canvas c) {
    if (s._placed) return;
    final glow = s._hooked ? 0.35 + 0.25 * math.sin(s._time * 6) : 0.15;
    c.drawCircle(s._loadTarget + const Offset(0, 8), 34,
        Paint()..color = s._over ? fade(const Color(0xFF2FAE2A), 0.6) : fade(const Color(0xFFFFE14A), glow));
    _load(c, s._loadTarget, ghost: true);
  }

  void _crane(Canvas c) {
    final look = s.look(VehicleType.craneTruck);
    _inBox(c, () {
      paintVehiclePart(c, VehicleType.craneTruck, 'counterweight', look);
      paintVehiclePart(c, VehicleType.craneTruck, 'cab', look);
      paintVehiclePart(c, VehicleType.craneTruck, 'chassis', look);
    });
    // The load: on the truck at first, then on the hook, then in place.
    if (!s._placed) {
      final tilt = s._hooked ? (s._loadVel.dx * 0.0012).clamp(-0.3, 0.3) : 0.0;
      final at = s._arrive < 1 ? s._loadHome : s._load;
      _load(c, at, tilt: tilt);
    }
    // Boom swings so its tip sits above the hook.
    final base = s._boomBase;
    final hook = s._arrive < 1 ? base + const Offset(-80, 40) : s._hook;
    // Telescopic boom: its tip sits above the hook, sliding out as needed.
    final tip = Offset(hook.dx, math.min(hook.dy - _SiteWorkState._ropeDrop, base.dy - 50).clamp(-235.0, 0.0));
    final along = tip - base;
    _limb(c, base, base + along * 0.55, 22, const Color(0xFFFFB703));
    _limb(c, base + along * 0.5, tip, 15, const Color(0xFFFFD23F));
    c.drawCircle(base, 10, Paint()..color = Colors.white);
    c.drawCircle(base, 10, _ink);
    c.drawLine(tip, hook, Paint()
      ..color = kInk
      ..strokeWidth = 3.5);
    final hr = Rect.fromCircle(center: hook + const Offset(0, 12), radius: 12);
    c.drawArc(hr, -0.3, math.pi + 1.2, false, Paint()
      ..color = kInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round);
    c.drawArc(hr, -0.3, math.pi + 1.2, false, Paint()
      ..color = const Color(0xFFFFD84A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round);
    c.drawCircle(hook, 8, Paint()..color = const Color(0xFFFFD84A));
    c.drawCircle(hook, 8, _ink);
  }

  @override
  bool shouldRepaint(covariant _SitePainter old) => true;
}
