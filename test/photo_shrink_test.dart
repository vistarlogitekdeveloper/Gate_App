import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/platform/photo_shrink.dart';
import 'package:image/image.dart' as img;

/// Noise, so that it is as big as a photo of paper on a rough table.
img.Image _photo(int width, int height) {
  final random = Random(1);
  final image = img.Image(width: width, height: height);
  for (final p in image) {
    final v = random.nextInt(256);
    p.setRgb(v, 255 - v, v ~/ 2);
  }
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a phone photo gets smaller and keeps its shape', () async {
    final big = img.encodeJpg(_photo(3000, 1500), quality: 95);
    expect(big.length, greaterThan(700 * 1024));
    final small = (await shrinkPhoto('IMG_1.JPEG', big))!;
    expect(small.name, 'IMG_1.jpg');
    expect(small.bytes.length, lessThan(big.length ~/ 2));
    final after = img.decodeJpg(small.bytes)!;
    expect((after.width, after.height), (2000, 1000));
  });

  test('a photo taken sideways arrives upright', () async {
    final sideways = _photo(1600, 1000)..exif.imageIfd.orientation = 6;
    final small = (await shrinkPhoto('a.jpg', img.encodeJpg(sideways, quality: 100)))!;
    final after = img.decodeJpg(small.bytes)!;
    expect((after.width, after.height), (1000, 1600));
    expect(after.exif.imageIfd.orientation, anyOf(isNull, 1));
  });

  test('a kind of photo the server refuses becomes a JPEG, however small', () async {
    // A BMP stands in: the decoder goes by the content, the rule by the name.
    final bmp = img.encodeBmp(_photo(60, 40));
    final sent = (await shrinkPhoto('IMG_2.HEIC', bmp))!;
    expect(sent.name, 'IMG_2.jpg');
    expect(img.decodeJpg(sent.bytes)!.width, 60);
  });

  test('sent as it is: small already, not a photo, or not readable', () async {
    expect(await shrinkPhoto('a.jpg', img.encodeJpg(_photo(60, 40))), isNull);
    expect(await shrinkPhoto('a.pdf', Uint8List(900 * 1024)), isNull);
    expect(await shrinkPhoto('noending', Uint8List(900 * 1024)), isNull);
    expect(await shrinkPhoto('broken.jpg', Uint8List(900 * 1024)), isNull);
  });
}
