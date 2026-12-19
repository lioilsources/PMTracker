import 'package:flutter_test/flutter_test.dart';
import 'package:pmtracker/features/jobs/job_location.dart';

void main() {
  group('jobLocationValue', () {
    test('writes EWKT with longitude first', () {
      expect(jobLocationValue('50.0929', '14.4476'),
          'SRID=4326;POINT(14.4476 50.0929)');
    });

    test('accepts a decimal comma and spaces', () {
      expect(jobLocationValue(' 50,0929 ', '14,4476'),
          'SRID=4326;POINT(14.4476 50.0929)');
    });

    test('a job without a place sends null', () {
      expect(jobLocationValue('', ''), isNull);
    });
  });

  group('validation', () {
    test('ranges', () {
      expect(validateLatitude('50.1'), isNull);
      expect(validateLatitude(''), isNull);
      expect(validateLatitude('95'), isNotNull);
      expect(validateLatitude('abc'), isNotNull);
      expect(validateLongitude('-179,5'), isNull);
      expect(validateLongitude('181'), isNotNull);
    });

    test('both or neither', () {
      expect(validateCoordinatePair('50.1', '14.4'), isNull);
      expect(validateCoordinatePair('', ''), isNull);
      expect(validateCoordinatePair('50.1', ''), isNotNull);
      expect(validateCoordinatePair(' ', '14.4'), isNotNull);
    });
  });

  group('parseJobLocation', () {
    test('hex EWKB with SRID, as PostgREST returns a geography column', () {
      // SELECT 'SRID=4326;POINT(14.4476 50.0929)'::geography
      final p = parseJobLocation(
          '0101000020E61000001361C3D32BE52C4032E6AE25E40B4940');
      expect(p, isNotNull);
      expect(p!.lon, closeTo(14.4476, 1e-9));
      expect(p.lat, closeTo(50.0929, 1e-9));
    });

    test('GeoJSON', () {
      final p = parseJobLocation({
        'type': 'Point',
        'coordinates': [16.6068, 49.1951],
      });
      expect(p, (lat: 49.1951, lon: 16.6068));
    });

    test('WKT and EWKT', () {
      expect(parseJobLocation('POINT(13.3776 49.7475)'),
          (lat: 49.7475, lon: 13.3776));
      expect(parseJobLocation('SRID=4326;POINT(-0.1276 51.5072)'),
          (lat: 51.5072, lon: -0.1276));
    });

    test('nothing usable gives null', () {
      expect(parseJobLocation(null), isNull);
      expect(parseJobLocation(''), isNull);
      expect(parseJobLocation('not a point'), isNull);
      expect(parseJobLocation('0102'), isNull);
    });

    test('what the form saves can be read back', () {
      final p = parseJobLocation(jobLocationValue('49.7475', '13.3776'));
      expect(p, (lat: 49.7475, lon: 13.3776));
    });
  });
}
