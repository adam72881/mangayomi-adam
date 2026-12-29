import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/data_image.dart';

void main() {
  test('data URLs and raw base64 images decode, other strings do not', () {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    );
    expect(decodeDataImage('data:image/png;base64,${base64Encode(png)}'), png);
    expect(decodeDataImage(base64Encode(png)), png);
    expect(decodeDataImage('https://example.com/a.png'), isNull);
  });
}
