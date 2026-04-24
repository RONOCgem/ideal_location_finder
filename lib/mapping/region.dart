import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:ideal_location_finder/mapping/point_of_interest.dart';
import 'package:latlong2/latlong.dart';

import '../state/app_state.dart';
import 'heatmap.dart';

/*
  TYPE SHIT
 */
class Region implements HeatTarget {
  @override
  final String id;
  final String name;
  final List<LatLng> outer;
  final List<List<LatLng>> holes;

  @override
  double score;

  Region({
    required this.id,
    required this.name,
    required this.outer,
    this.holes = const [],
    this.score = 0,
  });

  @override
  LatLng get centroid => computePolygonCentroid(outer);
}

LatLng computeCentroid(List<LatLng> points) {
  double lat = 0;
  double lng = 0;

  for (final p in points) {
    lat += p.latitude;
    lng += p.longitude;
  }

  return LatLng(lat / points.length, lng / points.length);
}

LatLng computePolygonCentroid(List<LatLng> points) {
  if (points.length < 3) {
    // fallback to simple centroid
    return computeCentroid(points);
  }

  double area = 0;
  double cx = 0;
  double cy = 0;

  for (int i = 0; i < points.length; i++) {
    final p1 = points[i];
    final p2 = points[(i + 1) % points.length];

    final x1 = p1.longitude;
    final y1 = p1.latitude;
    final x2 = p2.longitude;
    final y2 = p2.latitude;

    final f = (x1 * y2) - (x2 * y1);

    area += f;
    cx += (x1 + x2) * f;
    cy += (y1 + y2) * f;
  }

  area *= 0.5;

  if (area == 0) {
    return computeCentroid(points);
  }

  cx /= (6 * area);
  cy /= (6 * area);

  return LatLng(cy, cx);
}

/*
  VALIDITY AND CHECKS
 */
bool polygonFullyInsideBounds(List<LatLng> polygon, LatLngBounds bounds) {
  for (final p in polygon) {
    if (!_pointInBounds(p, bounds)) {
      return false;
    }
  }
  return true;
}

bool _pointInBounds(LatLng p, LatLngBounds b) {
  return p.latitude >= b.southWest.latitude &&
      p.latitude <= b.northEast.latitude &&
      p.longitude >= b.southWest.longitude &&
      p.longitude <= b.northEast.longitude;
}

List<LatLng> ensureClosed(List<LatLng> pts) {
  if (pts.isEmpty) return pts;

  if (pts.first != pts.last) {
    return [...pts, pts.first];
  }
  return pts;
}

/*
  DRAWING STUFF
 */
List<Polygon> buildRegionPolygons(List<Region> regions) {
  return regions.map((r) {
    return Polygon(
      points: r.outer,
      holePointsList: r.holes.isEmpty ? null : r.holes,
      // color: Colors.red.withValues(alpha: 0.2),
      borderColor: Colors.black.withValues(alpha: 0.6),
      borderStrokeWidth: 1,
    );
  }).toList();
}

List<Polygon> buildRegionHeatPolygons(List<Region> regions, double opacity) {
  return regions.map((r) {
    return Polygon(
      points: r.outer,
      holePointsList: r.holes.isEmpty ? null : r.holes,

      color: getHeatColor(r.score, opacity),

      borderColor: Colors.black.withValues(alpha: 0.6),
      borderStrokeWidth: 1,
    );
  }).toList();
}

/*
  Region finding
 */

Region? findRegionAtPoint(LatLng point, List<Region> regions) {
  for (final r in regions) {
    if (pointInPolygon(point, r.outer)) {
      return r;
    }
  }
  return null;
}

void showRegionDetails(BuildContext context, Region region, AppState state) {
  final layers = state.layers.where((l) => l.isSelectedForCombo);

  final center = computePolygonCentroid(region.outer);

  final breakdown = layers.map((layer) {
    final score = computeCellScore(
      point: center,
      cellId: region.id,
      layers: [layer],
      regions: [region],
    );

    return MapEntry(layer, score);
  }).toList();

  showDialog(
    context: context,
    builder: (_) {
      return AlertDialog(
        title: Text(region.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("Total: ${region.score.toStringAsFixed(2)}"),
            const SizedBox(height: 12),

            ...breakdown.map((entry) {
              final layer = entry.key;
              final score = entry.value;

              return ListTile(
                leading: Icon(layer.pinIcon, color: layer.color),
                title: Text(layer.name),
                trailing: Text(score.toStringAsFixed(2)),
              );
            }),
          ],
        ),
      );
    },
  );
}

extension RegionScore on Region {
  Region copyWithScore(double score) {
    return Region(id: id, name: name, outer: outer, holes: holes)
      ..score = score;
  }
}
