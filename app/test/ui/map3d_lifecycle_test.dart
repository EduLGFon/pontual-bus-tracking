// Regression guard for the Map3dView lifecycle: no inherited lookups in
// initState, which crashes on first mount.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('initState contains no inherited lookups', () {
    final String source = File('lib/features/map3d/map3d_view.dart')
        .readAsStringSync();
    final int start = source.indexOf('void initState()');
    final int superCall = source.indexOf('super.initState();', start);
    final int end = source.indexOf('}', superCall);
    final String block = source.substring(start, end);
    expect(block.contains('Theme.of'), isFalse);
    expect(block.contains('MediaQuery.of'), isFalse);
  });
}
