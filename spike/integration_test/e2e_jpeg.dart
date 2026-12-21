// 자동 테스트용 작은 JPEG(16×16, 위치 정보 없음). 찍은 날(EXIF DateTimeOriginal)만 바꿔 쓴다.
import 'dart:convert';
import 'dart:typed_data';

const _template =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QCIRXhpZgAATU0AKgAAAAgAAgEyAAIAAAAUAAAAJodpAAQAAAABAAAAOgAAAAAyMDAwOjAxOjAxIDAwOjAwOjAwAAACkAMAAgAAABQAAABYkAQAAgAAABQAAABsAAAAADIwMDA6MDE6MDEgMDA6MDA6MDAAMjAwMDowMTowMSAwMDowMDowMAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAQABADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDoaKKK988U/9k=';

Uint8List e2eJpeg(DateTime when) {
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp = '${when.year}:${two(when.month)}:${two(when.day)} ${two(when.hour)}:${two(when.minute)}:${two(when.second)}';
  final bytes = Uint8List.fromList(base64Decode(_template));
  final from = '2000:01:01 00:00:00'.codeUnits;
  final to = stamp.codeUnits;
  for (var i = 0; i + from.length <= bytes.length; i++) {
    var hit = true;
    for (var k = 0; k < from.length && hit; k++) {
      if (bytes[i + k] != from[k]) hit = false;
    }
    if (hit) bytes.setRange(i, i + to.length, to);
  }
  return bytes;
}

/// 위치(GPS)와 찍은 날이 들어간 작은 JPEG. 시작 속도 재기에서 사진을 많이 만들 때 쓴다.
Uint8List e2eGpsJpeg(DateTime when, double lat, double lon) {
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp = '${when.year}:${two(when.month)}:${two(when.day)} ${two(when.hour)}:${two(when.minute)}:${two(when.second)}';
  final base = Uint8List.fromList(base64Decode(_template));
  // 원래 APP1(Exif)을 빼고 나머지 조각만 남긴다.
  final rest = BytesBuilder();
  var i = 2;
  while (i + 4 <= base.length && base[i] == 0xFF) {
    final marker = base[i + 1];
    if (marker == 0xDA) break; // 그림 데이터 시작
    final len = (base[i + 2] << 8) | base[i + 3];
    if (marker != 0xE1) rest.add(base.sublist(i, i + 2 + len));
    i += 2 + len;
  }
  rest.add(base.sublist(i));

  // TIFF(빅 엔디언): IFD0 → Exif IFD(찍은 날), GPS IFD(위도·경도).
  final t = BytesBuilder();
  void u16(int v) => t.add([(v >> 8) & 0xFF, v & 0xFF]);
  void u32(int v) => t.add([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);
  List<int> dms(double v) {
    v = v.abs();
    final d = v.floor();
    final m = ((v - d) * 60).floor();
    final s = (((v - d) * 60 - m) * 60 * 100).round();
    return [d, 1, m, 1, s, 100];
  }

  final date = [...stamp.codeUnits, 0]; // 20바이트
  // 자리: 머리 8, IFD0(2+2*12+4=30) @8, Exif IFD(2+12+4=18) @38, 날짜 @56(20), GPS IFD(2+4*12+4=54) @76, 위도 @130(24), 경도 @154(24)
  t.add('MM'.codeUnits);
  u16(42);
  u32(8);
  // IFD0
  u16(2);
  u16(0x8769); u16(4); u32(1); u32(38); // Exif IFD
  u16(0x8825); u16(4); u32(1); u32(76); // GPS IFD
  u32(0);
  // Exif IFD
  u16(1);
  u16(0x9003); u16(2); u32(20); u32(56); // DateTimeOriginal
  u32(0);
  t.add(date);
  // GPS IFD
  u16(4);
  u16(1); u16(2); u32(2); t.add([(lat >= 0 ? 'N' : 'S').codeUnitAt(0), 0, 0, 0]);
  u16(2); u16(5); u32(3); u32(130);
  u16(3); u16(2); u32(2); t.add([(lon >= 0 ? 'E' : 'W').codeUnitAt(0), 0, 0, 0]);
  u16(4); u16(5); u32(3); u32(154);
  u32(0);
  for (final v in dms(lat)) {
    u32(v);
  }
  for (final v in dms(lon)) {
    u32(v);
  }
  final tiff = t.toBytes();
  final app1 = BytesBuilder()
    ..add([0xFF, 0xE1])
    ..add([((tiff.length + 8) >> 8) & 0xFF, (tiff.length + 8) & 0xFF])
    ..add('Exif'.codeUnits)
    ..add([0, 0])
    ..add(tiff);
  return (BytesBuilder()
        ..add([0xFF, 0xD8])
        ..add(app1.toBytes())
        ..add(rest.toBytes()))
      .toBytes();
}
