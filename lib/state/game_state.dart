import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/missions.dart';
import '../data/projects.dart';
import '../data/models.dart';
import '../data/tow_truck.dart';
import '../services/voice.dart';

/// All game state in one place. Saved locally; no account, no network.
class GameState extends ChangeNotifier {
  final VehicleDef vehicle = towTruck;

  int stars = 0;
  String childName = '';
  DriverKind driver = DriverKind.bear;
  Color bodyColor = paintChoices[1].color;
  WheelStyle wheels = WheelStyle.classic;
  List<PlacedSticker> stickers = [];
  Set<PartKind> learned = {};
  Set<String> spotted = {};

  /// Parts assembled in the current build. Not saved: every session starts
  /// with building the truck, which is the heart of the game.
  Set<PartKind> built = {};
  bool dirty = true;

  bool voiceOn = true;
  bool soundsOn = true;

  /// True once the child has built the truck at least once. After that,
  /// Play goes straight to the garage missions.
  bool everBuilt = false;
  Set<String> completed = {};

  /// Vehicles the child owns. The tow truck is theirs from the start.
  Set<VehicleType> fleet = {VehicleType.towTruck};

  /// The child's own paint colour and badge sticker for each fleet vehicle
  /// (the tow truck keeps its own fuller garage look).
  Map<VehicleType, Color> vehicleColors = {};
  Map<VehicleType, StickerKind> vehicleBadges = {};

  /// Steps finished on each town project.
  Map<String, int> projectSteps = {};
  AgeBand ageBand = AgeBand.middle;

  /// The tow truck's crane, lowered for low bridges.
  bool craneDown = false;

  /// 0 = off.
  int windDownMinutes = 0;
  DateTime sessionStart = DateTime.now();

  SharedPreferences? _prefs;

  bool get isBuilt => built.length == vehicle.parts.length;

  PartDef? get nextPart {
    for (final p in vehicle.parts) {
      if (!built.contains(p.kind)) return p;
    }
    return null;
  }

  bool get windDownDue =>
      windDownMinutes > 0 &&
      DateTime.now().difference(sessionStart).inMinutes >= windDownMinutes;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _prefs = p;
      stars = p.getInt('stars') ?? 0;
      childName = p.getString('childName') ?? '';
      driver = DriverKind.values[(p.getInt('driver') ?? 0)
          .clamp(0, DriverKind.values.length - 1)];
      final c = p.getInt('bodyColor');
      if (c != null) bodyColor = Color(c);
      wheels = WheelStyle.values[(p.getInt('wheels') ?? 0)
          .clamp(0, WheelStyle.values.length - 1)];
      final raw = p.getString('stickers');
      if (raw != null) {
        final list = jsonDecode(raw) as List<dynamic>;
        stickers = list
            .map((e) => PlacedSticker.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      learned = (p.getStringList('learned') ?? [])
          .map((s) => PartKind.values.firstWhere((k) => k.name == s,
              orElse: () => PartKind.chassis))
          .toSet();
      spotted = (p.getStringList('spotted') ?? []).toSet();
      voiceOn = p.getBool('voiceOn') ?? true;
      soundsOn = p.getBool('soundsOn') ?? true;
      windDownMinutes = p.getInt('windDown') ?? 0;
      everBuilt = p.getBool('everBuilt') ?? false;
      final savedFleet = p.getStringList('fleet');
      if (savedFleet != null) {
        fleet = {
          VehicleType.towTruck,
          for (final n in savedFleet)
            ...VehicleType.values.where((v) => v.name == n),
        };
      }
      final rawSteps = p.getString('projectSteps');
      if (rawSteps != null) {
        projectSteps = (jsonDecode(rawSteps) as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toInt()));
      }
      completed = (p.getStringList('completed') ?? []).toSet();
      final rawStyle = p.getString('vehicleStyle');
      if (rawStyle != null) {
        final m = jsonDecode(rawStyle) as Map<String, dynamic>;
        for (final v in VehicleType.values) {
          final e = m[v.name] as Map<String, dynamic>?;
          if (e == null) continue;
          final c = e['c'] as num?;
          if (c != null) vehicleColors[v] = Color(c.toInt());
          final b = e['b'] as String?;
          final kind = StickerKind.values.where((k) => k.name == b);
          if (kind.isNotEmpty) vehicleBadges[v] = kind.first;
        }
      }
      ageBand = AgeBand.values[(p.getInt('ageBand') ?? 1)
          .clamp(0, AgeBand.values.length - 1)];
    } catch (_) {
      // Corrupt or missing prefs: start fresh.
    }
    Voice.instance.enabled = voiceOn;
    Sfx.enabled = soundsOn;
    sessionStart = DateTime.now();
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setInt('stars', stars);
    await p.setString('childName', childName);
    await p.setInt('driver', driver.index);
    await p.setInt('bodyColor', bodyColor.toARGB32());
    await p.setInt('wheels', wheels.index);
    await p.setString(
        'stickers', jsonEncode(stickers.map((s) => s.toJson()).toList()));
    await p.setStringList('learned', learned.map((k) => k.name).toList());
    await p.setStringList('spotted', spotted.toList());
    await p.setBool('voiceOn', voiceOn);
    await p.setBool('soundsOn', soundsOn);
    await p.setInt('windDown', windDownMinutes);
    await p.setBool('everBuilt', everBuilt);
    await p.setStringList('completed', completed.toList());
    await p.setInt('ageBand', ageBand.index);
    await p.setStringList('fleet', fleet.map((v) => v.name).toList());
    await p.setString('projectSteps', jsonEncode(projectSteps));
    await p.setString(
        'vehicleStyle',
        jsonEncode({
          for (final v in {...vehicleColors.keys, ...vehicleBadges.keys})
            v.name: {
              if (vehicleColors[v] != null) 'c': vehicleColors[v]!.toARGB32(),
              if (vehicleBadges[v] != null) 'b': vehicleBadges[v]!.name,
            },
        }));
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  // --- Build ---------------------------------------------------------------

  void startBuild() {
    built = {};
    notifyListeners();
  }

  void buildPart(PartKind kind) {
    built.add(kind);
    learned.add(kind);
    if (isBuilt) everBuilt = true;
    _changed();
  }

  // --- Missions ------------------------------------------------------------

  /// The next mission not yet done, in order. Null when all are done.
  Mission? get nextMission {
    for (final m in missions) {
      if (!completed.contains(m.id)) return m;
    }
    return null;
  }

  /// Missions the child can pick: everything done plus the next one.
  bool isUnlocked(Mission m) {
    final i = missions.indexOf(m);
    return i == 0 || completed.contains(m.id) || completed.contains(missions[i - 1].id);
  }

  void completeMission(Mission m, {int stars = 3}) {
    completed.add(m.id);
    this.stars += stars;
    _changed();
  }

  // --- Town ---------------------------------------------------------------

  int stepsDone(TownProject p) => projectSteps[p.id] ?? 0;
  bool projectDone(TownProject p) => stepsDone(p) >= p.steps.length;

  bool areaOpen(Area a) =>
      a == Area.garageStreet || projects.any((p) => p.opens == a && projectDone(p));

  /// Projects the child can work on now: in an open area and not finished.
  List<TownProject> get openProjects =>
      projects.where((p) => areaOpen(p.area) && !projectDone(p)).toList();

  void addToFleet(VehicleType v) {
    fleet.add(v);
    _changed();
  }

  /// Marks the next step done. Finishing the project gives 5 stars.
  void finishStep(TownProject p) {
    final n = stepsDone(p) + 1;
    projectSteps[p.id] = n;
    if (n >= p.steps.length) stars += 5;
    _changed();
  }

  void setAgeBand(AgeBand a) {
    ageBand = a;
    _changed();
  }

  void setCraneDown(bool v) {
    craneDown = v;
    notifyListeners();
  }

  // --- Rewards -------------------------------------------------------------

  void addStars(int n) {
    stars += n;
    _changed();
  }

  // --- Customisation -------------------------------------------------------

  void setName(String name) {
    childName = name.trim();
    if (childName.length > 12) childName = childName.substring(0, 12);
    _changed();
  }

  void setDriver(DriverKind d) {
    driver = d;
    _changed();
  }

  void setColor(Color c) {
    bodyColor = c;
    _changed();
  }

  void setVehicleColor(VehicleType v, Color c) {
    vehicleColors[v] = c;
    _changed();
  }

  /// Puts a vehicle back to its usual paint.
  void clearVehicleColor(VehicleType v) {
    vehicleColors.remove(v);
    _changed();
  }

  /// Sets or (with null) removes a vehicle's badge sticker.
  void setVehicleBadge(VehicleType v, StickerKind? k) {
    if (k == null) {
      vehicleBadges.remove(v);
    } else {
      vehicleBadges[v] = k;
    }
    _changed();
  }

  void setWheels(WheelStyle w) {
    wheels = w;
    _changed();
  }

  void addSticker(PlacedSticker s) {
    if (stickers.length >= 10) stickers.removeAt(0);
    stickers.add(s);
    _changed();
  }

  void removeSticker(PlacedSticker s) {
    stickers.remove(s);
    _changed();
  }

  void clearStickers() {
    stickers = [];
    _changed();
  }

  void setDirty(bool v) {
    dirty = v;
    notifyListeners();
  }

  /// Returns true the first time an item is spotted.
  bool spot(String id) {
    if (spotted.contains(id)) return false;
    spotted.add(id);
    stars += 1;
    _changed();
    return true;
  }

  // --- Parent settings -----------------------------------------------------

  void setVoice(bool v) {
    voiceOn = v;
    Voice.instance.enabled = v;
    if (!v) Voice.instance.stop();
    _changed();
  }

  void setSounds(bool v) {
    soundsOn = v;
    Sfx.enabled = v;
    _changed();
  }

  void setWindDown(int minutes) {
    windDownMinutes = minutes;
    sessionStart = DateTime.now();
    _changed();
  }

  void extendSession() {
    sessionStart = DateTime.now();
    notifyListeners();
  }

  void resetProgress() {
    stars = 0;
    learned = {};
    spotted = {};
    completed = {};
    fleet = {VehicleType.towTruck};
    projectSteps = {};
    stickers = [];
    wheels = WheelStyle.classic;
    bodyColor = paintChoices[1].color;
    vehicleColors = {};
    vehicleBadges = {};
    _changed();
  }
}

/// Makes [GameState] available to every widget below it.
class GameScope extends InheritedNotifier<GameState> {
  const GameScope({super.key, required GameState state, required super.child})
      : super(notifier: state);

  /// Rebuilds the caller when state changes.
  static GameState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GameScope>()!.notifier!;

  /// Reads state without subscribing (use in callbacks).
  static GameState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<GameScope>()!.notifier!;
}
