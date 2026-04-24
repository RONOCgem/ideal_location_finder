import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:ideal_location_finder/mapping/point_of_interest.dart';
import 'package:ideal_location_finder/mapping/region.dart';
import 'package:latlong2/latlong.dart';

import 'layer.dart';

enum HeatmapBoundsMode {
  radiusFromHome,
  fitToSelectedPois,
}

class HeatmapSettings {
  final HeatmapBoundsMode mode;
  final double radiusMeters;
  final double gridSizeMeters;
  final double boundsPaddingMeters;

  final bool useKmlRegions;   // NEW
  final List<String> kmlPaths; // optional metadata

  final bool showHeatDebug;
  final double heatOpacity;

  HeatmapSettings({
    required this.mode,
    required this.radiusMeters,
    required this.gridSizeMeters,
    this.boundsPaddingMeters = 500,
    this.useKmlRegions = false,
    this.kmlPaths = const [],
    this.showHeatDebug = false,
    this.heatOpacity = 0.5,
  });

  HeatmapSettings copyWith({
    HeatmapBoundsMode? mode,
    double? radiusMeters,
    double? gridSizeMeters,
    double? boundsPaddingMeters,
    bool? useKmlRegions,
    List<String>? kmlPaths,
    bool? showHeatDebug,
    double? heatOpacity,
  }) {
    return HeatmapSettings(
      mode: mode ?? this.mode,
      radiusMeters: radiusMeters ?? this.radiusMeters,
      gridSizeMeters: gridSizeMeters ?? this.gridSizeMeters,
      boundsPaddingMeters:
      boundsPaddingMeters ?? this.boundsPaddingMeters,
      useKmlRegions: useKmlRegions ?? this.useKmlRegions,
      kmlPaths: kmlPaths ?? this.kmlPaths,
      showHeatDebug: showHeatDebug ?? this.showHeatDebug,
      heatOpacity: heatOpacity ?? this.heatOpacity,
    );
  }
}

class HeatmapRenderer {
  final HeatmapSettings settings;

  HeatmapRenderer({
    required this.settings,
  });

  List<Polygon> build({
    required List<LayerModel> layers,
    required List<GridCell> grid,
    required List<Region> regions,
  }) {
    if (settings.useKmlRegions) {
      scoreRegionsWithLayers(regions, layers);
      return buildRegionHeatPolygons(regions, settings.heatOpacity);
    }

    scoreGridWithLayers(grid, layers, regions);
    return buildGridPolygons(grid, settings.gridSizeMeters, settings.heatOpacity);
  }
}

abstract class HeatTarget {
  String get id;
  LatLng get centroid;

  double get score;
  set score(double value);
}

/*
  Heatmap bounding
 */
const double earthRadius = 6378137; // meters

LatLngBounds resolveBounds(
    HeatmapSettings settings,
    LatLng home,
    List<PoI> pois,
    ) {
  switch (settings.mode) {
    case HeatmapBoundsMode.radiusFromHome:
      return buildRadiusBounds(home, settings.radiusMeters);

    case HeatmapBoundsMode.fitToSelectedPois:
      return buildPoiBounds(pois, settings.boundsPaddingMeters);
  }
}

LatLngBounds buildRadiusBounds(
    LatLng home,
    double radiusMeters,
    ) {

  final latDelta = (radiusMeters / earthRadius) * (180 / pi);
  final lngDelta = latDelta / cos(home.latitude * pi / 180);

  return LatLngBounds(
    LatLng(home.latitude - latDelta, home.longitude - lngDelta),
    LatLng(home.latitude + latDelta, home.longitude + lngDelta),
  );
}

LatLngBounds buildPoiBounds(List<PoI> pois, double paddingMeters) {
  double minLat = pois.first.lat;
  double maxLat = pois.first.lat;
  double minLng = pois.first.lng;
  double maxLng = pois.first.lng;

  for (final p in pois) {
    minLat = min(minLat, p.lat);
    maxLat = max(maxLat, p.lat);
    minLng = min(minLng, p.lng);
    maxLng = max(maxLng, p.lng);
  }

  // crude padding (we refine later with projection)
  final latPad = paddingMeters / 111000;

  return LatLngBounds(
    LatLng(minLat - latPad, minLng - latPad),
    LatLng(maxLat + latPad, maxLng + latPad),
  );
}

/*
  GRID DEFINITION
 */
class GridCell implements HeatTarget {
  @override
  final String id;

  final double lat;
  final double lng;

  @override
  double score;

  GridCell({
    required this.id,
    required this.lat,
    required this.lng,
    this.score = 0,
  });

  @override
  LatLng get centroid => LatLng(lat, lng);
}

double metersToLat(double meters) {
  return (meters / earthRadius) * (180 / pi);
}

double metersToLng(double meters, double lat) {
  return (meters / (earthRadius * cos(lat * pi / 180))) * (180 / pi);
}

String buildCellId(int x, int y) => "$x:$y";

List<GridCell> generateGrid({
  required LatLngBounds bounds,
  required double gridSizeMeters,
}) {
  final cells = <GridCell>[];

  final originLat = bounds.southWest.latitude;
  final originLng = bounds.southWest.longitude;

  final latStep = metersToLat(gridSizeMeters);

  int y = 0;
  for (double lat = originLat;
  lat <= bounds.northEast.latitude;
  lat += latStep, y++) {

    final lngStep = metersToLng(gridSizeMeters, lat);

    int x = 0;
    for (double lng = originLng;
    lng <= bounds.northEast.longitude;
    lng += lngStep, x++) {

      cells.add(
        GridCell(
          id: "$x:$y",
          lat: lat,
          lng: lng,
          score: 0,
        ),
      );
    }
  }

  return cells;
}

List<LatLng> boundsToPolygon(LatLngBounds b) {
  return [
    b.northWest,
    b.northEast,
    b.southEast,
    b.southWest,
    b.northWest, // close loop
  ];
}

List<LatLng> cellToPolygon(
    double lat,
    double lng,
    double sizeMeters,
    ) {
  final dLat = metersToLat(sizeMeters);
  final dLng = metersToLng(sizeMeters, lat);

  return [
    LatLng(lat, lng),
    LatLng(lat, lng + dLng),
    LatLng(lat + dLat, lng + dLng),
    LatLng(lat + dLat, lng),
    LatLng(lat, lng),
  ];
}

List<Polyline> buildGridLines(List<GridCell> cells, double sizeMeters) {
  return cells.map((cell) {
    return Polyline(
      points: cellToPolygon(cell.lat, cell.lng, sizeMeters),
      color: Colors.black.withValues(alpha: 0.3),
      strokeWidth: 0.5,
    );
  }).toList();
}

List<Polygon> buildGridPolygons(
    List<GridCell> cells,
    double sizeMeters,
    double opacity,
    ) {
  return cells.map((cell) {
    return Polygon(
      points: cellToPolygon(
        cell.lat,
        cell.lng,
        sizeMeters,
      ),
      color: getHeatColor(cell.score, opacity),
      borderStrokeWidth: 0,
    );
  }).toList();
}

final Distance _distance = Distance();

double distance(GridCell cell, PoI poi) {
  return _distance.as(
    LengthUnit.Meter,
    LatLng(cell.lat, cell.lng),
    LatLng(poi.lat, poi.lng),
  );
}

/*
  DECAY FUNCTIONS
 */
enum DecayMode {
  linear,
  exponential,
  gaussian,
  inverseSquare,
}

double evaluateDecay(
    DecayMode mode,
    double distance,
    double scale,
    ) {
  switch (mode) {
    case DecayMode.linear:
      if (distance >= scale) return 0;
      return 1 - (distance / scale);

    case DecayMode.exponential:
      return exp(-distance / scale);

    case DecayMode.gaussian:
      return exp(-(distance * distance) / (2 * scale * scale));

    case DecayMode.inverseSquare:
      return 1 / (1 + (distance * distance) / (scale * scale));
  }
}

double linearDecay(double d) {
  const maxDistance = 1000.0;

  if (d >= maxDistance) return 0.0;
  return 1.0 - (d / maxDistance);
}

DecayFunction exponentialDecay(double k) {
  return (double d) {
    return exp(-d / k);
  };
}

DecayFunction gaussianDecay(double sigma) {
  return (double d) {
    return exp(-(d * d) / (2 * sigma * sigma));
  };
}

DecayFunction inverseSquare(double scale) {
  return (double d) {
    return 1.0 / (1.0 + (d * d) / (scale * scale));
  };
}

/*
  COMBINED VIEW LOGIC
 */
double computeCellScore({
  required LatLng point,
  required String cellId,
  required List<LayerModel> layers,
  required List<Region> regions,
}) {
  double score = 0;

  // 🔥 find region ONCE (important for perf)
  final region = findRegionAtPoint(point, regions);

  for (final layer in layers) {
    switch (layer.type) {
      case LayerType.poi:
        score += scoreFromPoiLayer(
          point: point,
          layer: layer,
        );
        break;

      case LayerType.region:
        if (region != null) {
          score += scoreFromRegionLayer(
            regionId: region.id,
            layer: layer,
          );
        }
        break;
    }
  }

  return score.clamp(-1.0, 1.0);
}

double computeLayerInfluence({
  required double distance,
  required LayerModel layer,
}) {
  double base = evaluateDecay(
    layer.decayMode,
    distance,
    layer.decayScale,
  );

  // apply sentiment
  if (layer.influence == LayerInfluence.negative) {
    base = -base;
  }

  return base * layer.vibeWeight;
}

double scoreFromPoiLayer({
  required LatLng point,
  required LayerModel layer,
}) {
  double score = 0;

  for (final poi in layer.pois) {
    final d = _distance.as(
      LengthUnit.Meter,
      point,
      LatLng(poi.lat, poi.lng),
    );

    double influence = computeLayerInfluence(
      distance: d,
      layer: layer,
    );

    influence *= poi.normalizedRating;

    score += influence;
  }

  return score;
}

/*
  REGION SCORING METHODS
 */
double scoreFromRegionLayer({
  required String regionId,
  required LayerModel layer,
}) {
  final raw = layer.regionValues[regionId] ?? 0.0;

  double value = raw;

  // apply influence direction
  if (layer.influence == LayerInfluence.negative) {
    value *= -1;
  }

  return value * layer.vibeWeight;
}

void scoreGridWithLayers(
    List<GridCell> grid,
    List<LayerModel> layers,
    List<Region> regions,
    ) {
  for (final cell in grid) {
    cell.score = computeCellScore(
      point: cell.centroid,
      cellId: cell.id,
      layers: layers,
      regions: regions,
    );
  }

  _normalizeGrid(grid);
}

void scoreRegionsWithLayers(
    List<Region> regions,
    List<LayerModel> layers,
    ) {
  for (final region in regions) {
    double score = 0;

    for (final layer in layers) {
      switch (layer.type) {
        case LayerType.poi:
          score += scoreFromPoiLayer(
            point: computePolygonCentroid(region.outer),
            layer: layer,
          );
          break;

        case LayerType.region:
          score += scoreFromRegionLayer(
            regionId: region.id,
            layer: layer,
          );
          break;
      }
    }

    region.score = score;
  }

  _normalizeRegions(regions);
}

void _normalizeGrid(List<GridCell> grid) {

  return;

  if (grid.isEmpty) return;

  double min = grid.first.score;
  double max = grid.first.score;

  for (final c in grid) {
    min = c.score < min ? c.score : min;
    max = c.score > max ? c.score : max;
  }

  final range = (max - min);
  if (range == 0) return;

  for (final c in grid) {
    final normalized = ((c.score - min) / range) * 2 - 1;
    c.score = normalized.clamp(-1.0, 1.0);
  }
}

void _normalizeRegions(List<Region> regions) {

  return;

  if (regions.isEmpty) return;

  double min = regions.first.score;
  double max = regions.first.score;

  for (final r in regions) {
    min = r.score < min ? r.score : min;
    max = r.score > max ? r.score : max;
  }

  final range = (max - min);
  if (range == 0) return;

  for (final r in regions) {
    final normalized = ((r.score - min) / range) * 2 - 1;
    r.score = normalized.clamp(-1.0, 1.0);
  }
}

void normalizeDirectional(List<GridCell> grid) {
  double maxPos = 0;
  double maxNeg = 0;

  for (final c in grid) {
    if (c.score > 0) maxPos = max(maxPos, c.score);
    if (c.score < 0) maxNeg = max(maxNeg, -c.score);
  }

  for (final c in grid) {
    if (c.score > 0 && maxPos > 0) {
      c.score = c.score / maxPos;
    } else if (c.score < 0 && maxNeg > 0) {
      c.score = -(-c.score / maxNeg);
    }
  }
}

/*
  HELPERS
 */

double clampScore(double value) {
  return value.clamp(-1.0, 1.0);
}

Color getHeatColor(double score, double opacity) {
  final normalized = (score + 1) / 2;

  Color base;

  if (normalized < 0.5) {
    base = Color.lerp(Colors.red, Colors.yellow, normalized * 2)!;
  } else {
    base = Color.lerp(
      Colors.yellow,
      Colors.green,
      (normalized - 0.5) * 2,
    )!;
  }

  return base.withValues(alpha: opacity);
}

