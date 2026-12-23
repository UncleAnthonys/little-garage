import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../art/scenery.dart';
import '../art/town_art.dart';
import '../art/truck_art.dart';
import '../data/missions.dart';
import '../data/models.dart';
import '../data/projects.dart';
import '../services/voice.dart';
import '../state/game_state.dart';
import '../widgets/fleet_art.dart';
import '../widgets/ui.dart';
import 'vehicle_intro_screen.dart';

/// Make a fleet vehicle the child's own: paint it and give it a badge.
class VehicleStyleScreen extends StatefulWidget {
  final VehicleType type;
  const VehicleStyleScreen({super.key, required this.type});

  @override
  State<VehicleStyleScreen> createState() => _VehicleStyleScreenState();
}

class _VehicleStyleScreenState extends State<VehicleStyleScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520));

  String get _name => vehicleNames[widget.type]!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => Voice.instance.say('Make the $_name your own! Pick a colour and a sticker.'));
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  void _paint(PaintChoice? p) {
    final s = GameScope.read(context);
    if (p == null) {
      s.clearVehicleColor(widget.type);
      Voice.instance.say('Back to its usual colour!');
    } else {
      s.setVehicleColor(widget.type, p.color);
      Voice.instance.say('A ${p.name.toLowerCase()} $_name!');
    }
    Sfx.snap();
    _pop.forward(from: 0);
  }

  void _badge(StickerKind? k) {
    final s = GameScope.read(context);
    s.setVehicleBadge(widget.type, k);
    Sfx.snap();
    _pop.forward(from: 0);
    Voice.instance.say(k == null ? 'No sticker.' : 'A ${k.name} sticker!');
  }

  @override
  Widget build(BuildContext context) {
    final s = GameScope.of(context);
    final current = s.vehicleColors[widget.type];
    final badge = s.vehicleBadges[widget.type];
    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        // Vehicle big on the left, paint and stickers in a panel on the right.
        final panelW = math.min(size.width * 0.46, 420.0);
        final pot = math.min(56.0, (panelW - 20) / 4.6);
        final artW = size.width - panelW - 40;
        final artH = math.min(artW * kSimpleH / kSimpleW, size.height - 120);
        return Stack(children: [
          const Positioned.fill(child: CustomPaint(painter: GaragePainter())),
          // The vehicle, popping when it changes.
          Positioned(
            left: 16,
            width: artW,
            top: 90,
            bottom: 16,
            child: AnimatedBuilder(
              animation: _pop,
              builder: (context, child) {
                final t = _pop.value;
                final k = _pop.isAnimating ? 1 + 0.12 * math.sin(t * math.pi) * (1 - t) : 1.0;
                return Transform.scale(scale: k, child: child);
              },
              child: Center(
                child: SizedBox(
                  width: artH * kSimpleW / kSimpleH,
                  height: artH,
                  child: fleetVehicleArt(s, widget.type),
                ),
              ),
            ),
          ),
          // Paint pots, then stickers.
          Positioned(
            right: 16,
            width: panelW,
            top: 90,
            bottom: 12,
            child: Center(
              child: Wrap(alignment: WrapAlignment.center, runSpacing: 10, children: [
                _choice(
                  size: pot,
                  selected: current == null,
                  color: Colors.white,
                  onTap: () => _paint(null),
                  child: const Icon(Icons.replay_rounded, color: kInk),
                ),
                for (final p in paintChoices)
                  _choice(
                    size: pot,
                    selected: current == p.color,
                    color: p.color,
                    onTap: () => _paint(p),
                  ),
                SizedBox(width: panelW, height: 4),
                _choice(
                  size: pot,
                  selected: badge == null,
                  color: Colors.white,
                  onTap: () => _badge(null),
                  child: const Icon(Icons.block_rounded, color: kInk),
                ),
                for (final k in StickerKind.values)
                  _choice(
                    size: pot,
                    selected: badge == k,
                    color: Colors.white,
                    onTap: () => _badge(k),
                    child: CustomPaint(
                      size: Size.square(pot * 0.7),
                      painter: _StickerIcon(k),
                    ),
                  ),
              ]),
            ),
          ),
          Positioned(
            top: 14,
            left: 0,
            right: 0,
            child: IgnorePointer(child: Center(child: PartBanner(title: 'Make it yours!', line: _name))),
          ),
          const Positioned(left: 20, top: 20, child: BackBubble()),
          const Positioned(right: 20, top: 20, child: StarCounter()),
          if (vehicleParts.containsKey(widget.type))
            Positioned(
              left: 20,
              bottom: 16,
              child: IconBubble(Icons.build_rounded,
                  size: 60,
                  color: const Color(0xFF9B5DE5),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => VehicleIntroScreen(type: widget.type, joining: false)))),
            ),
        ]);
      }),
    );
  }

  Widget _choice({
    required double size,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
    Widget? child,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: BubbleButton(
        size: size,
        color: color,
        glow: selected,
        onTap: onTap,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}

class _StickerIcon extends CustomPainter {
  final StickerKind kind;
  _StickerIcon(this.kind);

  @override
  void paint(Canvas c, Size s) => paintSticker(c, kind, s.center(Offset.zero), s.shortestSide);

  @override
  bool shouldRepaint(covariant _StickerIcon old) => old.kind != kind;
}
