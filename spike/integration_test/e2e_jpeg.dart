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
