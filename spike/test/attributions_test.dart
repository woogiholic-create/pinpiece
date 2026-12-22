import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spike/legal/attributions.dart';

void main() {
  test('GeoNames CC BY 4.0 attribution is in the licenses page', () async {
    registerDataLicenses();
    final all = await LicenseRegistry.licenses.toList();
    final geo = all.where((e) => e.packages.contains('GeoNames')).toList();
    expect(geo, isNotEmpty);
    expect(geo.first.paragraphs.map((p) => p.text).join('\n'), contains('CC BY 4.0'));
    expect(all.any((e) => e.packages.contains('OpenStreetMap')), isTrue);
  });
}
