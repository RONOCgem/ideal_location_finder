import 'dart:convert';
import 'dart:io';
import 'package:csv/csv.dart';

enum CsvColumnRole {
  ignore,
  key,
  subtype,
  value,
}

class CsvColumnConfig {
  final String name;
  CsvColumnRole role;

  CsvColumnConfig({
    required this.name,
    this.role = CsvColumnRole.ignore,
  });
}

class ParsedCsv {
  final List<String> headers;
  final List<List<String>> rows;
  final List<CsvColumnConfig> columns;

  ParsedCsv({
    required this.headers,
    required this.rows,
    required this.columns,
  });
}

Future<List<List<String>>> readCsv(File file) async {
  final input = await file.readAsString();

  return const CsvToListConverter(
    eol: '\n',
    shouldParseNumbers: false,
  ).convert(input).map((row) {
    return row.map((e) => e.toString()).toList();
  }).toList();
}