import 'dart:typed_data';

/// The place of a job: what the form shows and what the database stores in
/// `jobs.location` (PostGIS geography, SRID 4326).
typedef JobLocation = ({double lat, double lon});

/// Reads a coordinate typed by a person; a decimal comma is accepted.
double? parseCoordinate(String text) =>
    double.tryParse(text.trim().replaceAll(',', '.'));

String? validateLatitude(String? text) =>
    _validate(text, 90, 'Šířka je číslo od -90 do 90');

String? validateLongitude(String? text) =>
    _validate(text, 180, 'Délka je číslo od -180 do 180');

String? _validate(String? text, double limit, String message) {
  final t = (text ?? '').trim();
  if (t.isEmpty) return null;
  final v = parseCoordinate(t);
  return v == null || v.abs() > limit ? message : null;
}

/// The message when only one of the two fields is filled, otherwise null.
String? validateCoordinatePair(String latText, String lonText) =>
    latText.trim().isEmpty == lonText.trim().isEmpty
        ? null
        : 'Vyplňte šířku i délku, nebo ani jednu';

/// The value to send for `jobs.location`: EWKT, or null for a job without a
/// place. Without a place the server does not check where people are.
String? jobLocationValue(String latText, String lonText) {
  final lat = parseCoordinate(latText);
  final lon = parseCoordinate(lonText);
  if (lat == null || lon == null) return null;
  return 'SRID=4326;POINT($lon $lat)';
}

/// Reads `jobs.location` as PostgREST returns it: hex EWKB by default,
/// GeoJSON when asked for, or WKT.
JobLocation? parseJobLocation(Object? value) {
  if (value is Map) {
    final c = value['coordinates'];
    if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
      return (lat: (c[1] as num).toDouble(), lon: (c[0] as num).toDouble());
    }
    return null;
  }
  if (value is! String || value.isEmpty) return null;

  final wkt = RegExp(r'POINT\s*\(\s*(-?[\d.]+)\s+(-?[\d.]+)\s*\)',
          caseSensitive: false)
      .firstMatch(value);
  if (wkt != null) {
    return (lat: double.parse(wkt.group(2)!), lon: double.parse(wkt.group(1)!));
  }
  return _parseEwkbPoint(value);
}

JobLocation? _parseEwkbPoint(String hex) {
  if (hex.length.isOdd || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) return null;
  final bytes = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  if (bytes.length < 21) return null;
  final data = ByteData.sublistView(bytes);
  final endian = bytes[0] == 1 ? Endian.little : Endian.big;
  final type = data.getUint32(1, endian);
  const sridFlag = 0x20000000;
  if (type & 0xff != 1) return null; // not a point
  final offset = type & sridFlag != 0 ? 9 : 5;
  if (bytes.length < offset + 16) return null;
  return (
    lat: data.getFloat64(offset + 8, endian),
    lon: data.getFloat64(offset, endian),
  );
}
