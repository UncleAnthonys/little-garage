import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../art/truck_art.dart';
import '../data/models.dart';
import '../services/voice.dart';
import '../state/game_state.dart';

/// Builds the current look of the truck from state, with per-screen extras.
VehicleLook lookFrom(
  GameState s, {
  Set<PartKind>? built,
  PartKind? target,
  double pulse = 0,
  PartKind? highlight,
  double t = 0,
  double wheelTurn = 0,
  bool lightsOn = false,
  Breakdown? breakdown,
  bool sleeping = false,
  double? craneLift,
  List<PlacedSticker>? stickers,
}) =>
    VehicleLook(
      built: built ?? s.built,
      body: s.bodyColor,
      wheels: s.wheels,
      driver: s.driver,
      name: s.childName,
      stickers: stickers ?? s.stickers,
      target: target,
      pulse: pulse,
      highlight: highlight,
      t: t,
      wheelTurn: wheelTurn,
      lightsOn: lightsOn,
      breakdown: breakdown,
      sleeping: sleeping,
      craneLift: craneLift ?? (s.craneDown ? kCraneDown : 0),
    );

Set<PartKind> get allParts => PartKind.values.toSet();

/// Big glossy round button sized for small fingers.
class BubbleButton extends StatefulWidget {
  final Widget child;
  final Color color;
  final double size;
  final VoidCallback? onTap;
  final bool glow;
  final bool dimmed;

  const BubbleButton({
    super.key,
    required this.child,
    required this.onTap,
    this.color = const Color(0xFF4C6EF5),
    this.size = 72,
    this.glow = false,
    this.dimmed = false,
  });

  @override
  State<BubbleButton> createState() => _BubbleButtonState();
}

class _BubbleButtonState extends State<BubbleButton>
    with SingleTickerProviderStateMixin {
  bool _down = false;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap == null
          ? null
          : () {
              Sfx.tap();
              widget.onTap!();
            },
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final g = widget.glow ? _pulse.value : 0.0;
          // Pressed: sinks onto its shadow. Released: springs back with a
          // little overshoot, like a real rubber button.
          final drop = widget.size * 0.065;
          final ring = math.max(2.5, widget.size * 0.045);
          return AnimatedScale(
            scale: _down ? 0.92 : 1.0 + g * 0.06,
            duration: Duration(milliseconds: _down ? 80 : 420),
            curve: _down ? Curves.easeOut : Curves.elasticOut,
            child: AnimatedSlide(
              offset: Offset(0, _down ? drop * 0.7 / widget.size : 0),
              duration: Duration(milliseconds: _down ? 60 : 200),
              child: Opacity(
                opacity: widget.dimmed ? 0.4 : 1,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: widget.size * 0.06),
                    gradient: RadialGradient(
                      center: const Alignment(-0.35, -0.45),
                      colors: [shade(c, 0.2), c, shade(c, -0.1)],
                      stops: const [0, 0.62, 1],
                    ),
                    boxShadow: [
                      if (widget.glow)
                        BoxShadow(
                            color: fade(const Color(0xFFFFE14A), 0.75 + 0.25 * g),
                            spreadRadius: ring + 4 + 4 * g),
                      BoxShadow(
                          color: kInk,
                          offset: Offset(0, _down ? drop * 0.3 : drop),
                          spreadRadius: ring),
                      BoxShadow(color: kInk, spreadRadius: ring),
                    ],
                  ),
                  child: Center(child: child),
                ),
              ),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

class IconBubble extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final VoidCallback? onTap;
  final bool glow;
  final bool dimmed;
  const IconBubble(this.icon,
      {super.key,
      required this.onTap,
      this.color = const Color(0xFF4C6EF5),
      this.size = 72,
      this.glow = false,
      this.dimmed = false});

  @override
  Widget build(BuildContext context) => BubbleButton(
        onTap: onTap,
        color: color,
        size: size,
        glow: glow,
        dimmed: dimmed,
        child: Icon(icon, color: Colors.white, size: size * 0.48),
      );
}

class BackBubble extends StatelessWidget {
  final VoidCallback? onTap;
  const BackBubble({super.key, this.onTap});

  @override
  Widget build(BuildContext context) => IconBubble(
        Icons.arrow_back_rounded,
        color: const Color(0xFFFF9F1C),
        size: 60,
        onTap: onTap ?? () => Navigator.of(context).maybePop(),
      );
}

/// Star total in a navy pill. Pops with a bounce whenever it goes up.
class StarCounter extends StatefulWidget {
  const StarCounter({super.key});

  @override
  State<StarCounter> createState() => _StarCounterState();
}

class _StarCounterState extends State<StarCounter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520));
  int? _last;

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = GameScope.of(context);
    final last = _last;
    if (last != null && s.stars > last) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pop.forward(from: 0);
      });
    }
    _last = s.stars;
    return AnimatedBuilder(
      animation: _pop,
      builder: (context, child) {
        final t = _pop.value;
        final k = _pop.isAnimating ? 1 + 0.35 * math.sin(t * math.pi) * (1 - t * 0.5) : 1.0;
        return Transform.scale(scale: k, child: child);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 5, 18, 5),
        decoration: BoxDecoration(
          color: kInk,
          borderRadius: BorderRadius.circular(40),
          border: Border.all(color: Colors.white, width: 3.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
              width: 36,
              height: 36,
              child: CustomPaint(painter: _StarIcon())),
          const SizedBox(width: 8),
          Text('${s.stars}',
              style: const TextStyle(
                  fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white)),
        ]),
      ),
    );
  }
}

/// A gold coin with a star on it.
class _StarIcon extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final ctr = s.center(Offset.zero);
    final r = s.shortestSide / 2;
    c.drawCircle(ctr, r, Paint()..color = const Color(0xFFFFB300));
    c.drawCircle(ctr, r * 0.86, Paint()..color = const Color(0xFFFFC933));
    c.drawPath(starPath(ctr, r * 0.62), Paint()..color = const Color(0xFFFFF3A0));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The part name and what it does, shown big at the top of the screen.
/// Instruction pill at the top of the screen. It shows big when the words
/// change, then shrinks to a small title-only pill once it has been read
/// out, so it never sits over the action for long.
class PartBanner extends StatefulWidget {
  final String? title;
  final String? line;
  const PartBanner({super.key, this.title, this.line});

  @override
  State<PartBanner> createState() => _PartBannerState();
}

class _PartBannerState extends State<PartBanner> {
  bool _small = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(PartBanner old) {
    super.didUpdateWidget(old);
    if (old.title != widget.title || old.line != widget.line) {
      _small = false;
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted) setState(() => _small = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.title != null;
    final small = _small;
    return AnimatedSlide(
      offset: show ? Offset.zero : const Offset(0, -1.5),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutBack,
      child: AnimatedOpacity(
        opacity: show ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
          constraints: BoxConstraints(maxWidth: small ? 380 : 470),
          padding: EdgeInsets.symmetric(horizontal: small ? 14 : 20, vertical: small ? 4 : 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(small ? 18 : 24),
            border: Border.all(color: kInk, width: small ? 3 : 4),
            boxShadow: [BoxShadow(color: kInk, offset: Offset(0, small ? 3 : 5))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 280),
              style: TextStyle(
                  fontFamily: 'Fredoka',
                  fontSize: small ? 17 : 24,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFE8392B)),
              child: Text(widget.title ?? '', textAlign: TextAlign.center),
            ),
            if (widget.line != null && !small)
              Text(widget.line!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kInk)),
          ]),
        ),
      ),
    );
  }
}

/// Burst of stars for celebrations. Plays once when [trigger] changes.
class StarBurst extends StatefulWidget {
  final int trigger;
  const StarBurst({super.key, required this.trigger});

  @override
  State<StarBurst> createState() => _StarBurstState();
}

class _StarBurstState extends State<StarBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didUpdateWidget(covariant StarBurst old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && widget.trigger > 0) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
              size: Size.infinite, painter: _BurstPainter(_c.value, _c.isAnimating)),
        ),
      );
}

class _BurstPainter extends CustomPainter {
  final double t;
  final bool on;
  _BurstPainter(this.t, this.on);

  @override
  void paint(Canvas c, Size s) {
    if (!on || t <= 0 || t >= 1) return;
    final rnd = math.Random(3);
    final ctr = Offset(s.width / 2, s.height * 0.45);
    for (var i = 0; i < 26; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final speed = 0.4 + rnd.nextDouble() * 0.6;
      final dist = Curves.easeOut.transform(t) * s.shortestSide * 0.6 * speed;
      final p = ctr + Offset(math.cos(a), math.sin(a)) * dist + Offset(0, t * t * 80);
      final colors = [const Color(0xFFFFD23F), const Color(0xFFFF6FB5), const Color(0xFF4CC9F0)];
      c.drawPath(starPath(p, 10 + 8 * speed),
          Paint()..color = fade(colors[i % 3], 1 - t));
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) => true;
}

/// A grown-up question. Calls [onResult] with true when answered correctly.
class ParentGatePanel extends StatefulWidget {
  final ValueChanged<bool> onResult;
  final Color textColor;
  const ParentGatePanel({super.key, required this.onResult, this.textColor = kInk});

  @override
  State<ParentGatePanel> createState() => _ParentGatePanelState();
}

class _ParentGatePanelState extends State<ParentGatePanel> {
  final _rnd = math.Random();
  late int _a, _b;
  late List<int> _options;

  @override
  void initState() {
    super.initState();
    _newQuestion();
  }

  void _newQuestion() {
    _a = 3 + _rnd.nextInt(7);
    _b = 3 + _rnd.nextInt(7);
    final answer = _a * _b;
    final opts = <int>{answer};
    var step = 1;
    while (opts.length < 3) {
      opts.add(answer + (_rnd.nextBool() ? step : -step) * (2 + _rnd.nextInt(3)));
      step++;
    }
    _options = opts.toList()..shuffle(_rnd);
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Grown-ups only: what is $_a × $_b?',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: widget.textColor)),
      const SizedBox(height: 14),
      Wrap(spacing: 12, children: [
        for (final o in _options)
          FilledButton(
            onPressed: () {
              final ok = o == _a * _b;
              if (!ok) setState(_newQuestion);
              widget.onResult(ok);
            },
            child: Text('$o', style: const TextStyle(fontSize: 20)),
          ),
      ]),
    ]);
  }
}

/// Shows the grown-up question in a dialog. Needs a Navigator above [context].
Future<bool> showParentGate(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      content: ParentGatePanel(onResult: (ok) {
        if (ok) Navigator.of(context).pop(true);
      }),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel')),
      ],
    ),
  );
  return ok ?? false;
}
