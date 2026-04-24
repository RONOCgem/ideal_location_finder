import 'dart:convert';
import 'dart:io';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:ideal_location_finder/mapping/region.dart';

import 'layer.dart';

enum CsvColumnRole {
  ignore,
  key,
  subtype,
  value,
}

class CsvColumnMapping {
  final String header;
  CsvColumnRole role;

  CsvColumnMapping({
    required this.header,
    this.role = CsvColumnRole.ignore,
  });
}

class CsvImportConfig {
  final List<CsvColumnMapping> columns;

  CsvImportConfig(this.columns);

  String? get keyColumn =>
      columns.firstWhere((c) => c.role == CsvColumnRole.key,
          orElse: () => CsvColumnMapping(header: '')).header.isEmpty
          ? null
          : columns.firstWhere((c) => c.role == CsvColumnRole.key).header;

  List<String> get valueColumns =>
      columns
          .where((c) => c.role == CsvColumnRole.value)
          .map((c) => c.header)
          .toList();
}

class CsvRegionResult {
  final Map<String, double> values; // regionKey → score
  final Map<String, Map<String, double>> subtypes;

  CsvRegionResult({
    required this.values,
    required this.subtypes,
  });
}

CsvRegionResult importCsv({
  required List<List<dynamic>> rows,
  required CsvImportConfig config,
}) {
  if (rows.isEmpty) {
    return CsvRegionResult(values: {}, subtypes: {});
  }

  final headers = rows.first.map((e) => e.toString()).toList();
  final data = rows.sublist(1);

  final keyColumn = config.columns
      .firstWhere((c) => c.role == CsvColumnRole.key)
      .header;

  final keyIndex = headers.indexOf(keyColumn);

  final valueColumns = config.columns
      .where((c) => c.role == CsvColumnRole.value)
      .map((c) => headers.indexOf(c.header))
      .toList();

  final subtypeColumn = config.columns
      .where((c) => c.role == CsvColumnRole.subtype)
      .map((c) => c.header)
      .firstOrNull;

  final subtypeIndex =
  subtypeColumn != null ? headers.indexOf(subtypeColumn) : -1;

  final values = <String, double>{};
  final subtypes = <String, Map<String, double>>{};

  for (final row in data) {
    if (keyIndex < 0 || keyIndex >= row.length) continue;

    final key = row[keyIndex].toString();

    double sum = 0;

    for (final idx in valueColumns) {
      if (idx < 0 || idx >= row.length) continue;

      sum += double.tryParse(row[idx].toString()) ?? 0;
    }

    values[key] = (values[key] ?? 0) + sum;

    if (subtypeIndex != -1 && subtypeIndex < row.length) {
      final subtype = row[subtypeIndex].toString();

      subtypes.putIfAbsent(key, () => {});
      subtypes[key]![subtype] =
          (subtypes[key]![subtype] ?? 0) + sum;
    }
  }

  return CsvRegionResult(
    values: values,
    subtypes: subtypes,
  );
}

List<Region> applyCsvToRegions({
  required List<Region> regions,
  required CsvRegionResult result,
}) {
  return regions.map((r) {
    final score = result.values[r.name] ?? 0.0;

    return Region(
      id: r.id,
      name: r.name,
      outer: r.outer,
      holes: r.holes,
    ).copyWithScore(score);
  }).toList();
}

Future<List<List<dynamic>>> readCsvFile(File file) async {
  final rows = await file
      .openRead()
      .transform(utf8.decoder)
      .transform(csv.decoder)
      .toList();

  return rows;
}

Future<File?> pickCsvFile() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv'],
    withData: false, // important for large files
  );

  if (result == null) return null;

  final path = result.files.single.path;

  if (path == null) return null;

  return File(path);
}