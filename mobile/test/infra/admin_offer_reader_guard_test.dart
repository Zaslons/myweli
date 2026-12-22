import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/dart_source.dart';

/// The console reads an offer with `AdminSalonOffer`
/// (docs/design/admin-salon-page-offer-payment.md §5.2): the Pro app's
/// `SalonSubscription.fromJson` fills what it cannot read with « Pro »,
/// « expired » and today's date.
void main() {
  test('nothing in the console calls SalonSubscription.fromJson', () {
    final files = [
      for (final dir in [
        'lib/screens/admin',
        'lib/providers/admin',
        'lib/services/admin',
      ])
        ...Directory(dir).listSync(recursive: true),
      for (final f in Directory('lib/models').listSync())
        if (f.uri.pathSegments.last.startsWith('admin_')) f,
    ].whereType<File>().where((f) => f.path.endsWith('.dart')).toList();
    expect(files.length, greaterThan(30), reason: 'the scan found the code');
    expect([
      for (final f in files)
        if (stripDartComments(
          f.readAsStringSync(),
        ).contains('SalonSubscription.fromJson'))
          f.path,
    ], isEmpty);
  });
}
