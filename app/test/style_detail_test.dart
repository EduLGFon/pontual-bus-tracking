// Style detail checks for the 3D basemap. Pure JSON/IO assertions: no
// widgets, no network and no renderer dependency. Run by `flutter test`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const int _maxStyleBytes = 20 * 1024;

Map<String, dynamic> _layer(Map<String, dynamic> style, String id) {
  for (final dynamic layer in style['layers'] as List<dynamic>) {
    final Map<String, dynamic> candidate = layer as Map<String, dynamic>;
    if (candidate['id'] == id) return candidate;
  }
  throw StateError('missing layer $id');
}

void main() {
  for (final String path in <String>[
    'assets/map/protomaps-light.json',
    'assets/map/protomaps-dark.json',
  ]) {
    final String text = File(path).readAsStringSync();
    final Map<String, dynamic> style = jsonDecode(text) as Map<String, dynamic>;

    test('$path is MapLibre v8 JSON under 20 KB', () {
      expect(style['version'], 8);
      expect(style['sprite'], isNull);
      expect(File(path).statSync().size, lessThan(_maxStyleBytes));
      final Map<String, dynamic> sources =
          style['sources'] as Map<String, dynamic>;
      expect(sources.keys.toList(), <String>[
        'protomaps',
        'buildings',
        'bridges',
      ]);
      expect(
        (sources['protomaps'] as Map<String, dynamic>)['url'],
        'pmtiles://{PMTILES_URL}',
      );
      final Map<String, dynamic> overlay =
          sources['buildings'] as Map<String, dynamic>;
      expect(overlay['type'], 'vector');
      expect(overlay['url'], 'pmtiles://{BUILDINGS_URL}');
      expect(overlay['maxzoom'], 15);
      expect(overlay['attribution'], contains('Microsoft'));
      final Map<String, dynamic> bridges =
          sources['bridges'] as Map<String, dynamic>;
      expect(bridges['type'], 'vector');
      expect(bridges['url'], 'pmtiles://{BRIDGES_URL}');
      expect(bridges['maxzoom'], 16);
      expect(bridges['attribution'], contains('OpenStreetMap'));
    });

    test('$path keeps the flat buildings on the basemap source', () {
      final Map<String, dynamic> flat = _layer(style, 'buildings');
      expect(flat['type'], 'fill');
      expect(flat['source'], 'protomaps');
      expect(flat['source-layer'], 'buildings');
      final Map<String, dynamic> extrusion = _layer(style, 'buildings-3d');
      expect(extrusion['source'], 'protomaps');
      expect(extrusion['source-layer'], 'buildings');
      expect(extrusion['minzoom'], 15);
    });

    test('$path has detail layers for buildings, streets and POIs', () {
      final List<dynamic> layers = style['layers'] as List<dynamic>;
      final Set<String> ids = <String>{
        for (final dynamic layer in layers)
          (layer as Map<String, dynamic>)['id'] as String,
      };
      for (final String id in <String>[
        'buildings',
        'buildings-3d',
        'buildings-dense',
        'buildings-dense-3d',
        'bridges-casing',
        'bridges-3d',
        'landuse-detail',
        'water-labels',
        'roads-labels',
        'poi-labels',
      ]) {
        expect(ids, contains(id), reason: path);
      }
      expect(
        layers.indexOf(_layer(style, 'buildings-3d')),
        greaterThan(layers.indexOf(_layer(style, 'buildings'))),
        reason: path,
      );
      expect(
        layers.indexOf(_layer(style, 'bridges-casing')),
        greaterThan(layers.indexOf(_layer(style, 'roads-rail'))),
        reason: path,
      );
      expect(
        layers.indexOf(_layer(style, 'bridges-3d')),
        equals(layers.indexOf(_layer(style, 'bridges-casing')) + 1),
        reason: path,
      );
      expect(
        layers.indexOf(_layer(style, 'buildings')),
        greaterThan(layers.indexOf(_layer(style, 'bridges-3d'))),
        reason: path,
      );
      expect(
        layers.indexOf(_layer(style, 'buildings-dense')),
        greaterThan(layers.indexOf(_layer(style, 'buildings-3d'))),
        reason: path,
      );
      expect(
        layers.indexOf(_layer(style, 'buildings-dense-3d')),
        greaterThan(layers.indexOf(_layer(style, 'buildings-dense'))),
        reason: path,
      );
    });

    test('$path extrudes real footprints with a 5 m fallback', () {
      final Map<String, dynamic> extrusion = _layer(style, 'buildings-3d');
      expect(extrusion['type'], 'fill-extrusion');
      expect(extrusion['source'], 'protomaps');
      expect(extrusion['source-layer'], 'buildings');
      expect(extrusion['minzoom'], 15);
      expect(extrusion['filter'], <dynamic>[
        '==',
        <dynamic>['get', 'kind'],
        'building',
      ]);
      final Map<String, dynamic> paint =
          extrusion['paint'] as Map<String, dynamic>;
      expect(paint['fill-extrusion-height'], <dynamic>[
        'coalesce',
        <dynamic>['get', 'height'],
        5,
      ]);
      expect(paint['fill-extrusion-base'], <dynamic>[
        'coalesce',
        <dynamic>['get', 'min_height'],
        0,
      ]);
      expect(paint['fill-extrusion-opacity'], 1);
    });

    test('$path extrudes bridge decks above roads', () {
      final Map<String, dynamic> bridges = _layer(style, 'bridges-3d');
      expect(bridges['type'], 'fill-extrusion');
      expect(bridges['source'], 'bridges');
      expect(bridges['source-layer'], 'bridges');
      expect(bridges['minzoom'], 15);
      final Map<String, dynamic> paint =
          bridges['paint'] as Map<String, dynamic>;
      expect(paint['fill-extrusion-height'], <dynamic>[
        'coalesce',
        <dynamic>['get', 'height'],
        5,
      ]);
      expect(paint['fill-extrusion-base'], <dynamic>[
        'coalesce',
        <dynamic>['get', 'min_height'],
        0,
      ]);
      expect(paint['fill-extrusion-color'], isA<String>());
      expect(paint['fill-extrusion-opacity'], 1);

      final Map<String, dynamic> casing = _layer(style, 'bridges-casing');
      expect(casing['type'], 'fill-extrusion');
      expect(casing['source'], 'bridges');
      expect(casing['source-layer'], 'bridges');
      expect(casing['minzoom'], 15);
      final Map<String, dynamic> casingPaint =
          casing['paint'] as Map<String, dynamic>;
      expect(casingPaint['fill-extrusion-height'], <dynamic>[
        'coalesce',
        <dynamic>['get', 'min_height'],
        0,
      ]);
      expect(casingPaint['fill-extrusion-base'], <dynamic>[
        'max',
        0,
        <dynamic>[
          '-',
          <dynamic>[
            'coalesce',
            <dynamic>['get', 'min_height'],
            0,
          ],
          1.2,
        ],
      ]);
      expect(
        casingPaint['fill-extrusion-color'],
        path.contains('dark') ? '#2E3A34' : '#B9B4A2',
      );
      expect(casingPaint['fill-extrusion-opacity'], 1);
    });

    test(
      '$path defines dense overlay layers from the Microsoft buildings source',
      () {
        final Map<String, dynamic> flat = _layer(style, 'buildings-dense');
        expect(flat['type'], 'fill');
        expect(flat['source'], 'buildings');
        expect(flat['source-layer'], 'buildings');
        expect(flat['minzoom'], 13);

        final Map<String, dynamic> extrusion = _layer(
          style,
          'buildings-dense-3d',
        );
        expect(extrusion['type'], 'fill-extrusion');
        expect(extrusion['source'], 'buildings');
        expect(extrusion['source-layer'], 'buildings');
        expect(extrusion['minzoom'], 15);
        final Map<String, dynamic> paint =
            extrusion['paint'] as Map<String, dynamic>;
        expect(paint['fill-extrusion-height'], <dynamic>[
          'coalesce',
          <dynamic>['get', 'height'],
          5,
        ]);
        expect(paint['fill-extrusion-base'], <dynamic>[
          'coalesce',
          <dynamic>['get', 'min_height'],
          0,
        ]);
        expect(paint['fill-extrusion-opacity'], 1);
      },
    );

    test('$path labels named orientation POIs at z15', () {
      final Map<String, dynamic> pois = _layer(style, 'poi-labels');
      expect(pois['source-layer'], 'pois');
      expect(pois['minzoom'], 15);
      final Map<String, dynamic> layout =
          pois['layout'] as Map<String, dynamic>;
      expect(layout['text-field'], <dynamic>[
        'coalesce',
        <dynamic>['get', 'name:pt'],
        <dynamic>['get', 'name'],
      ]);
      expect(layout['text-size'], 11);
      expect(layout['text-allow-overlap'], isFalse);
    });

    test('$path uses relative glyphs and no absolute URLs', () {
      expect(style['glyphs'], 'fonts/{fontstack}/{range}.pbf');
      expect(text, isNot(contains('http://')), reason: path);
      expect(text, isNot(contains('https://')), reason: path);
    });
  }
}
