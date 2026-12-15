import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:photo_manager/photo_manager.dart';

/// 사진들에서 가장 많이 보이는 선명한 색을 찾는다('사진색' 스킨).
/// 작은 미리보기(48px)만 기기 안에서 읽고, 사진은 어디에도 보내지 않는다. 못 찾으면 null.
Future<Color?> dominantPhotoColor(List<AssetEntity> assets) async {
  // 색상환을 24칸으로 나눠, 칸마다 선명한 픽셀 수와 색 합계를 모은다.
  const bins = 24;
  final count = List<double>.filled(bins, 0);
  final sumR = List<double>.filled(bins, 0), sumG = List<double>.filled(bins, 0), sumB = List<double>.filled(bins, 0);
  for (final a in assets) {
    final Uint8List? bytes;
    try {
      bytes = await a.thumbnailDataWithSize(const ThumbnailSize(48, 48), quality: 70);
    } catch (_) {
      continue;
    }
    if (bytes == null) continue;
    final px = await _rgba(bytes);
    if (px == null) continue;
    for (var i = 0; i + 3 < px.length; i += 4) {
      final r = px[i], g = px[i + 1], b = px[i + 2];
      final hsv = HSVColor.fromColor(Color.fromARGB(255, r, g, b));
      // 회색·아주 어둡거나 밝은 픽셀은 뺀다.
      if (hsv.saturation < 0.25 || hsv.value < 0.25 || hsv.value > 0.97) continue;
      final k = (hsv.hue / 360 * bins).floor() % bins;
      final w = hsv.saturation * hsv.value; // 선명할수록 크게
      count[k] += w;
      sumR[k] += r * w;
      sumG[k] += g * w;
      sumB[k] += b * w;
    }
  }
  var best = -1;
  for (var k = 0; k < bins; k++) {
    if (count[k] > 0 && (best < 0 || count[k] > count[best])) best = k;
  }
  if (best < 0 || count[best] < 20) return null;
  return Color.fromARGB(255, (sumR[best] / count[best]).round(), (sumG[best] / count[best]).round(),
      (sumB[best] / count[best]).round());
}

Future<Uint8List?> _rgba(Uint8List encoded) async {
  try {
    final codec = await ui.instantiateImageCodec(encoded);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame.image.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}
