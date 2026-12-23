import 'package:flutter/material.dart';

import '../art/town_art.dart';
import '../art/truck_art.dart';
import '../data/missions.dart';
import '../state/game_state.dart';
import 'ui.dart';

/// A fleet vehicle's look with the child's own paint and badge.
CarLook fleetLook(GameState s, VehicleType v, {double t = 0, double turn = 0}) =>
    CarLook(type: v, t: t, wheelTurn: turn, custom: s.vehicleColors[v], badge: s.vehicleBadges[v]);

/// Draws any fleet vehicle. The tow truck is the child's own, painted and
/// stickered; the rest use the simple vehicle art with their own paint.
Widget fleetVehicleArt(GameState s, VehicleType v,
    {double t = 0, double turn = 0, bool silhouette = false}) {
  final Widget art = v == VehicleType.towTruck
      ? CustomPaint(painter: VehiclePainter(lookFrom(s, built: allParts, wheelTurn: turn)))
      : CustomPaint(painter: SimpleVehiclePainter(fleetLook(s, v, t: t, turn: turn)));
  if (!silhouette) return art;
  return ColorFiltered(
    colorFilter: ColorFilter.mode(fade(kInk, 0.18), BlendMode.srcIn),
    child: art,
  );
}
