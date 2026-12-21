import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 스킨: 주 버튼·고른 칩·탭 밑줄·스위치에 쓰는 파스텔 강조색 묶음.
class Skin {
  const Skin(this.id, this.main, this.deep, this.soft);
  final String id;

  /// 버튼·고른 칩 바탕
  final Color main;

  /// 강조 글자(크림 바탕 위에서 읽히게 조금 진하게)
  final Color deep;

  /// 옅은 배경
  final Color soft;
}

/// 고를 수 있는 색. 첫 번째(보라, 앱 아이콘 핀 색)가 기본. '사진색'은 [photoSkin] 으로 사진에서 만든다.
const skins = [
  // 앱 아이콘 퍼즐 핀의 밝은 보라(#AD4FED). 버튼의 흰 글자가 잘 읽히게(대비 4.8:1) 조금만 진하게.
  Skin('purple', Color(0xFF9B45E6), Color(0xFF6A1FB0), Color(0xFFF1E6FC)),
  Skin('pink', Color(0xFFE8998D), Color(0xFFC46E61), Color(0xFFF8DED7)),
  Skin('green', Color(0xFF8DC4A2), Color(0xFF55946D), Color(0xFFDCEEE2)),
  Skin('blue', Color(0xFF8DB7DB), Color(0xFF5687B4), Color(0xFFDDE9F5)),
  Skin('lavender', Color(0xFFB8A7DE), Color(0xFF8670BE), Color(0xFFE9E2F6)),
  Skin('peach', Color(0xFFF1B27C), Color(0xFFBF7F42), Color(0xFFFBE6D2)),
  Skin('system', Color(0xFF0A7AFF), Color(0xFF0062CC), Color(0xFFE6F0FF)), // 선명한 파랑(아이폰 기본색 느낌)
  Skin('mono', Color(0xFF48484A), Color(0xFF1C1C1E), Color(0xFFE5E5EA)), // 무채색
];

Skin skinById(String? id) => skins.firstWhere((s) => s.id == id, orElse: () => skins.first);

/// 사진에서 뽑은 색으로 만든 스킨. 너무 옅거나 진하지 않게 밝기·채도를 맞춘다.
Skin photoSkin(Color c) {
  final h = HSLColor.fromColor(c);
  final sat = h.saturation.clamp(0.35, 0.75).toDouble();
  return Skin(
    'photo',
    h.withSaturation(sat).withLightness(0.55).toColor(),
    h.withSaturation(sat).withLightness(0.36).toColor(),
    h.withSaturation((sat * 0.8).clamp(0.3, 0.7).toDouble()).withLightness(0.92).toColor(),
  );
}

/// 저장한 값으로 스킨을 고른다. 'photo' 면 저장한 사진색(ARGB 16진수)으로 만든다.
Skin skinFromSetting(String? id, String? photoHex) {
  if (id == 'photo') {
    final v = int.tryParse(photoHex ?? '', radix: 16);
    if (v != null) return photoSkin(Color(v));
  }
  return skinById(id);
}

/// 화면 스타일: 바탕·카드·글자 색과 꾸밈(우표 톱니·점선)을 함께 바꾼다. 색(스킨)과 따로 고른다.
class Look {
  const Look(this.id,
      {required this.paper,
      required this.navy,
      required this.card,
      required this.cardHi,
      required this.line,
      required this.glassLine,
      required this.edge,
      required this.text,
      required this.sub,
      required this.button2,
      required this.flat});
  final String id;
  final Color paper, navy, card, cardHi, line, glassLine, edge, text, sub;

  /// 보조 버튼·고르지 않은 칩 바탕
  final Color button2;

  /// true: 꾸밈 없는 깔끔한 카드(우표 톱니·점선 없음, 흰 카드 + 회색 바탕).
  final bool flat;
}

/// 고를 수 있는 스타일. 첫 번째(종이·우표)가 기본.
const looks = [
  Look('paper',
      paper: Color(0xFFFBF6EE),
      navy: Color(0xFFF3EADC),
      card: Color(0xFFF8F0E3),
      cardHi: Color(0xFFEFE3CF),
      line: Color(0xFFE6D8C2),
      glassLine: Color(0xFFDCC9AC),
      edge: Color(0xFFD5C0A0),
      text: Color(0xFF3F3129),
      sub: Color(0xFF8C7A69),
      button2: Color(0xFFFCF8F1),
      flat: false),
  // 깔끔: 아이폰 설정 화면처럼 옅은 회색 바탕에 흰 카드, 검은 글자.
  Look('clean',
      paper: Color(0xFFF2F2F7),
      navy: Color(0xFFF2F2F7),
      card: Color(0xFFFFFFFF),
      cardHi: Color(0xFFE9E9EE),
      line: Color(0xFFE5E5EA),
      glassLine: Color(0xFFE5E5EA),
      edge: Color(0xFFD1D1D6),
      text: Color(0xFF1C1C1E),
      sub: Color(0xFF8E8E93),
      button2: Color(0xFFFFFFFF),
      flat: true),
];

Look lookById(String? id) => looks.firstWhere((s) => s.id == id, orElse: () => looks.first);

/// 지금 스타일. 바뀌면 앱 전체 테마를 다시 만든다.
final lookNotifier = ValueNotifier<Look>(looks.first);

/// 지금 스킨. 바뀌면 앱 전체 테마를 다시 만든다.
final skinNotifier = ValueNotifier<Skin>(skins.first);

/// PinPiece 색. 크림색 종이 바탕 + 갈색 글자 + 스킨 강조색.
class Pin {
  static Look get look => lookNotifier.value;
  static Color get paper => look.paper; // 바탕
  static Color get navy => look.navy; // 카드 안쪽 칸(예전 이름을 그대로 씀)
  static Color get bar => paper;
  static Color get navBar => paper;
  static Color get card => look.card; // 카드
  static Color get cardHi => look.cardHi; // 베이지 칩·선택 안 된 것
  static Color get line => look.line; // 얇은 줄
  static Color get glassLine => look.glassLine; // 카드 테두리
  static Color get edge => look.edge; // 점선·우표 테두리
  static Color get button2 => look.button2; // 보조 버튼 바탕
  static bool get flat => look.flat; // 깔끔 스타일(꾸밈 없음)
  static const yellow = Color(0xFFE6B45A); // 폴더 그림
  static const mint = Color(0xFF5C9E7C); // 민트 글자
  static const mintSoft = Color(0xFFD5ECDF); // 민트 배지 바탕
  static const mintChip = Color(0xFF9CCBAF); // 국기 칩
  static const blueChip = Color(0xFF93BCDD); // 나라 칩
  static Color get text => look.text; // 글자
  static Color get sub => look.sub;

  static Skin get skin => skinNotifier.value;
  static Color get accent => skin.main;
  static Color get accentDeep => skin.deep;
  static Color get accentSoft => skin.soft;

  /// 크림색 카드(테두리 + 옅은 그림자).
  static BoxDecoration glass({double radius = 20}) => flat
      ? BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 2))],
        )
      : BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: glassLine),
          boxShadow: const [BoxShadow(color: Color(0x18785532), blurRadius: 14, offset: Offset(0, 5))],
        );
}

// ───────────────────────── 그리기 도구 ─────────────────────────

/// 둥근 사각형 점선.
class DashedRRectPainter extends CustomPainter {
  DashedRRectPainter({
    required this.color,
    this.radius = 14,
    this.inset = 0,
    this.dash = 6,
    this.gap = 4,
    this.width = 1.2,
  });
  final Color color;
  final double radius, inset, dash, gap, width;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2);
    if (r.width <= 0 || r.height <= 0) return;
    final path = Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(math.max(0, radius))));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(d + dash, m.length)), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(DashedRRectPainter old) =>
      old.color != color || old.radius != radius || old.inset != inset || old.width != width;
}

/// 우표: 가장자리에 동그란 구멍(톱니)과 안쪽 점선.
class StampPainter extends CustomPainter {
  StampPainter({
    required this.fill,
    this.hole = 5,
    this.pitch = 15,
    this.dashInset = 11,
    Color? dashColor,
    Color? border,
    this.shadow = true,
  })  : dashColor = dashColor ?? Pin.edge,
        border = border ?? Pin.line;
  final Color fill, dashColor, border;
  final double hole, pitch;

  /// 0 이하면 안쪽 점선 없음
  final double dashInset;
  final bool shadow;

  static Path shape(Size size, double hole, double pitch) {
    final w = size.width, h = size.height;
    final body = Path()..addRect(Offset.zero & size);
    final holes = Path();
    final nx = math.max(2, (w / pitch).round());
    final ny = math.max(2, (h / pitch).round());
    for (var i = 0; i <= nx; i++) {
      final x = w * i / nx;
      holes.addOval(Rect.fromCircle(center: Offset(x, 0), radius: hole));
      holes.addOval(Rect.fromCircle(center: Offset(x, h), radius: hole));
    }
    for (var j = 1; j < ny; j++) {
      final y = h * j / ny;
      holes.addOval(Rect.fromCircle(center: Offset(0, y), radius: hole));
      holes.addOval(Rect.fromCircle(center: Offset(w, y), radius: hole));
    }
    return Path.combine(PathOperation.difference, body, holes);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final p = shape(size, hole, pitch);
    if (shadow) canvas.drawShadow(p, const Color(0x66785532), 3, false);
    canvas.drawPath(p, Paint()..color = fill);
    canvas.drawPath(
        p,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8);
    if (dashInset > 0) {
      DashedRRectPainter(color: dashColor, radius: 4, inset: dashInset, dash: 5, gap: 4, width: 1)
          .paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(StampPainter old) => old.fill != fill || old.hole != hole || old.dashInset != dashInset;
}

/// 우표 모양 카드.
class StampBox extends StatelessWidget {
  const StampBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.color,
    this.hole = 5,
    this.pitch = 15,
    this.dashInset = 11,
    this.shadow = true,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color; // 없으면 카드 색
  final double hole, pitch, dashInset;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final fill = color ?? Pin.card;
    // 깔끔 스타일: 톱니·점선 없이 둥근 카드.
    if (Pin.flat) {
      return Container(
        decoration: Pin.glass(radius: hole >= 5 ? 22 : 12).copyWith(color: fill, boxShadow: shadow ? null : const []),
        child: Padding(padding: padding, child: child),
      );
    }
    return CustomPaint(
      painter: StampPainter(fill: fill, hole: hole, pitch: pitch, dashInset: dashInset, shadow: shadow),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// 크림 카드 + 안쪽 점선(폴더 구성·폴더 미리보기 카드).
class DashedCard extends StatelessWidget {
  const DashedCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 18),
    this.radius = 20,
    this.color,
  });
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color? color; // 없으면 카드 색

  @override
  Widget build(BuildContext context) => Container(
        decoration: Pin.glass(radius: radius).copyWith(color: color ?? Pin.card),
        child: Pin.flat
            ? Padding(padding: padding, child: child)
            : CustomPaint(
                foregroundPainter: DashedRRectPainter(color: Pin.edge, radius: radius - 6, inset: 7, width: 1),
                child: Padding(padding: padding, child: child),
              ),
      );
}

/// 주 버튼: 스킨 색으로 채우고 안쪽에 흰 점선. [onPressed] 가 없으면 흐리게.
class PinButton extends StatelessWidget {
  const PinButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.height = 56,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    final c = Pin.accent;
    final flat = Pin.flat;
    final r = flat ? 14.0 : 18.0;
    return Opacity(
      opacity: on ? 1 : 0.5,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(r),
          boxShadow: on && !flat
              ? [BoxShadow(color: c.withValues(alpha: 0.4), blurRadius: 14, offset: const Offset(0, 6))]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(r),
            onTap: onPressed,
            child: CustomPaint(
              foregroundPainter: flat
                  ? null
                  : DashedRRectPainter(
                      color: Colors.white.withValues(alpha: 0.6), radius: 13, inset: 6, dash: 6, gap: 4, width: 1.2),
              child: SizedBox(
                height: height,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (icon != null) ...[
                    Icon(icon, color: Colors.white, size: 21),
                    const SizedBox(width: 9),
                  ],
                  Flexible(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white, fontWeight: flat ? FontWeight.w700 : FontWeight.w800, fontSize: 16.5)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 보조 버튼: 크림 바탕 + 테두리 + 안쪽 점선.
class DashedButton extends StatelessWidget {
  const DashedButton({super.key, required this.label, this.icon, this.onPressed, this.height = 54});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    // 깔끔 스타일: 테두리·점선 없이 옅은 강조색 바탕 + 강조색 글자.
    final flat = Pin.flat;
    final fg = flat ? Pin.accentDeep : Pin.text;
    return Opacity(
      opacity: on ? 1 : 0.5,
      child: Material(
        color: flat ? Pin.accentSoft : Pin.button2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(flat ? 14 : 16),
            side: flat ? BorderSide.none : BorderSide(color: Pin.edge, width: 1.2)),
        child: InkWell(
          borderRadius: BorderRadius.circular(flat ? 14 : 16),
          onTap: onPressed,
          child: CustomPaint(
            foregroundPainter: flat ? null : DashedRRectPainter(color: Pin.edge, radius: 11, inset: 5, width: 1),
            child: SizedBox(
              height: height,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[
                  Icon(icon, color: fg, size: 21),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg, fontWeight: flat ? FontWeight.w700 : FontWeight.w800, fontSize: 15.5)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// 둥근 알약 칩. 고르면 [color](기본: 스킨 색)로 채우고, 아니면 크림 바탕에 테두리.
/// [outline] 이면 고르지 않았을 때 테두리를 같은 색으로(기간 칩), 아니면 베이지(나라 칩).
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.leading,
    this.trailing,
    this.color,
    this.outline = true,
    this.big = false,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget? trailing;
  final Color? color;
  final bool outline;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Pin.accent;
    final fill = selected ? c : (outline ? Pin.button2 : Pin.cardHi);
    final border = selected ? c : (outline ? (Pin.flat ? Pin.edge : c.withValues(alpha: 0.75)) : Pin.edge);
    return Material(
      color: fill,
      shape: StadiumBorder(side: BorderSide(color: border, width: 1.3)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(leading != null ? 7 : (big ? 20 : 15), big ? 11 : 8, big ? 20 : 15, big ? 11 : 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (leading != null) ...[leading!, const SizedBox(width: 7)],
            Text(label,
                style: TextStyle(
                  color: selected ? Colors.white : Pin.text,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                  fontSize: big ? 15.5 : 14,
                )),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ]),
        ),
      ),
    );
  }
}

/// 물결 소인선.
class WavyLines extends StatelessWidget {
  const WavyLines({super.key, this.width = 56, this.height = 26, this.color = const Color(0x998C7A69), this.lines = 4});
  final double width, height;
  final Color color;
  final int lines;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width, height), painter: _WavyPainter(color, lines));
}

class _WavyPainter extends CustomPainter {
  _WavyPainter(this.color, this.lines);
  final Color color;
  final int lines;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < lines; i++) {
      final y0 = size.height * (i + 0.5) / lines;
      final p = Path()..moveTo(0, y0);
      for (var x = 0.0; x <= size.width; x += 2) {
        p.lineTo(x, y0 + math.sin(x / size.width * math.pi * 3) * 2.2);
      }
      canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(_WavyPainter old) => old.color != color;
}

/// 동그란 소인: 바깥·안쪽 원, 위쪽 둥근 글자, 아래 날짜, 가운데 아이콘(또는 [child]).
class Postmark extends StatelessWidget {
  const Postmark({
    super.key,
    this.size = 70,
    this.text = 'TRAVEL MEMORIES',
    this.date,
    this.icon = Icons.flight_rounded,
    this.color = const Color(0xCC6E5B4B),
    this.child,
  });
  final double size;
  final String text;
  final String? date;
  final IconData icon;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _PostmarkPainter(color, text, date),
          child: Center(child: child ?? Icon(icon, size: size * 0.3, color: color)),
        ),
      );
}

class _PostmarkPainter extends CustomPainter {
  _PostmarkPainter(this.color, this.text, this.date);
  final Color color;
  final String text;
  final String? date;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(c, r - 1, ring);
    canvas.drawCircle(c, r * 0.62, ring..strokeWidth = 1);
    final fs = r * 0.2;
    _arc(canvas, c, r * 0.8, text, fs, top: true);
    if (date != null) _arc(canvas, c, r * 0.8, date!, fs, top: false);
  }

  void _arc(Canvas canvas, Offset c, double radius, String s, double fs, {required bool top}) {
    final style = TextStyle(color: color, fontSize: fs, fontWeight: FontWeight.w800, letterSpacing: 0.5);
    final painters = [
      for (final ch in s.split(''))
        TextPainter(text: TextSpan(text: ch, style: style), textDirection: TextDirection.ltr)..layout(),
    ];
    final total = painters.fold<double>(0, (w, p) => w + p.width);
    final sweep = total / radius;
    var a = top ? -math.pi / 2 - sweep / 2 : math.pi / 2 + sweep / 2;
    for (final p in painters) {
      final half = p.width / 2 / radius;
      a += top ? half : -half;
      canvas.save();
      canvas.translate(c.dx + radius * math.cos(a), c.dy + radius * math.sin(a));
      canvas.rotate(top ? a + math.pi / 2 : a - math.pi / 2);
      p.paint(canvas, Offset(-p.width / 2, -p.height / 2));
      canvas.restore();
      a += top ? half : -half;
    }
  }

  @override
  bool shouldRepaint(_PostmarkPainter old) => old.color != color || old.text != text || old.date != date;
}

/// 작은 항공 우표 + 물결 소인(폴더 미리보기 카드 귀퉁이).
class AirmailMark extends StatelessWidget {
  const AirmailMark({super.key});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const WavyLines(width: 46, height: 24, lines: 4),
        Transform.translate(
          offset: const Offset(-10, 0),
          child: SizedBox(
            width: 46,
            height: 46,
            child: StampBox(
              padding: EdgeInsets.zero,
              color: const Color(0xFFEFE3CF),
              hole: 2.4,
              pitch: 8,
              dashInset: 0,
              shadow: false,
              child: const Center(child: Icon(Icons.flight_rounded, size: 22, color: Color(0xFF9A8670))),
            ),
          ),
        ),
      ]);
}

// ───────────────────────── 나라 색 ─────────────────────────

/// 나라 스탬프 카드 바탕(파스텔).
const stampGradients = [
  [Color(0xFFF6D9D2), Color(0xFFEFC3B8)],
  [Color(0xFFD7ECDF), Color(0xFFBFDFCB)],
  [Color(0xFFDCE9F5), Color(0xFFC3D9EE)],
];

/// 다녀온 나라마다 돌려 쓰는 색. 크림 바탕 위 파스텔.
const pastels = [
  Color(0xFF8DB7DB), // 하늘
  Color(0xFF8DC4A2), // 민트
  Color(0xFFE6B45A), // 노랑
  Color(0xFFB8A7DE), // 라벤더
  Color(0xFFE8998D), // 코랄
  Color(0xFF7FC3C0), // 청록
  Color(0xFFF1B27C), // 살구
  Color(0xFFC9A0C8), // 보라
];

/// 나라 코드 → 색. 같은 나라는 늘 같은 색.
Color countryColor(String iso) {
  if (iso.isEmpty) return pastels[0];
  var h = 0;
  for (final c in iso.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return pastels[h % pastels.length];
}

// ───────────────────────── 테마 ─────────────────────────

/// 앱 전체 테마: 크림색 종이 + 지금 스킨 색.
ThemeData pinTheme([Skin? skin]) {
  final s = skin ?? Pin.skin;
  final scheme = ColorScheme(
    brightness: Brightness.light,
    primary: s.main,
    onPrimary: Colors.white,
    primaryContainer: s.soft,
    onPrimaryContainer: s.deep,
    secondary: s.deep,
    onSecondary: Colors.white,
    secondaryContainer: Pin.cardHi,
    onSecondaryContainer: Pin.text,
    tertiary: Pin.mint,
    onTertiary: Colors.white,
    tertiaryContainer: Pin.mintSoft,
    onTertiaryContainer: const Color(0xFF2F5E45),
    error: const Color(0xFFC9564A),
    onError: Colors.white,
    surface: Pin.paper,
    onSurface: Pin.text,
    onSurfaceVariant: Pin.sub,
    surfaceContainerLowest: Pin.paper,
    surfaceContainerLow: Pin.flat ? Pin.card : const Color(0xFFF9F2E7),
    surfaceContainer: Pin.card,
    surfaceContainerHigh: Pin.cardHi,
    surfaceContainerHighest: Pin.flat ? Pin.cardHi : const Color(0xFFE9DCC6),
    outline: Pin.edge,
    outlineVariant: Pin.line,
    inverseSurface: Pin.text,
    onInverseSurface: Pin.paper,
    inversePrimary: s.soft,
    shadow: Pin.flat ? Colors.black : const Color(0xFF5A4030),
    scrim: Colors.black,
  );
  // 글꼴은 Pretendard(빌드할 때 받아 넣는다). 없으면 기본 글꼴로 보인다.
  const font = 'Pretendard';
  final textTheme = TextTheme(
    headlineMedium: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.3),
    headlineSmall: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.3),
    titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.35),
    titleMedium: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.2, height: 1.4),
    titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -0.1),
    bodyLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, height: 1.5),
    bodyMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.5),
    bodySmall: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400, height: 1.45, color: Pin.sub),
    labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    labelMedium: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
    labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
  );
  final base = ThemeData(
    dividerTheme: DividerThemeData(color: Pin.line, thickness: 1),
    colorScheme: scheme,
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: font,
    textTheme: textTheme.apply(fontFamily: font, bodyColor: Pin.text, displayColor: Pin.text),
  );
  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  return base.copyWith(
    scaffoldBackgroundColor: Pin.paper,
    canvasColor: Pin.paper,
    dividerColor: Pin.line,
    appBarTheme: AppBarTheme(
      backgroundColor: Pin.paper,
      foregroundColor: Pin.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: Pin.text),
      titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: Pin.text),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Pin.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Pin.glassLine),
      ),
      margin: const EdgeInsets.symmetric(vertical: 6),
    ),
    listTileTheme: ListTileThemeData(iconColor: s.deep),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Pin.cardHi,
      selectedColor: s.main,
      labelStyle: TextStyle(color: Pin.text, fontWeight: FontWeight.w600),
      secondaryLabelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
      checkmarkColor: Colors.white,
      shape: StadiumBorder(side: BorderSide(color: Pin.edge)),
      side: BorderSide(color: Pin.edge),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: s.main,
        foregroundColor: Colors.white,
        shape: pill,
        elevation: 0,
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Pin.text,
        backgroundColor: Pin.button2,
        side: BorderSide(color: Pin.edge, width: 1.2),
        shape: pill,
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: s.deep),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: Pin.edge)),
        backgroundColor: WidgetStateProperty.resolveWith(
            (st) => st.contains(WidgetState.selected) ? s.main : Pin.button2),
        foregroundColor: WidgetStateProperty.resolveWith(
            (st) => st.contains(WidgetState.selected) ? Colors.white : Pin.text),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStatePropertyAll(Pin.flat ? Colors.white : const Color(0xFFFFFCF7)),
      trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? s.main : Pin.cardHi),
      trackOutlineColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? s.main : Pin.edge),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: s.deep,
      unselectedLabelColor: Pin.sub,
      indicator: UnderlineTabIndicator(
        borderSide: BorderSide(color: s.main, width: 4),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
      ),
      dividerColor: Pin.line,
      indicatorSize: TabBarIndicatorSize.tab,
      labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, fontFamily: font),
      unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, fontFamily: font),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: s.main,
      thumbColor: s.main,
      inactiveTrackColor: Pin.cardHi,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: s.main, linearTrackColor: Pin.cardHi),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Pin.text,
      contentTextStyle: TextStyle(color: Pin.paper),
      behavior: SnackBarBehavior.floating,
    ),
    dialogTheme: DialogThemeData(backgroundColor: Pin.paper, surfaceTintColor: Colors.transparent),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: Pin.paper,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: Pin.edge,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      iconColor: s.deep,
      collapsedIconColor: Pin.sub,
    ),
  );
}
