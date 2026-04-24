import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:ideal_location_finder/mapping/point_of_interest.dart';
import 'package:ideal_location_finder/mapping/region.dart';

import 'heatmap.dart';

typedef DecayFunction = double Function(double distance);

enum LayerInfluence { positive, negative }

enum LayerType {
  poi,
  region,
}

class LayerModel {
  final String id;
  final String name;

  final LayerType type;

  // -------------------
  // VISUALS
  // -------------------
  final int colorValue;
  final IconData pinIcon;

  // -------------------
  // BEHAVIOUR
  // -------------------
  final LayerInfluence influence;
  final double vibeWeight;

  // -------------------
  // POI DATA (for poi layers)
  // -------------------
  final List<PoI> pois;

  // -------------------
  // FIELD DATA (for field layers)
  // -------------------
  final Map<String, double> fieldValues;
  // key = gridCellId

  // -------------------
  // REGION DATA (for region layers)
  // -------------------
  final List<Region> regions;

  // -------------------
  // DECAY (only used for PoI)
  // -------------------
  final DecayMode decayMode;
  final double decayScale;

  final bool isSelectedForCombo;

  LayerModel({
    required this.id,
    required this.name,
    required this.type,
    required this.colorValue,
    required this.pinIcon,
    required this.influence,
    required this.vibeWeight,

    this.pois = const [],
    this.fieldValues = const {},
    this.regions = const [],

    this.decayMode = DecayMode.linear,
    this.decayScale = 1000,

    this.isSelectedForCombo = false,
  });

  Color get color => Color(colorValue);

  LayerModel copyWith({
    String? name,
    LayerType? type,
    int? colorValue,
    IconData? pinIcon,
    LayerInfluence? influence,
    double? vibeWeight,
    List<PoI>? pois,
    Map<String, double>? fieldValues,
    List<Region>? regions,
    DecayMode? decayMode,
    double? decayScale,
    bool? isSelectedForCombo,
  }) {
    return LayerModel(
      id: id,
      name: name ?? this.name,
      type: type ?? this.type,
      colorValue: colorValue ?? this.colorValue,
      pinIcon: pinIcon ?? this.pinIcon,
      influence: influence ?? this.influence,
      vibeWeight: vibeWeight ?? this.vibeWeight,
      pois: pois ?? this.pois,
      fieldValues: fieldValues ?? this.fieldValues,
      regions: regions ?? this.regions,
      decayMode: decayMode ?? this.decayMode,
      decayScale: decayScale ?? this.decayScale,
      isSelectedForCombo:
      isSelectedForCombo ?? this.isSelectedForCombo,
    );
  }
}

const List<IconData> layerPinIcons = [
  Icons.location_pin,
  Icons.favorite,
  Icons.restaurant,
  Icons.local_bar_sharp,
  Icons.fitness_center,
  Icons.park,
  Icons.store,
  Icons.train,
  Icons.local_hospital,
  Icons.local_police,
  Icons.school,
  Icons.person_pin,
];

const List<String> layerPinLabels = [
  'Location',
  'Favorite',
  'Restaurant',
  'Bar',
  'Gym',
  'Park',
  'Store',
  'Train',
  'Hospital',
  'Police',
  'School',
  'Person',
];

Color getLayerColor(String id) {
  final hash = id.hashCode;
  final hue = (hash % 360).toDouble();
  return HSVColor.fromAHSV(1.0, hue, 0.7, 0.9).toColor();
}

/*
  IMPORT LAYER
 */

