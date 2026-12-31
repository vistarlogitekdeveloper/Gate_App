import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Longest side of a photo that is sent: an invoice stays readable.
const _longestSide = 2000;
const _quality = 85;

/// A photo this small gets through on the gates' lines as it is.
const _smallEnough = 700 * 1024;

const _accepted = {'jpg', 'jpeg', 'png'};

/// Photos the server refuses; as a JPEG it takes them.
const _refused = {'webp', 'heic', 'heif', 'bmp'};

/// [bytes] as a smaller JPEG, or null when they should be sent as they are:
/// not a photo, small already, unreadable here, or no smaller afterwards.
///
/// A phone photo is 3 to 8 MB. On a weak line that does not get through in
/// the time an upload is given, and then the entry has no photo.
Future<({String name, Uint8List bytes})?> shrinkPhoto(
    String name, List<int> bytes) async {
  final dot = name.lastIndexOf('.');
  final ending = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  final refused = _refused.contains(ending);
  if (!refused &&
      (bytes.length <= _smallEnough || !_accepted.contains(ending))) {
    return null;
  }
  try {
    // Read and scaled by the platform, which is fast and turns a photo taken
    // sideways upright; only the writing is done in Dart.
    final buffer = await ui.ImmutableBuffer.fromUint8List(
        bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        if (width <= _longestSide && height <= _longestSide) {
          return const ui.TargetImageSize();
        }
        return width >= height
            ? const ui.TargetImageSize(width: _longestSide)
            : const ui.TargetImageSize(height: _longestSide);
      },
    );
    final image = (await codec.getNextFrame()).image;
    final pixels = await image.toByteData();
    final (width, height) = (image.width, image.height);
    image.dispose();
    codec.dispose();
    if (pixels == null) return null;
    final jpeg = await compute(
        _encode, (pixels: pixels, width: width, height: height));
    if (!refused && jpeg.length >= bytes.length) return null;
    return (name: '${name.substring(0, dot)}.jpg', bytes: jpeg);
  } catch (_) {
    // Better the big photo than none.
    return null;
  }
}

Uint8List _encode(({ByteData pixels, int width, int height}) p) =>
    img.encodeJpg(
      img.Image.fromBytes(
        width: p.width,
        height: p.height,
        bytes: p.pixels.buffer,
        numChannels: 4,
      ),
      quality: _quality,
    );
