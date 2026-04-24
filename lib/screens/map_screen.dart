import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../mapping/heatmap.dart';
import '../mapping/import_csv.dart';
import '../mapping/import_kml.dart';
import '../mapping/layer.dart';
import '../mapping/point_of_interest.dart';
import '../mapping/region.dart';
import '../state/app_state.dart';

class MapScreen extends ConsumerWidget {
  const MapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appStateProvider);
    final notifier = ref.read(appStateProvider.notifier);

    return Scaffold(
      body: Row(
        children: [
          buildSidebar(context, ref),
          Expanded(
            child: Stack(
              children: [
                _buildMap(context, state, notifier),
                _buildTopBar(context, state, ref, notifier),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

List<LayerModel> getActiveHeatmapLayers(AppState state) {
  if (state.renderMode == RenderMode.single) {
    if (state.activeLayer == null) return [];
    return [state.activeLayer!];
  }

  return state.layers.where((l) => l.isSelectedForCombo).toList();
}

Widget _buildMap(
  BuildContext context,
  AppState state,
  AppStateNotifier notifier,
) {
  final settings = state.heatmapSettings;

  final zoom = state.zoom; // or from MapController
  const gridLabelZoomThreshold = 15.0;
  const regionLabelZoomThreshold = 13.0;

  /*
    =========================
    BOUNDS
    =========================
  */
  LatLngBounds bounds;

  if (settings.mode == HeatmapBoundsMode.radiusFromHome) {
    bounds = buildRadiusBounds(state.homeLocation, settings.radiusMeters);
  } else {
    final selectedLayers = state.layers
        .where((l) => l.isSelectedForCombo)
        .toList();

    final pois = selectedLayers.expand((l) => l.pois).toList();

    bounds = pois.isEmpty
        ? buildRadiusBounds(state.homeLocation, settings.radiusMeters)
        : buildPoiBounds(pois, settings.boundsPaddingMeters);
  }

  /*
    =========================
    DATA PREP
    =========================
  */
  final activeLayers = getActiveHeatmapLayers(state);

  final grid = generateGrid(
    bounds: bounds,
    gridSizeMeters: settings.gridSizeMeters,
  );

  /*
    =========================
    SCORE (FIXED: centralized logic)
    =========================
  */
  if (settings.useKmlRegions) {
    scoreRegionsWithLayers(state.regions, activeLayers);
  } else {
    scoreGridWithLayers(grid, activeLayers, state.regions);
  }

  /*
    =========================
    MARKERS
    =========================
  */
  List<Marker> markers;

  if (state.renderMode == RenderMode.single && state.activeLayer != null) {
    markers = state.activeLayer!.pois.map((poi) {
      return Marker(
        point: LatLng(poi.lat, poi.lng),
        width: 40,
        height: 40,
        child: Icon(
          state.activeLayer!.pinIcon,
          color: state.activeLayer!.color,
          size: 36,
        ),
      );
    }).toList();
  } else {
    markers = state.layers.where((l) => l.isSelectedForCombo).expand((layer) {
      return layer.pois.map((poi) {
        return Marker(
          point: LatLng(poi.lat, poi.lng),
          width: 40,
          height: 40,
          child: Icon(
            layer.pinIcon,
            size: 24 + (layer.vibeWeight * 10),
            color: layer.color,
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: 0.8),
                blurRadius: 10,
                offset: Offset(0, 1),
              ),
              Shadow(
                color: Colors.black.withValues(alpha: 0.6),
                blurRadius: 5,
                offset: Offset(0, 0),
              ),
            ],
          ),
        );
      });
    }).toList();
  }

  /*
    =========================
    MAP
    =========================
  */
  return FlutterMap(
    options: MapOptions(
      initialCenter: state.homeLocation,
      initialZoom: state.zoom,

      onPositionChanged: (position, hasGesture) {
        final zoom = position.zoom;

        notifier.setZoom(zoom);
      },

      // onTap: (tapPosition, point) {
      //   if (state.renderMode != RenderMode.single) return;
      //   if (state.activeLayer == null) return;
      //
      //   notifier.addPoiToActiveLayer(
      //     PoI(
      //       id: DateTime.now().toString(),
      //       name: "Custom Pin",
      //       lat: point.latitude,
      //       lng: point.longitude,
      //     ),
      //   );
      // },
      onTap: (tapPosition, point) {
        _handleMapTap(context, state, notifier, point);
      },
    ),
    children: [
      /*
        TILE LAYER
      */
      TileLayer(
        urlTemplate: "https://tile.osm.org/{z}/{x}/{y}.png",
        userAgentPackageName: 'com.mechtechaus.ideallocfinder',
      ),

      /*
        GRID / REGION VISUALS
      */
      if (!settings.useKmlRegions) ...[
        PolylineLayer(polylines: buildGridLines(grid, settings.gridSizeMeters)),

        PolygonLayer(
          polygons: buildGridPolygons(
            grid,
            settings.gridSizeMeters,
            state.heatmapSettings.heatOpacity,
          ),
        ),
      ],

      if (settings.useKmlRegions && state.regions.isNotEmpty)
        PolygonLayer(
          polygons: buildRegionHeatPolygons(
            state.regions,
            state.heatmapSettings.heatOpacity,
          ),
        ),

      /*
        BOUNDS
      */
      if (!settings.useKmlRegions)
        PolylineLayer(
          polylines: [
            Polyline(
              points: boundsToPolygon(bounds),
              color: Colors.red,
              strokeWidth: 2,
              pattern: StrokePattern.dotted(),
            ),
          ],
        ),

      /*
        MARKERS
      */
      if (state.activeLayer != null) MarkerLayer(markers: markers),

      if (state.heatmapSettings.showHeatDebug &&
          !settings.useKmlRegions &&
          zoom >= gridLabelZoomThreshold)
        MarkerLayer(
          markers: grid.map((cell) {
            return Marker(
              point: LatLng(cell.lat, cell.lng),
              width: 80,
              height: 40,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  cell.score.toStringAsFixed(2),
                  style: const TextStyle(color: Colors.white, fontSize: 10),
                ),
              ),
            );
          }).toList(),
        ),

      if (state.heatmapSettings.showHeatDebug &&
          settings.useKmlRegions &&
          (zoom >= regionLabelZoomThreshold))
        MarkerLayer(
          markers: state.regions.map((r) {
            final center = computePolygonCentroid(r.outer);

            return Marker(
              point: center,
              width: 120,
              height: 50,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  "${r.name}\n${r.score.toStringAsFixed(2)}",
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            );
          }).toList(),
        ),
    ],
  );
}

void _handleMapTap(
  BuildContext context,
  AppState state,
  AppStateNotifier notifier,
  LatLng point,
) {
  final region = findRegionAtPoint(point, state.regions);
  final nearbyPins = findPinsNearPoint(point, state);

  showModalBottomSheet(
    context: context,
    builder: (_) {
      return _buildContextMenu(
        context,
        state,
        notifier,
        point,
        region,
        nearbyPins,
      );
    },
  );
}

Widget _buildContextMenu(
    BuildContext context,
    AppState state,
    AppStateNotifier notifier,
    LatLng point,
    Region? region,
    List<LocatedPoi> pins,
    ) {
  return SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // -----------------------
        // REGION SECTION
        // -----------------------
        if (region != null)
          ListTile(
            leading: const Icon(Icons.map),
            title: const Text("View Region"),
            subtitle: Text(region.name),
            onTap: () {
              Navigator.pop(context);
              showRegionDetails(context, region, state);
            },
          ),

        // -----------------------
        // PIN SECTION
        // -----------------------
        if (pins.isNotEmpty)
          ...pins.map((located) {
            final poi = located.poi;
            final layer = located.layer;

            return ListTile(
              leading: Icon(
                layer.pinIcon,
                color: layer.color,
              ),
              title: Text(poi.name),
              subtitle: Text(layer.name),
              onTap: () {
                Navigator.pop(context);

                showPinDetails(
                  context,
                  layer.id,
                  poi,
                  notifier,
                );
              },
            );
          }),

        const Divider(),

        // -----------------------
        // CREATE PIN
        // -----------------------
        if (state.activeLayer != null)
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text("Create Pin Here"),
            subtitle: Text(state.activeLayer!.name),
            onTap: () {
              Navigator.pop(context);

              notifier.addPoiToActiveLayer(
                PoI(
                  id: DateTime.now().toIso8601String(),
                  name: "New Pin",
                  lat: point.latitude,
                  lng: point.longitude,
                ),
              );
            },
          ),
      ],
    ),
  );
}

Widget _buildTopBar(
  BuildContext context,
  AppState state,
  WidgetRef ref,
  AppStateNotifier notifier,
) {
  return Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: Container(
      color: Colors.black87,
      padding: EdgeInsets.all(8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Text(
            state.renderMode == RenderMode.single
                ? "Single: ${state.activeLayer?.name ?? 'None'}"
                : "Combined View",
            style: TextStyle(color: Colors.white),
          ),
          IconButton(
            icon: Icon(Icons.grid_on, color: Colors.white),
            onPressed: () {
              _showGridSettingsDialog(context, ref);
            },
          ),
          Tooltip(
            message: "Toggle heat debug labels",
            child: IconButton(
              icon: Icon(Icons.bug_report),
              onPressed: notifier.toggleHeatDebug,
              color: state.heatmapSettings.showHeatDebug
                  ? Colors.green
                  : Colors.grey,
            ),
          ),
          PopupMenuButton(
            icon: Icon(Icons.opacity, color: Colors.blueAccent),
            itemBuilder: (context) {
              return [
                PopupMenuItem(
                  enabled: false,
                  child: Consumer(
                    builder: (context, ref, _) {
                      final settings = ref
                          .watch(appStateProvider)
                          .heatmapSettings;

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text("Heat Opacity"),
                          Slider(
                            value: settings.heatOpacity,
                            min: 0,
                            max: 1,
                            divisions: 20,
                            label: settings.heatOpacity.toStringAsFixed(2),
                            onChanged: (value) {
                              ref
                                  .read(appStateProvider.notifier)
                                  .setHeatOpacity(value);
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ];
            },
          ),
        ],
      ),
    ),
  );
}

void _showGridSettingsDialog(BuildContext context, WidgetRef ref) {
  final notifier = ref.read(appStateProvider.notifier);
  final settings = ref.read(appStateProvider).heatmapSettings;

  HeatmapBoundsMode mode = settings.mode;
  double radius = settings.radiusMeters;
  double gridSize = settings.gridSizeMeters;
  double padding = settings.boundsPaddingMeters;
  bool useKml = false;

  showDialog(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text("Heatmap Grid Settings"),

            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // -------------------------
                  // BOUNDING MODE
                  // -------------------------
                  Text(
                    "Bounding Mode",
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),

                  SizedBox(height: 8),

                  Row(
                    children: [
                      Expanded(
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text("Use KML Regions"),
                          value: useKml,
                          onChanged: (val) {
                            setState(() => useKml = val);
                          },
                        ),
                      ),

                      SizedBox(width: 8),

                      ElevatedButton(
                        onPressed: useKml
                            ? () async {
                                await startKmlImportFlow(
                                  context: context,
                                  ref: ref,
                                );
                              }
                            : null,
                        child: Text("Import KML Folder"),
                      ),
                    ],
                  ),

                  SizedBox(height: 8),

                  DropdownButton<HeatmapBoundsMode>(
                    value: mode,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(
                        value: HeatmapBoundsMode.radiusFromHome,
                        child: Text("Radius from Home"),
                      ),
                      DropdownMenuItem(
                        value: HeatmapBoundsMode.fitToSelectedPois,
                        child: Text("Fit to Selected PoIs"),
                      ),
                    ],
                    onChanged: (val) {
                      setState(() => mode = val!);
                    },
                  ),

                  SizedBox(height: 20),

                  // -------------------------
                  // RADIUS
                  // -------------------------
                  Text("Radius (meters)"),
                  Slider(
                    value: radius,
                    min: 1000,
                    max: 50000,
                    divisions: 49,
                    label: "${(radius / 1000).toStringAsFixed(1)} km",
                    onChanged: (val) {
                      setState(() => radius = val);
                    },
                  ),

                  SizedBox(height: 12),

                  // -------------------------
                  // GRID SIZE
                  // -------------------------
                  Text("Grid Resolution (meters)"),
                  Slider(
                    value: gridSize,
                    min: 25,
                    max: 1000,
                    divisions: 39,
                    label: "${gridSize.toInt()} m",
                    onChanged: (val) {
                      setState(() => gridSize = val);
                    },
                  ),

                  SizedBox(height: 12),

                  // -------------------------
                  // PADDING
                  // -------------------------
                  Text("Bounds Padding (meters)"),
                  Slider(
                    value: padding,
                    min: 0,
                    max: 5000,
                    divisions: 20,
                    label: "${padding.toInt()} m",
                    onChanged: (val) {
                      setState(() => padding = val);
                    },
                  ),
                ],
              ),
            ),

            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text("Cancel"),
              ),

              ElevatedButton(
                onPressed: () {
                  notifier.updateHeatmapSettings(
                    settings.copyWith(
                      mode: mode,
                      radiusMeters: radius,
                      gridSizeMeters: gridSize,
                      boundsPaddingMeters: padding,
                      useKmlRegions: useKml,
                    ),
                  );

                  Navigator.pop(context);
                },
                child: Text("Apply"),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<void> startKmlImportFlow({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  final dir = await pickKmlDirectory();
  if (dir == null) return;

  final notifier = ref.read(appStateProvider.notifier);
  final cancelToken = CancelToken();

  double overall = 0;
  double fileProgress = 0;
  String currentFile = "";

  final List<Region> importedRegions = [];

  final stats = KmlImportStats();
  final stopwatch = Stopwatch()..start();

  late StateSetter dialogSetState;

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          dialogSetState = setState;

          return AlertDialog(
            title: const Text("Importing KML Regions"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text("Overall Progress"),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: overall),

                const SizedBox(height: 16),

                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text("Current File"),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: fileProgress),

                const SizedBox(height: 12),

                Text(
                  currentFile,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: cancelToken.cancel,
                child: const Text("Cancel"),
              ),
            ],
          );
        },
      );
    },
  );

  // -------------------------
  // IMPORT LOOP
  // -------------------------
  await for (final progress in importKmlDirectory(
    dir: dir,
    bounds: null,
    cancelToken: cancelToken,
  )) {
    if (!context.mounted) return;

    overall = progress.overallProgress;
    fileProgress = progress.currentFileProgress;

    final rawName = progress.currentFileName;
    currentFile = rawName.contains('/') ? rawName.split('/').last : rawName;

    // -------------------------
    // STATS ACCUMULATION
    // -------------------------
    stats.fileCount++;

    if (progress.newRegions != null) {
      stats.regionCount += progress.newRegions!.length;
      importedRegions.addAll(progress.newRegions!);
    }

    dialogSetState(() {});
  }

  stopwatch.stop();
  stats.elapsed = stopwatch.elapsed;

  if (context.mounted) {
    Navigator.pop(context); // close progress dialog

    // -------------------------
    // SHOW COMPLETION DIALOG
    // -------------------------
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("Import Complete"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Files processed: ${stats.fileCount}"),
              Text("Regions imported: ${stats.regionCount}"),
              // Text("Failed files: ${stats.failedFiles}"),
              const SizedBox(height: 8),
              Text("Time: ${stats.elapsed.inSeconds}s"),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            TextButton(
              onPressed: () {
                notifier.addRegions(importedRegions);
                Navigator.pop(context);
              },
              child: const Text("Add Regions (Append)"),
            ),
            TextButton(
              onPressed: () {
                notifier.setRegions(importedRegions);
                Navigator.pop(context);
              },
              child: const Text("Set Regions (Override)"),
            ),
          ],
        );
      },
    );
  }
}

Widget buildSidebar(BuildContext context, WidgetRef ref) {
  final state = ref.watch(appStateProvider);
  final notifier = ref.read(appStateProvider.notifier);

  return Container(
    width: 300,
    color: Colors.grey[900],
    child: Column(
      children: [
        _buildHeader(context, state, notifier),
        Expanded(
          child: ListView(
            children: state.layers.map((layer) {
              return _buildLayerTile(layer, state, notifier, context);
            }).toList(),
          ),
        ),
      ],
    ),
  );
}

Widget _buildHeader(
  BuildContext context,
  AppState state,
  AppStateNotifier notifier,
) {
  return Padding(
    padding: const EdgeInsets.all(8.0),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ChoiceChip(
                label: Text("Single"),
                selected: state.renderMode == RenderMode.single,
                onSelected: (_) {
                  notifier.setRenderMode(RenderMode.single);
                },
              ),
              SizedBox(width: 8),
              ChoiceChip(
                label: Text("Combo"),
                selected: state.renderMode == RenderMode.combo,
                onSelected: (_) {
                  notifier.setRenderMode(RenderMode.combo);
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: ElevatedButton(
            onPressed: () {
              showCreateLayerDialog(context, notifier);
            },
            child: Text("Create Layer"),
          ),
        ),
        // Padding(
        //   padding: const EdgeInsets.all(8.0),
        //   child: ElevatedButton(
        //     onPressed: () async {
        //       await showImportLayerWizard(context);
        //     },
        //     child: Text("Import Layer"),
        //   ),
        // ),
      ],
    ),
  );
}

void showCreateLayerDialog(BuildContext context, AppStateNotifier notifier) {
  String name = "";
  LayerType tempType = LayerType.poi;
  LayerInfluence tempInfluence = LayerInfluence.positive;

  int tempColor = Colors.blue.toARGB32();
  IconData tempIcon = Icons.location_pin;

  File? selectedFile;
  String? selectedFileName;

  List<String> detectedHeaders = [];

  String? linkColumn;
  String? splitColumn;
  final Set<String> valueColumns = {};

  showDialog(
    context: context,
    builder: (_) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: const Text("Create Layer"),

            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // -------------------
                  // NAME
                  // -------------------
                  TextField(
                    decoration: const InputDecoration(
                      labelText: "Layer name",
                      isDense: true,
                    ),
                    onChanged: (v) => name = v,
                  ),

                  const SizedBox(height: 12),

                  // -------------------
                  // TYPE
                  // -------------------
                  DropdownButtonFormField<LayerType>(
                    initialValue: tempType,
                    decoration: const InputDecoration(
                      labelText: "Layer Type",
                      isDense: true,
                    ),
                    items: LayerType.values.map((type) {
                      return DropdownMenuItem(
                        value: type,
                        child: Text(
                          type == LayerType.poi
                              ? "Points of Interest"
                              : "Field Data (CSV / Heatmap)",
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => tempType = val);
                      }
                    },
                  ),

                  const SizedBox(height: 12),

                  // -------------------
                  // INFLUENCE
                  // -------------------
                  Row(
                    children: [
                      const SizedBox(width: 90, child: Text("Influence")),
                      Expanded(
                        child: SegmentedButton<LayerInfluence>(
                          segments: const [
                            ButtonSegment(
                              value: LayerInfluence.positive,
                              icon: Icon(Icons.add),
                              label: Text("Positive"),
                            ),
                            ButtonSegment(
                              value: LayerInfluence.negative,
                              icon: Icon(Icons.remove),
                              label: Text("Negative"),
                            ),
                          ],
                          selected: {tempInfluence},
                          onSelectionChanged: (selection) {
                            setState(() {
                              tempInfluence = selection.first;
                            });
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // ============================
                  // POI MODE UI
                  // ============================
                  if (tempType == LayerType.poi) ...[
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => _showColorPicker(
                            context,
                            tempColor,
                                (c) => setState(() => tempColor = c.value),
                          ),
                          child: CircleAvatar(
                            radius: 14,
                            backgroundColor: Color(tempColor),
                          ),
                        ),

                        const SizedBox(width: 12),

                        PopupMenuButton<IconData>(
                          icon: Icon(tempIcon),
                          onSelected: (icon) {
                            setState(() => tempIcon = icon);
                          },
                          itemBuilder: (context) {
                            return List.generate(layerPinIcons.length, (i) {
                              return PopupMenuItem(
                                value: layerPinIcons[i],
                                child: Row(
                                  children: [
                                    Icon(layerPinIcons[i]),
                                    const SizedBox(width: 8),
                                    Text(layerPinLabels[i]),
                                  ],
                                ),
                              );
                            });
                          },
                        ),
                      ],
                    ),
                  ]

                  // ============================
                  // CSV MODE UI
                  // ============================
                  else ...[
                    // FILE PICKER
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            selectedFileName ?? "No file selected",
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final file = await pickCsvFile();
                            if (file == null) return;

                            final rows = await file
                                .openRead()
                                .transform(utf8.decoder)
                                .transform(csv.decoder)
                                .toList();

                            if (rows.isNotEmpty) {
                              setState(() {
                                selectedFile = file;
                                selectedFileName =
                                    file.path.split('/').last;

                                detectedHeaders =
                                    rows.first.map((e) => e.toString()).toList();

                                // reset selections
                                linkColumn = null;
                                splitColumn = null;
                                valueColumns.clear();
                              });
                            }
                          },
                          child: const Text("Select File"),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    if (detectedHeaders.isNotEmpty) ...[
                      // -------------------
                      // LINK COLUMN
                      // -------------------
                      DropdownButtonFormField<String>(
                        value: linkColumn,
                        hint: const Text("Region Link Column"),
                        items: detectedHeaders.map((h) {
                          return DropdownMenuItem(
                            value: h,
                            child: Text(h),
                          );
                        }).toList(),
                        onChanged: (val) {
                          setState(() => linkColumn = val);
                        },
                      ),

                      const SizedBox(height: 8),

                      // -------------------
                      // SPLIT COLUMN
                      // -------------------
                      DropdownButtonFormField<String>(
                        value: splitColumn,
                        hint: const Text("Split into multiple layers (optional)"),
                        items: detectedHeaders.map((h) {
                          return DropdownMenuItem(
                            value: h,
                            child: Text(h),
                          );
                        }).toList(),
                        onChanged: (val) {
                          setState(() => splitColumn = val);
                        },
                      ),

                      const SizedBox(height: 8),

                      // -------------------
                      // VALUE COLUMNS (MULTI)
                      // -------------------
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("Value Columns"),
                          Wrap(
                            spacing: 6,
                            children: detectedHeaders.map((h) {
                              final selected = valueColumns.contains(h);

                              return FilterChip(
                                label: Text(h),
                                selected: selected,
                                onSelected: (v) {
                                  setState(() {
                                    if (v) {
                                      valueColumns.add(h);
                                    } else {
                                      valueColumns.remove(h);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ],
                  ],

                  const SizedBox(height: 10),

                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tempType == LayerType.poi
                          ? "Add pins manually or via search"
                          : "Import CSV and map values to regions",
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ),
                ],
              ),
            ),

            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("Cancel"),
              ),

              ElevatedButton(
                onPressed: () async {
                  if (name.isEmpty && selectedFileName != null) {
                    name = selectedFileName!.replaceAll(".csv", "");
                  }

                  if (tempType == LayerType.poi) {
                    notifier.addLayerFull(
                      name: name,
                      type: tempType,
                      color: tempColor,
                      icon: tempIcon,
                      influence: tempInfluence,
                    );
                  } else {
                    if (selectedFile == null ||
                        linkColumn == null ||
                        valueColumns.isEmpty) {
                      return;
                    }

                    await notifier.importCsvAsRegionLayer(
                      file: selectedFile!,
                      layerName: name,
                      influence: tempInfluence,
                      linkColumn: linkColumn!,
                      splitColumn: splitColumn,
                      valueColumns: valueColumns.toList(),
                    );
                  }

                  Navigator.pop(context);
                },
                child: const Text("Create"),
              ),
            ],
          );
        },
      );
    },
  );
}

Widget _buildLayerTile(
  LayerModel layer,
  AppState state,
  AppStateNotifier notifier,
  BuildContext context,
) {
  final isActive = state.activeLayerId == layer.id;

  return Card(
    color: isActive ? Colors.blueGrey : Colors.grey[850],
    margin: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    child: Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row
          Row(
            children: [
              Checkbox(
                value: layer.isSelectedForCombo,
                onChanged: (val) {
                  notifier.toggleLayerSelection(layer.id, val ?? false);
                },
              ),
              Expanded(
                child: Text(layer.name, style: TextStyle(color: Colors.white)),
              ),
              IconButton(
                icon: Icon(Icons.settings, color: Colors.white),
                onPressed: () {
                  _showLayerSettingsDialog(context, layer, notifier);
                },
              ),
              IconButton(
                icon: Icon(Icons.my_location, color: Colors.white),
                onPressed: () {
                  notifier.setActiveLayer(layer.id);
                },
              ),
            ],
          ),

          // Info row
          Text(
            "PoIs: ${layer.pois.length}",
            style: TextStyle(color: Colors.white70),
          ),

          // Vibe weight slider
          Row(
            children: [
              Text("Vibe", style: TextStyle(color: Colors.white70)),
              Expanded(
                child: Slider(
                  value: layer.vibeWeight,
                  activeColor: layer.color,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  onChanged: (val) {
                    notifier.updateVibeWeight(layer.id, val);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

void _showLayerSettingsDialog(
  BuildContext context,
  LayerModel layer,
  AppStateNotifier notifier,
) {
  final nameController = TextEditingController(text: layer.name);

  int tempColor = layer.colorValue;
  IconData tempIcon = layer.pinIcon;
  double vibe = layer.vibeWeight;
  double decayScale = layer.decayScale;
  DecayMode decayMode = layer.decayMode;
  LayerInfluence influence = layer.influence;

  showDialog(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text("Layer Settings"),

            content: SizedBox(
              width: double.maxFinite,
              height: 500, // 🔑 required for scroll
              child: CustomScrollView(
                slivers: [
                  /*
                  =========================
                  HEADER SETTINGS
                  =========================
                  */
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          // NAME + COLOR
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: nameController,
                                  decoration: InputDecoration(
                                    labelText: "Layer name",
                                    isDense: true,
                                  ),
                                ),
                              ),

                              SizedBox(width: 8),

                              GestureDetector(
                                onTap: () => _showColorPicker(
                                  context,
                                  tempColor,
                                  (c) =>
                                      setState(() => tempColor = c.toARGB32()),
                                ),
                                child: CircleAvatar(
                                  radius: 14,
                                  backgroundColor: Color(tempColor),
                                ),
                              ),

                              SizedBox(width: 12),

                              // -------------------
                              // ICON PICKER
                              // -------------------
                              PopupMenuButton<IconData>(
                                icon: Icon(tempIcon),
                                onSelected: (icon) {
                                  setState(() {
                                    tempIcon = icon;
                                  });
                                },
                                itemBuilder: (context) {
                                  return layerPinIcons.map((icon) {
                                    return PopupMenuItem(
                                      value: icon,
                                      child: Row(
                                        children: [
                                          Icon(icon),
                                          SizedBox(width: 8),
                                          Text(icon.toString()),
                                        ],
                                      ),
                                    );
                                  }).toList();
                                },
                              ),
                            ],
                          ),

                          SizedBox(height: 12),

                          // VIBE
                          Row(
                            children: [
                              SizedBox(width: 50, child: Text("Vibe")),
                              Expanded(
                                child: Slider(
                                  value: vibe,
                                  min: 0,
                                  max: 1,
                                  divisions: 20,
                                  onChanged: (val) =>
                                      setState(() => vibe = val),
                                ),
                              ),

                              SizedBox(width: 90, child: Text("Influence")),

                              Expanded(
                                child: SegmentedButton<LayerInfluence>(
                                  segments: const [
                                    ButtonSegment(
                                      value: LayerInfluence.positive,
                                      icon: Icon(Icons.thumb_up),
                                      label: Text("Good"),
                                    ),
                                    ButtonSegment(
                                      value: LayerInfluence.negative,
                                      icon: Icon(Icons.thumb_down),
                                      label: Text("Bad"),
                                    ),
                                  ],
                                  selected: {influence},
                                  onSelectionChanged: (newSelection) {
                                    setState(() {
                                      influence = newSelection.first;
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),

                          SizedBox(height: 12),

                          // DECAY MODE + DISTANCE
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButton<DecayMode>(
                                  value: decayMode,
                                  isExpanded: true,
                                  items: DecayMode.values.map((mode) {
                                    return DropdownMenuItem(
                                      value: mode,
                                      child: Text(mode.name),
                                    );
                                  }).toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => decayMode = val);
                                    }
                                  },
                                ),
                              ),

                              SizedBox(width: 12),

                              SizedBox(
                                width: 140,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "${decayScale.toInt()} m",
                                      style: TextStyle(fontSize: 12),
                                    ),
                                    Slider(
                                      value: decayScale,
                                      min: 0,
                                      max: 5000,
                                      divisions: 200,
                                      onChanged: (val) =>
                                          setState(() => decayScale = val),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          SizedBox(height: 12),

                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              "Pins (${layer.pois.length})",
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  /*
                  =========================
                  POI LIST
                  =========================
                  */
                  SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final poi = layer.pois[index];

                      return ListTile(
                        dense: true,

                        // NAME + RATING (same row)
                        title: Row(
                          children: [
                            Expanded(child: Text(poi.name)),

                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(Icons.remove, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: BoxConstraints(),
                                  onPressed: () {
                                    final newVal = (poi.rating - 0.5).clamp(
                                      0.0,
                                      5.0,
                                    );
                                    notifier.updatePoiRating(
                                      layer.id,
                                      poi.id,
                                      newVal,
                                    );
                                  },
                                ),

                                SizedBox(
                                  width: 32,
                                  child: Text(
                                    poi.rating.toStringAsFixed(1),
                                    textAlign: TextAlign.center,
                                  ),
                                ),

                                IconButton(
                                  icon: Icon(Icons.add, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: BoxConstraints(),
                                  onPressed: () {
                                    final newVal = (poi.rating + 0.5).clamp(
                                      0.0,
                                      5.0,
                                    );
                                    notifier.updatePoiRating(
                                      layer.id,
                                      poi.id,
                                      newVal,
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),

                        subtitle: Text(
                          "${poi.lat.toStringAsFixed(5)}, ${poi.lng.toStringAsFixed(5)}",
                          style: TextStyle(fontSize: 11),
                        ),

                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(Icons.edit, size: 18),
                              onPressed: () async {
                                final newName = await _showRenameDialog(
                                  context,
                                  poi.name,
                                );
                                if (newName != null) {
                                  notifier.renamePoi(layer.id, poi.id, newName);
                                }
                              },
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.delete,
                                size: 18,
                                color: Colors.red,
                              ),
                              onPressed: () async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (_) => AlertDialog(
                                    title: Text("Delete Pin?"),
                                    content: Text("This cannot be undone."),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: Text("Cancel"),
                                      ),
                                      ElevatedButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: Text("Delete"),
                                      ),
                                    ],
                                  ),
                                );

                                if (confirm == true) {
                                  notifier.removePoi(layer.id, poi.id);
                                }
                              },
                            ),
                          ],
                        ),
                      );
                    }, childCount: layer.pois.length),
                  ),
                ],
              ),
            ),

            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: () {
                  notifier.updateLayerSettings(
                    layer.id,
                    nameController.text,
                    vibe,
                    influence,
                    decayMode,
                    decayScale,
                    tempColor,
                    tempIcon,
                  );
                  Navigator.pop(context);
                },
                child: Text("Save"),
              ),
            ],
          );
        },
      );
    },
  );
}

void _showColorPicker(
  BuildContext context,
  int current,
  Function(Color) onChanged,
) {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      title: Text("Pick Colour"),
      content: BlockPicker(
        pickerColor: Color(current),
        onColorChanged: onChanged,
      ),
    ),
  );
}

Future<String?> _showRenameDialog(BuildContext context, String currentName) {
  String name = currentName;

  return showDialog<String>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: Text("Rename Pin"),
        content: TextField(
          controller: TextEditingController(text: currentName),
          onChanged: (val) => name = val,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, name),
            child: Text("Save"),
          ),
        ],
      );
    },
  );
}
