import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geoxml/geoxml.dart';
import 'package:ideal_location_finder/mapping/region.dart';
import 'package:latlong2/latlong.dart';

Future<List<File>> findKmlFiles(Directory dir) async {
  final files = <File>[];

  await for (final entity in dir.list(recursive: true)) {
    if (entity is File && entity.path.toLowerCase().endsWith('.kml')) {
      files.add(entity);
    }
  }

  return files;
}

Stream<ImportProgress> importKmlDirectory({
  required Directory dir,
  required LatLngBounds? bounds,
  required CancelToken cancelToken,
}) async* {

  final files = await findKmlFiles(dir);
  final total = files.length;

  int processed = 0;

  for (final file in files) {

    if (cancelToken.isCancelled) {
      yield ImportProgress(
        totalFiles: total,
        processedFiles: processed,
        currentFileProgress: 0,
        currentFileName: file.path,
        isCancelled: true,
      );
      return;
    }

    // -------------------------
    // STREAM FILE IMPORT
    // -------------------------
    await for (final (fileProgress, regions) in importKmlFileWithProgress(
      file: file,
      bounds: bounds,
      cancelToken: cancelToken,
    )) {

      if (cancelToken.isCancelled) {
        yield ImportProgress(
          totalFiles: total,
          processedFiles: processed,
          currentFileProgress: 0,
          currentFileName: file.path,
          isCancelled: true,
        );
        return;
      }

      yield ImportProgress(
        totalFiles: total,
        processedFiles: processed,
        currentFileProgress: fileProgress.progress,
        currentFileName: fileProgress.fileName,
        newRegions: regions, // only non-null at end of file
      );
    }

    processed++;
  }

  // -------------------------
  // FINAL COMPLETE STATE
  // -------------------------
  yield ImportProgress(
    totalFiles: total,
    processedFiles: total,
    currentFileProgress: 1,
    currentFileName: "Complete",
  );
}

Stream<(FileImportProgress, List<Region>?)> importKmlFileWithProgress({
  required File file,
  required LatLngBounds? bounds,
  required CancelToken cancelToken,
}) async* {

  final fileName = file.path.split(Platform.pathSeparator).last;

  // -------------------------
  // READ STREAM WITH PROGRESS
  // -------------------------
  final totalBytes = await file.length();
  int readBytes = 0;

  final byteStream = file.openRead();

  final progressStream = byteStream.transform(
    StreamTransformer<List<int>, List<int>>.fromHandlers(
      handleData: (chunk, sink) {
        readBytes += chunk.length;

        if (cancelToken.isCancelled) {
          sink.close();
          return;
        }

        sink.add(chunk);
      },
    ),
  );

  final stringStream = progressStream.transform(utf8.decoder);

  // -------------------------
  // PARSE KML
  // -------------------------
  final geo = await GeoXml.fromKmlStream(stringStream);

  if (cancelToken.isCancelled) {
    yield (FileImportProgress(progress: 0, fileName: fileName), null);
    return;
  }

  // -------------------------
  // EXTRACT REGIONS
  // -------------------------
  final regions = <Region>[];

  for (int i = 0; i < geo.polygons.length; i++) {
    final poly = geo.polygons[i];

    final outerPts = poly.outerBoundaryIs.rtepts;
    if (outerPts.isEmpty) continue;

    final outer = ensureClosed(
      outerPts.map((p) => LatLng(p.lat!, p.lon!)).toList(),
    );

    final holes = poly.innerBoundaryIs.map((rte) {
      return ensureClosed(
        rte.rtepts.map((p) => LatLng(p.lat!, p.lon!)).toList(),
      );
    }).toList();

    final region = Region(
      id: "${file.path}_$i",
      name: poly.name ?? "Region $i",
      outer: outer,
      holes: holes,
    );

    // -------------------------
    // BOUNDS FILTER (optional)
    // -------------------------
    if (bounds != null) {
      if (!polygonFullyInsideBounds(region.outer, bounds)) continue;
    }

    regions.add(region);

    // -------------------------
    // UPDATE PROGRESS (post-parse granularity)
    // -------------------------
    final polyProgress = (i + 1) / geo.polygons.length;

    yield (
    FileImportProgress(
      progress: polyProgress,
      fileName: fileName,
    ),
    null,
    );
  }

  // -------------------------
  // DONE
  // -------------------------
  yield (
  FileImportProgress(
    progress: 1,
    fileName: fileName,
    done: true,
  ),
  regions,
  );
}

/*
PICK FILE
 */

Future<Directory?> pickKmlDirectory() async {
  final path = await FilePicker.getDirectoryPath();

  if (path == null) return null;

  return Directory(path);
}

/*
PROGRESS
 */

class FileImportProgress {
  final double progress; // 0 → 1
  final String fileName;
  final bool done;

  FileImportProgress({
    required this.progress,
    required this.fileName,
    this.done = false,
  });
}

class ImportProgress {
  final int totalFiles;
  final int processedFiles;

  final double currentFileProgress; // 0 → 1
  final String currentFileName;

  final bool isCancelled;

  final List<Region>? newRegions; // <-- NEW (emitted per file)

  ImportProgress({
    required this.totalFiles,
    required this.processedFiles,
    required this.currentFileProgress,
    required this.currentFileName,
    this.isCancelled = false,
    this.newRegions,
  });

  double get overallProgress =>
      totalFiles == 0
          ? 0
          : (processedFiles + currentFileProgress) / totalFiles;
}

class CancelToken {
  bool _cancelled = false;

  void cancel() => _cancelled = true;

  bool get isCancelled => _cancelled;
}

class KmlImportStats {
  int fileCount;
  int regionCount;
  Duration elapsed;

  KmlImportStats({
    this.fileCount = 0,
    this.regionCount = 0,
    this.elapsed = Duration.zero,
  });
}

