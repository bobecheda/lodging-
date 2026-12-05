import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Pages the v2 redesign removed keep only their redirect (v2 PR 7a, 8b):
/// nothing in the app links to them any more.
void main() {
  test('no link to a removed page: /shifts, /voids, More ▾', () {
    final banned = <RegExp, String>{
      // The desk's Routes only: the phone's OwnerRoutes.shifts stays, as a
      // redirect to its Cash (v2 PR 9c).
      RegExp(r'(?<!\w)Routes\.shifts\b'): '/shifts (Cash took it over)',
      RegExp(r'(?<!\w)Routes\.voids\b'): '/voids (voiding is on the receipt)',
      RegExp(r'NavGroup\.more\b'): 'More ▾ (removed in v2 PR 8b)',
      RegExp(r"'/shifts'|'/voids'"): 'a removed route by its path',
    };
    // Where the removed routes are defined and redirected.
    const allowed = {'lib/app/gate.dart', 'lib/app/router.dart'};
    final violations = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.endsWith('.g.dart'))
        .where((f) => !allowed.contains(f.path.replaceAll(r'\', '/')));
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final MapEntry(key: pattern, value: what) in banned.entries) {
          if (pattern.hasMatch(lines[i])) {
            violations.add('${file.path}:${i + 1}: $what: ${lines[i].trim()}');
            break;
          }
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
    // And in the router, each one only redirects.
    final router = File('lib/app/router.dart').readAsStringSync();
    for (final route in ['Routes.shifts', 'Routes.voids']) {
      expect(
        RegExp('path: $route,\\s*(//[^\\n]*\\n\\s*)*redirect:')
            .hasMatch(router),
        isTrue,
        reason: '$route only redirects',
      );
    }
  });
}
