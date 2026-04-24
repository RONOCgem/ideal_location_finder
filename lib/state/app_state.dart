import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../mapping/heatmap.dart';
import '../mapping/layer.dart';
import '../mapping/point_of_interest.dart';
import '../mapping/region.dart';

enum RenderMode { single, combo }

class AppState {
  final List<LayerModel> layers;
  final String? activeLayerId;
  final RenderMode renderMode;

  final LatLng homeLocation;
  final double zoom;

  final HeatmapSettings heatmapSettings;

  final List<Region> regions;

  AppState({
    required this.layers,
    this.activeLayerId,
    required this.renderMode,
    required this.homeLocation,
    required this.zoom,
    required this.heatmapSettings,
    this.regions = const [],
  });

  LayerModel? get activeLayer {
    try {
      return layers.firstWhere((l) => l.id == activeLayerId);
    } catch (_) {
      return null;
    }
  }

  AppState copyWith({
    List<LayerModel>? layers,
    String? activeLayerId,
    RenderMode? renderMode,

    LatLng? homeLocation,
    double? zoom,

    HeatmapSettings? heatmapSettings,

    List<Region>? regions,
  }) {
    return AppState(
      layers: layers ?? this.layers,
      activeLayerId: activeLayerId ?? this.activeLayerId,
      renderMode: renderMode ?? this.renderMode,
      homeLocation: homeLocation ?? this.homeLocation,
      zoom: zoom ?? this.zoom,
      heatmapSettings: heatmapSettings ?? this.heatmapSettings,
      regions: regions ?? this.regions,
    );
  }
}

class AppStateNotifier extends StateNotifier<AppState> {
  AppStateNotifier()
    : super(
        AppState(
          layers: [],
          homeLocation: LatLng(51.5074, -0.1278),
          zoom: 13.0,
          renderMode: RenderMode.single,
          heatmapSettings: HeatmapSettings(
            mode: HeatmapBoundsMode.radiusFromHome,
            radiusMeters: 1000,
            gridSizeMeters: 100,
            useKmlRegions: false,
            showHeatDebug: false,
            heatOpacity: 0.5,
          ),
        ),
      );

  void addLayer(String name) {
    final newLayer = LayerModel(
      id: DateTime.now().toIso8601String(),
      name: name,
      type: LayerType.poi,

      // ✅ default
      pois: [],
      regionValues: {},

      vibeWeight: 1.0,
      colorValue: getLayerColor(name).toARGB32(),
      pinIcon: Icons.location_pin,

      influence: LayerInfluence.positive,

      decayMode: DecayMode.linear,
      decayScale: 1000,
    );

    state = state.copyWith(
      layers: [...state.layers, newLayer],
      activeLayerId: newLayer.id,
    );
  }

  void addLayerFull({
    required String name,
    required LayerType type,
    required int color,
    required IconData icon,
    required LayerInfluence influence,
  }) {
    final newLayer = LayerModel(
      id: DateTime.now().toIso8601String(),
      name: name,
      type: type,

      pois: [],
      regionValues: {},

      vibeWeight: 1.0,
      colorValue: color,
      pinIcon: icon,

      influence: influence,

      decayMode: DecayMode.linear,
      decayScale: 1000,
    );

    state = state.copyWith(
      layers: [...state.layers, newLayer],
      activeLayerId: newLayer.id,
    );
  }

  void setZoom(double zoom) {
    if ((zoom - state.zoom).abs() < 0.05) return;

    state = state.copyWith(zoom: zoom);
  }

  void addRegions(List<Region> newRegions) {
    state = state.copyWith(regions: [...state.regions, ...newRegions]);
  }

  void setRegions(List<Region> newRegions) {
    state = state.copyWith(regions: newRegions);
  }

  void setActiveLayer(String id) {
    state = state.copyWith(activeLayerId: id, renderMode: RenderMode.single);
  }

  void toggleLayerSelection(String id, bool value) {
    final updated = state.layers.map((layer) {
      if (layer.id == id) {
        return layer.copyWith(isSelectedForCombo: value);
      }
      return layer;
    }).toList();

    state = state.copyWith(layers: updated);
  }

  void setRenderMode(RenderMode mode) {
    state = state.copyWith(renderMode: mode);
  }

  void updateVibeWeight(String id, double weight) {
    final updated = state.layers.map((layer) {
      if (layer.id == id) {
        return layer.copyWith(vibeWeight: weight);
      }
      return layer;
    }).toList();

    state = state.copyWith(layers: updated);
  }

  void updateLayerSettings(
    String id,
    String name,
    double vibe,
    LayerInfluence influence,
    DecayMode decayMode,
    double decayScale,
    int colorValue,
    IconData pinIcon,
  ) {
    final updated = state.layers.map((layer) {
      if (layer.id == id) {
        return layer.copyWith(
          name: name,
          vibeWeight: vibe,
          influence: influence,
          decayMode: decayMode,
          decayScale: decayScale,
          colorValue: colorValue,
          pinIcon: pinIcon,
        );
      }
      return layer;
    }).toList();

    state = state.copyWith(layers: updated);
  }

  void setHomeLocation(LatLng location) {
    state = state.copyWith(homeLocation: location);
  }

  void addPoiToActiveLayer(PoI poi) {
    final activeId = state.activeLayerId;
    if (activeId == null) return;

    final updated = state.layers.map((layer) {
      if (layer.id == activeId) {
        return layer.copyWith(pois: [...layer.pois, poi]);
      }
      return layer;
    }).toList();

    state = state.copyWith(layers: updated);
  }

  void updatePoiRating(String layerId, String poiId, double newRating) {
    state = state.copyWith(
      layers: state.layers.map((layer) {
        if (layer.id != layerId) return layer;

        return layer.copyWith(
          pois: layer.pois.map((poi) {
            if (poi.id != poiId) return poi;

            return poi.copyWith(rating: newRating);
          }).toList(),
        );
      }).toList(),
    );
  }

  void removePoi(String layerId, String poiId) {
    state = state.copyWith(
      layers: state.layers.map((layer) {
        if (layer.id != layerId) return layer;

        return layer.copyWith(
          pois: layer.pois.where((poi) => poi.id != poiId).toList(),
        );
      }).toList(),
    );
  }

  void renamePoi(String layerId, String poiId, String newName) {
    state = state.copyWith(
      layers: state.layers.map((layer) {
        if (layer.id != layerId) return layer;

        return layer.copyWith(
          pois: layer.pois.map((poi) {
            if (poi.id != poiId) return poi;

            return poi.copyWith(name: newName);
          }).toList(),
        );
      }).toList(),
    );
  }

  void updateHeatmapSettings(HeatmapSettings newSettings) {
    state = state.copyWith(heatmapSettings: newSettings);
  }

  void toggleHeatDebug() {
    state = state.copyWith(
      heatmapSettings: state.heatmapSettings.copyWith(
        showHeatDebug: !state.heatmapSettings.showHeatDebug,
      ),
    );
  }

  void setHeatOpacity(double value) {
    state = state.copyWith(
      heatmapSettings: state.heatmapSettings.copyWith(
        heatOpacity: value.clamp(0.0, 1.0),
      ),
    );
  }

  /*
    CSV LAYER IMPORT
   */
  Future<void> importCsvAsRegionLayer({
    required File file,
    required String layerName,
    required LayerInfluence influence,
    required String linkColumn,
    required List<String> valueColumns,
    String? splitColumn,
  }) async {
    final rows = await file
        .openRead()
        .transform(utf8.decoder)
        .transform(csv.decoder)
        .toList();

    if (rows.isEmpty) return;

    final headers = rows.first.map((e) => e.toString()).toList();

    final linkIdx = headers.indexOf(linkColumn);
    final splitIdx =
    splitColumn != null ? headers.indexOf(splitColumn) : null;

    final valueIdxs = valueColumns
        .map((c) => headers.indexOf(c))
        .where((i) => i != -1)
        .toList();

    if (linkIdx == -1 || valueIdxs.isEmpty) return;

    // splitKey → regionId → value
    final Map<String, Map<String, double>> grouped = {};

    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];

      final regionKey = row[linkIdx]?.toString().trim();
      if (regionKey == null || regionKey.isEmpty) continue;

      final splitKey = splitIdx != null
          ? row[splitIdx]?.toString() ?? "Unknown"
          : "default";

      double valueSum = 0;

      for (final vi in valueIdxs) {
        final v = row[vi];
        if (v is num) {
          valueSum += v.toDouble();
        } else {
          final parsed = double.tryParse(v.toString());
          if (parsed != null) valueSum += parsed;
        }
      }

      // match region
      final region = state.regions.firstWhere(
            (r) =>
        r.id == regionKey ||
            r.name.toLowerCase() == regionKey.toLowerCase(),
        orElse: () => Region(id: "", name: "", outer: []),
      );

      if (region.id.isEmpty) continue;

      grouped.putIfAbsent(splitKey, () => {});
      final group = grouped[splitKey]!;

      group.update(
        region.id,
            (v) => v + valueSum,
        ifAbsent: () => valueSum,
      );
    }

    // create layers
    final newLayers = <LayerModel>[];

    grouped.forEach((splitKey, values) {
      final normalized = _normalizeDirectionalMap(values);

      newLayers.add(
        LayerModel(
          id: DateTime.now().millisecondsSinceEpoch.toString() + splitKey,
          name: splitKey == "default"
              ? layerName
              : splitKey,
          type: LayerType.region,
          colorValue: getLayerColor(splitKey).toARGB32(),
          pinIcon: Icons.analytics,
          influence: influence,
          vibeWeight: 1.0,
          regionValues: normalized,
        ),
      );
    });

    state = state.copyWith(
      layers: [...state.layers, ...newLayers],
    );
  }

  Map<String, double> _normalizeDirectionalMap(
      Map<String, double> input) {
    if (input.isEmpty) return input;

    final max = input.values.reduce(maxDouble);

    if (max == 0) return input.map((k, v) => MapEntry(k, 0));

    return input.map((k, v) {
      return MapEntry(k, v / max); // 0 → 1
    });
  }

  double maxDouble(double a, double b) => a > b ? a : b;
}

final appStateProvider = StateNotifierProvider<AppStateNotifier, AppState>(
  (ref) => AppStateNotifier(),
);
