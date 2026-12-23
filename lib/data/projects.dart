import 'package:flutter/material.dart';

import 'missions.dart';

// ---------------------------------------------------------------------------
// The fleet: vehicles the child can own. The tow truck is theirs from the
// start; the rest join when a town project needs them.
// ---------------------------------------------------------------------------

const fleetOrder = <VehicleType>[
  VehicleType.towTruck,
  VehicleType.digger,
  VehicleType.dumpTruck,
  VehicleType.mixer,
  VehicleType.craneTruck,
  VehicleType.fireEngine,
  VehicleType.bus,
  VehicleType.ambulance,
];

/// A part of a buildable vehicle: dragged into place in assembly order.
/// [area] is where it sits in the 300 x 180 vehicle box.
class VehiclePart {
  final String id;
  final String name;
  final String line;
  final Rect area;
  const VehiclePart(this.id, this.name, this.line, this.area);
}

/// Parts in the order the child puts them together.
const vehicleParts = <VehicleType, List<VehiclePart>>{
  VehicleType.digger: [
    VehiclePart('tracks', 'Tracks', 'Tracks go round like a belt, so the digger can drive on bumpy, muddy ground.',
        Rect.fromLTRB(56, 130, 262, 170)),
    VehiclePart('body', 'Cab', 'The driver sits in the cab and works the levers.', Rect.fromLTRB(110, 40, 262, 132)),
    VehiclePart('arm', 'Arm', 'The arm bends in the middle, like your elbow, to reach down and dig.',
        Rect.fromLTRB(30, 24, 160, 114)),
    VehiclePart('bucket', 'Bucket', 'The bucket has teeth to scoop up dirt and rocks.', Rect.fromLTRB(16, 96, 60, 144)),
  ],
  VehicleType.dumpTruck: [
    VehiclePart('chassis', 'Wheels', 'Big wheels carry heavy loads without sinking.', Rect.fromLTRB(10, 124, 290, 176)),
    VehiclePart('cab', 'Cab', 'The driver sits in the cab.', Rect.fromLTRB(194, 46, 290, 146)),
    VehiclePart('tipper', 'Tipper', 'The tipper lifts up at the front so the load slides out the back.',
        Rect.fromLTRB(8, 36, 194, 130)),
  ],
  VehicleType.mixer: [
    VehiclePart('chassis', 'Wheels', 'Lots of wheels share the weight of the heavy concrete.', Rect.fromLTRB(12, 118, 296, 174)),
    VehiclePart('cab', 'Cab', 'The driver sits in the cab.', Rect.fromLTRB(194, 46, 290, 146)),
    VehiclePart('drum', 'Drum', 'The drum spins round and round so the concrete stays runny.', Rect.fromLTRB(12, 28, 196, 136)),
    VehiclePart('chute', 'Chute', 'The chute is a slide that pours the concrete out.', Rect.fromLTRB(0, 84, 26, 128)),
  ],
  VehicleType.craneTruck: [
    VehiclePart('chassis', 'Wheels', 'Six wheels keep the heavy crane steady.', Rect.fromLTRB(8, 106, 292, 174)),
    VehiclePart('cab', 'Cab', 'The driver sits in the cab.', Rect.fromLTRB(194, 46, 290, 146)),
    VehiclePart('counterweight', 'Counterweight', 'The counterweight is a heavy block that stops the crane tipping over.',
        Rect.fromLTRB(78, 80, 152, 114)),
    VehiclePart('boom', 'Boom', 'The boom is the long arm that stretches up high.', Rect.fromLTRB(20, 0, 120, 114)),
    VehiclePart('hook', 'Hook', 'The hook holds heavy things while the crane lifts them.', Rect.fromLTRB(20, 4, 40, 76)),
  ],
};

// ---------------------------------------------------------------------------
// Town projects: each step needs the right vehicle, in the right order.
// ---------------------------------------------------------------------------

/// What the child does with their finger once the right vehicle is there.
enum Job {
  /// Bring the digger's bucket down hard onto big rocks to crack them.
  smash,

  /// Push the digger's bucket into the ground, then swing it to the heap.
  scoop,

  /// Drag rocks into the dump truck's tipper; then it drives them away.
  loadTruck,

  /// Pull the dump truck's tipper up to pour out its load.
  tip,

  /// Spin the mixer drum round to mix, then aim the chute to pour.
  pour,

  /// Hook a heavy load with the crane, lift it and lower it into place.
  lift,
}

class ProjectStep {
  final VehicleType vehicle;

  /// What needs doing, phrased to follow "First we need to ..."
  final String task;

  /// Said when the step starts: how to do it.
  final String doing;
  final Job job;

  /// Said when the step is finished: a little fact about why.
  final String done;
  const ProjectStep(this.vehicle, this.task, this.doing, this.job, this.done);
}

enum Area { garageStreet, riverside, hillFarm }

const areaNames = <Area, String>{
  Area.garageStreet: 'Garage Street',
  Area.riverside: 'Riverside',
  Area.hillFarm: 'Hill Farm',
};

class TownProject {
  final String id;
  final String title;
  final Townsperson asker;
  final String ask; // what the townsperson says
  final Area area;

  /// Horizontal position on the town map, in map units.
  final double x;
  final List<ProjectStep> steps;

  /// Area that opens when this project is finished.
  final Area? opens;
  final String finished;

  /// Vehicles the child chooses between (always includes every step's).
  final List<VehicleType> choices;

  const TownProject({
    required this.id,
    required this.title,
    required this.asker,
    required this.ask,
    required this.area,
    required this.x,
    required this.steps,
    required this.finished,
    required this.choices,
    this.opens,
  });
}

const projects = <TownProject>[
  TownProject(
    id: 'bramble_house',
    title: 'Mr Bramble\'s house',
    asker: bramble,
    ask: 'I want to build my new house here, but there\'s a big pile of rocks in the way! Can your fleet help?',
    area: Area.garageStreet,
    x: 760,
    choices: [VehicleType.digger, VehicleType.dumpTruck, VehicleType.towTruck],
    steps: [
      ProjectStep(VehicleType.digger, 'break up the big rocks',
          'Drag the bucket and bash it down hard on the rocks to crack them!', Job.smash,
          'The digger\'s bucket broke up the rocks. Now they need carrying away.'),
      ProjectStep(VehicleType.dumpTruck, 'carry the rocks away', 'Drag the rocks into the dump truck!', Job.loadTruck,
          'The dump truck carried the rocks away and tipped them out.'),
      ProjectStep(VehicleType.digger, 'dig a hole for the house to stand in',
          'Push the bucket into the ground to scoop, then drop the dirt on the heap!', Job.scoop,
          'Houses need a strong bottom part called foundations, so they don\'t wobble.'),
    ],
    finished: 'Hooray! The builders made Mr Bramble\'s house. Thank you!',
  ),
  TownProject(
    id: 'river_bridge',
    title: 'The river bridge',
    asker: ella,
    ask: 'My friends live across the river, but there\'s no bridge! Can we build one?',
    area: Area.garageStreet,
    x: 1240,
    opens: Area.riverside,
    choices: [VehicleType.craneTruck, VehicleType.mixer, VehicleType.digger, VehicleType.dumpTruck],
    steps: [
      ProjectStep(VehicleType.digger, 'dig holes on both sides of the river for the bridge legs',
          'Scoop out the holes on each side of the river, and drop the dirt on the heap!', Job.scoop,
          'Deep holes keep the bridge legs strong.'),
      ProjectStep(VehicleType.mixer, 'fill the holes with concrete to make strong legs',
          'Spin the drum round and round to mix the concrete, then drag the chute over the holes!', Job.pour,
          'Concrete goes in runny, then sets hard like stone.'),
      ProjectStep(VehicleType.craneTruck, 'lift the long bridge across the river',
          'Drag the hook to the bridge, lift it, and lower it onto the legs!', Job.lift,
          'The crane\'s counterweight stopped it tipping over while it lifted.'),
    ],
    finished: 'The bridge is open! Now we can drive to Riverside. Who lives over there?',
  ),
  TownProject(
    id: 'riverside_park',
    title: 'Riverside playground',
    asker: kit,
    ask: 'Hi! It\'s Kit. Riverside has a muddy field. Could it be a playground?',
    area: Area.riverside,
    x: 1780,
    choices: [VehicleType.dumpTruck, VehicleType.digger, VehicleType.craneTruck, VehicleType.mixer],
    steps: [
      ProjectStep(VehicleType.digger, 'flatten the bumpy mud',
          'Scoop the bumpy mud away and drop it on the heap!', Job.scoop,
          'Flat ground is safe for running about.'),
      ProjectStep(VehicleType.dumpTruck, 'bring soft sand to land on',
          'Grab the tipper and pull it up to pour out the sand!', Job.tip,
          'Soft sand is kind to knees if you fall.'),
      ProjectStep(VehicleType.craneTruck, 'lift the big slide into place',
          'Drag the hook to the slide, lift it, and lower it onto its spot!', Job.lift,
          'The slide is heavy, so the crane lifted it gently.'),
    ],
    finished: 'The playground is open! Wheee!',
  ),
];

TownProject projectById(String id) => projects.firstWhere((p) => p.id == id);

/// Vehicles a project will need that the child doesn't have yet.
Iterable<VehicleType> newVehiclesFor(TownProject p, Set<VehicleType> fleet) =>
    p.steps.map((s) => s.vehicle).where((v) => !fleet.contains(v)).toSet();
