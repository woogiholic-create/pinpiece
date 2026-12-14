import 'package:flutter/material.dart';

/// PinPiece 색. 따뜻하고 부드러운 느낌.
class Pin {
  static const coral = Color(0xFFFF8A80);
  static const cream = Color(0xFFFFFAF5);
  static const ink = Color(0xFF3D3440);
  static const night = Color(0xFF1C1A22);
}

/// 다녀온 나라마다 돌려 쓰는 파스텔 색.
const pastels = [
  Color(0xFFFF8FAB), // 핑크
  Color(0xFF7FC8F8), // 하늘
  Color(0xFFFFC56E), // 살구
  Color(0xFF8EDCB8), // 민트
  Color(0xFFB79CF2), // 라벤더
  Color(0xFFFF9F80), // 코랄
  Color(0xFF7ED6D6), // 청록
  Color(0xFFF5D76E), // 레몬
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

/// 앱 전체 테마.
ThemeData pinTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: Pin.coral, brightness: b).copyWith(
    surface: dark ? Pin.night : Pin.cream,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: b);
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700, letterSpacing: -0.4, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: dark ? const Color(0xFF26232D) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      margin: const EdgeInsets.symmetric(vertical: 6),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      side: BorderSide.none,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
  );
}
