import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../state/app_state.dart';
import 'layer.dart';

class PoI {
  final String id;
  final String name;
  final double lat;
  final double lng;

  /// 0–10 or 0–5 (normalise later to 0–1)
  final double rating;

  PoI({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    this.rating = 5.0,
  });

  double get normalizedRating => rating / 5.0;

  PoI copyWith({
    String? name,
    double? rating,
  }) {
    return PoI(
      id: id,
      name: name ?? this.name,
      lat: lat,
      lng: lng,
      rating: rating ?? this.rating,
    );
  }
}

/*
  INSIDE TESTING
 */

class LocatedPoi {
  final PoI poi;
  final LayerModel layer;

  LocatedPoi(this.poi, this.layer);
}

bool pointInPolygon(LatLng point, List<LatLng> polygon) {
  int intersectCount = 0;

  for (int j = 0; j < polygon.length - 1; j++) {
    final a = polygon[j];
    final b = polygon[j + 1];

    if (((a.latitude > point.latitude) != (b.latitude > point.latitude)) &&
        (point.longitude <
            (b.longitude - a.longitude) *
                (point.latitude - a.latitude) /
                (b.latitude - a.latitude) +
                a.longitude)) {
      intersectCount++;
    }
  }

  return (intersectCount % 2) == 1;
}

List<LocatedPoi> findPinsNearPoint(LatLng point, AppState state) {

  final metersPerPixel =
      156543.04 *
          cos(point.latitude * pi / 180) /
          pow(2, state.zoom.floor());
  final distance = Distance();

  const pixelRadius = 25.0;

  final threshold = metersPerPixel * pixelRadius;

  final results = <LocatedPoi>[];

  for (final layer in state.layers) {
    for (final poi in layer.pois) {
      final d = distance.as(
        LengthUnit.Meter,
        point,
        LatLng(poi.lat, poi.lng),
      );

      if (d < threshold) {
        results.add(LocatedPoi(poi, layer));
      }
    }
  }

  return results;
}

void showPinDetails(
    BuildContext context,
    String layerId,
    PoI poi,
    AppStateNotifier notifier,
    ) {
  final controller = TextEditingController(text: poi.name);

  double poiRating = poi.rating;

  showDialog(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: const Text("Pin Details"),

            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: controller),

                const SizedBox(height: 16),

                Slider(

                  value: poiRating,
                  min: 0,
                  max: 5,
                  divisions: 10,
                  label: poiRating.toStringAsFixed(1),
                  onChanged: (value) {
                    setState(() {
                      poiRating = value;
                    });

                    notifier.updatePoiRating(
                      layerId,
                      poi.id,
                      value,
                    );
                  },
                ),
              ],
            ),

            actions: [
              TextButton(
                onPressed: () {
                  notifier.removePoi(layerId, poi.id);
                  Navigator.pop(context);
                },
                child: const Text("Delete"),
              ),

              TextButton(
                onPressed: () {
                  notifier.renamePoi(
                    layerId,
                    poi.id,
                    controller.text,
                  );
                  Navigator.pop(context);
                },
                child: const Text("Save"),
              ),
            ],
          );
        },
      );
    },
  );
}

/*
LOCATION SEARCHING
 */

// Future<List<PoI>> searchLocations(String query) async {
//   final url =
//       'https://nominatim.openstreetmap.org/search?q=$query&format=json&limit=10';
//
//   final response = await http.get(Uri.parse(url));
//
//   final data = jsonDecode(response.body);
//
//   return data.map<PoI>((item) {
//     return PoI(
//       id: item['place_id'].toString(),
//       name: item['display_name'],
//       lat: double.parse(item['lat']),
//       lng: double.parse(item['lon']),
//       rating: 2.5, // default (no rating available)
//     );
//   }).toList();
// }