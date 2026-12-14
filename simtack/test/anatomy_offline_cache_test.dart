import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simtack/core/offline/anatomy_offline_cache.dart';

void main() {
  test('the offline cache derives chunk URLs from the viewer manifests', () {
    final manifest = <String, dynamic>{
      'chunks': [
        {'url': 'models/body-0.bin', 'gzip': 'models/body-0.bin.gz'},
        {'url': 'models/body-1.bin', 'gzip': 'models/body-1.bin.gz'},
      ],
    };

    expect(
      AnatomyOfflineCache.chunkUrlsFromManifest(manifest),
      ['models/body-0.bin.gz', 'models/body-1.bin.gz'],
    );
    expect(AnatomyOfflineCache.chunkUrlsFromManifest({}), isEmpty);
    expect(
      AnatomyOfflineCache.resolveAssetPath('models/body-0.bin.gz'),
      'anatomy3d/models/body-0.bin.gz',
    );
  });

  test('the tracked viewer source and served copy are byte-identical', () {
    // Two copies of the atlas exist: assets/ is the source, web/ is what the
    // browser actually loads. If they drift, the offline cache would warm one
    // set of geometry while the viewer rendered another.
    for (final name in [
      'viewer.html',
      'viewer.js',
      'region-map.js',
      'vendor/three/addons/libs/meshopt_decoder.module.js',
      'models/atlas-lite-male.json',
      'models/skin-male.bin.gz',
      'models/atlas-lite-female.json',
      'models/skin-female.bin.gz',
      'models/atlas-layers-male.json',
      'models/atlas-layers-female.json',
    ]) {
      final source = File('assets/anatomy3d/$name').readAsBytesSync();
      final served = File('web/anatomy3d/$name').readAsBytesSync();
      expect(served, source, reason: '$name drifted between the two copies');
    }
  });

  test('the female layer manifest contains full-body systems, not organ-only fragments', () {
    final manifest = jsonDecode(
      File('web/anatomy3d/models/atlas-layers-female.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final parts = (manifest['parts'] as List).cast<Map<String, dynamic>>();
    final chunks = (manifest['chunks'] as List).cast<Map<String, dynamic>>();

    List<Map<String, dynamic>> systemParts(String system) => parts
        .where((p) => p['system'] == system)
        .cast<Map<String, dynamic>>()
        .toList();

    double span(String system, int axis) {
      final sys = systemParts(system);
      var min = double.infinity;
      var max = -double.infinity;
      for (final p in sys) {
        final bounds = (p['bounds'] as List).cast<List>();
        min = min < (bounds[0][axis] as num).toDouble()
            ? min
            : (bounds[0][axis] as num).toDouble();
        max = max > (bounds[1][axis] as num).toDouble()
            ? max
            : (bounds[1][axis] as num).toDouble();
      }
      return max - min;
    }

    expect(systemParts('arterial').length, greaterThan(300),
        reason: 'female arteries should be a full-body system');
    expect(systemParts('venous').length, greaterThan(200),
        reason: 'female veins should be a full-body system');
    expect(systemParts('muscular').length, greaterThan(200),
        reason: 'female muscles should be a full-body system');
    expect(span('arterial', 1), greaterThan(1.4),
        reason: 'arterial system should span the body vertically');
    expect(span('venous', 1), greaterThan(1.4),
        reason: 'venous system should span the body vertically');
    expect(span('muscular', 1), greaterThan(1.4),
        reason: 'muscular system should span the body vertically');
    expect(span('arterial', 0), greaterThan(0.6),
        reason: 'arterial system should span both arms/body width');

    // Every referenced pack must exist in both copies.
    for (final chunk in chunks) {
      final gz = chunk['gzip'] as String;
      final web = File('web/anatomy3d/$gz');
      final asset = File('assets/anatomy3d/$gz');
      expect(web.existsSync(), isTrue, reason: '$gz missing from web');
      expect(asset.existsSync(), isTrue, reason: '$gz missing from assets');
      expect(asset.readAsBytesSync(), web.readAsBytesSync(),
          reason: '$gz drifted between copies');
    }
  });

  test('both bodies list every layer at two detail levels, and the cache fetches them', () {
    for (final sex in ['male', 'female']) {
      final manifest = jsonDecode(
        File('web/anatomy3d/models/atlas-layers-$sex.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(manifest['format'], 'meshopt-v2');
      final chunks = (manifest['chunks'] as List).cast<Map<String, dynamic>>();
      for (final layer in ['veins', 'arteries', 'muscles', 'deep']) {
        for (final level in ['lo', 'hi']) {
          expect(
            chunks.where((c) => c['layer'] == layer && c['level'] == level),
            hasLength(1),
            reason: '$sex $layer/$level pack missing from the manifest',
          );
        }
      }
      // The coarse packs are what a tap waits for, so they must stay small.
      for (final layer in ['veins', 'arteries', 'muscles']) {
        final lo = chunks.firstWhere((c) => c['layer'] == layer && c['level'] == 'lo');
        expect(lo['gzipBytes'] as int, lessThan(1500 * 1024),
            reason: '$sex $layer lo pack is too big to appear quickly');
      }
      final urls = AnatomyOfflineCache.chunkUrlsFromManifest(manifest)
          .map(AnatomyOfflineCache.resolveAssetPath);
      expect(urls, hasLength(8));
      expect(urls.every((u) => u.startsWith('anatomy3d/models/layers/')), isTrue);
    }
  });

  test('every part keeps a coarse mesh and full parts are never listed twice', () {
    for (final sex in ['male', 'female']) {
      final manifest = jsonDecode(
        File('web/anatomy3d/models/atlas-layers-$sex.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      for (final part in (manifest['parts'] as List).cast<Map<String, dynamic>>()) {
        final lo = part['lo'] as Map<String, dynamic>?;
        expect(lo, isNotNull, reason: '${part['id']} has no coarse mesh');
        if (lo!['full'] == true) {
          expect(part['hi'], isNull, reason: '${part['id']} stored twice');
        }
      }
    }
  });

  test('every file the web app needs offline is shipped and pre-fetched', () {
    // These are fetched by the browser at run time, so a typo here would only
    // show up as a blank scanner or body on a ward with no signal.
    for (final path in AnatomyOfflineCache.appFiles) {
      expect(File('web/$path').existsSync(), isTrue, reason: '$path is not in web/');
    }
    expect(AnatomyOfflineCache.appFiles, contains('vendor/zxing-library-0.19.1.min.js'));
  });

  test('the web shell and build do not depend on a CDN', () {
    final html = File('web/index.html').readAsStringSync();
    final external = RegExp(r'''<(?:script|link)[^>]+(?:src|href)=["']https?://''')
        .allMatches(html);
    expect(external, isEmpty, reason: 'index.html loads something from a CDN');

    // CanvasKit comes from gstatic.com unless the build bundles it, and Flutter's
    // service worker does not cache that origin.
    final workflow = File('../.github/workflows/build.yml').readAsStringSync();
    expect(workflow, contains('flutter build web --release --no-web-resources-cdn'));
  });
}
