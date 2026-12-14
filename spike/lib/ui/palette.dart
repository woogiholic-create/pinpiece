import 'package:flutter/material.dart';

/// PinPiece 색. 짙은 남색 바탕에 하늘색 강조, 노란 포인트.
class Pin {
  static const navy = Color(0xFF0E1522); // 바탕
  static const bar = Color(0xFF121A27); // 위쪽 막대
  static const card = Color(0xFF1B2537); // 카드
  static const cardHi = Color(0xFF223049); // 칩·선택 안 된 버튼
  static const line = Color(0xFF2A3852); // 테두리
  static const sky = Color(0xFF38A8E0); // 강조
  static const skyText = Color(0xFF5BB8EA); // 강조 글자
  static const yellow = Color(0xFFF5B400); // 탭 밑줄
  static const mint = Color(0xFF2CC9A0);
  static const text = Color(0xFFF2F5FA);
  static const sub = Color(0xFF9AA7BB);

  // 예전 이름(다른 곳에서 쓰면 남색 톤으로)
  static const coral = sky;
  static const cream = navy;
  static const ink = text;
  static const night = navy;
}

/// 다녀온 나라마다 돌려 쓰는 색. 남색 위에서도 잘 보이게.
const pastels = [
  Color(0xFF38A8E0), // 하늘
  Color(0xFF2CC9A0), // 민트
  Color(0xFFF5B400), // 노랑
  Color(0xFF7C8CF8), // 라벤더
  Color(0xFFFF8A80), // 코랄
  Color(0xFF4FD1C5), // 청록
  Color(0xFFF59E5B), // 살구
  Color(0xFFB794F4), // 보라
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

/// 앱 전체 테마. 밝기 설정과 상관없이 늘 남색 톤.
ThemeData pinTheme([Brightness _ = Brightness.dark]) {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Pin.sky,
    onPrimary: Colors.white,
    primaryContainer: Color(0xFF16466A),
    onPrimaryContainer: Color(0xFFD6EEFB),
    secondary: Pin.yellow,
    onSecondary: Color(0xFF231A00),
    secondaryContainer: Pin.cardHi,
    onSecondaryContainer: Pin.text,
    tertiary: Pin.mint,
    onTertiary: Color(0xFF00271C),
    tertiaryContainer: Color(0xFF12453A),
    onTertiaryContainer: Color(0xFFCFF7EA),
    error: Color(0xFFFF7A7A),
    onError: Colors.white,
    surface: Pin.navy,
    onSurface: Pin.text,
    onSurfaceVariant: Pin.sub,
    surfaceContainerLowest: Pin.navy,
    surfaceContainerLow: Color(0xFF151E2D),
    surfaceContainer: Pin.card,
    surfaceContainerHigh: Pin.cardHi,
    surfaceContainerHighest: Color(0xFF29385A),
    outline: Pin.line,
    outlineVariant: Color(0xFF223049),
    inverseSurface: Pin.text,
    onInverseSurface: Pin.navy,
    inversePrimary: Color(0xFF0B6A99),
    shadow: Colors.black,
    scrim: Colors.black,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: Brightness.dark);
  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(28));
  return base.copyWith(
    scaffoldBackgroundColor: Pin.navy,
    canvasColor: Pin.navy,
    dividerColor: Pin.line,
    appBarTheme: AppBarTheme(
      backgroundColor: Pin.bar,
      foregroundColor: Pin.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800, letterSpacing: -0.4, color: Pin.text),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Pin.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Color(0xFF223049)),
      ),
      margin: const EdgeInsets.symmetric(vertical: 6),
    ),
    listTileTheme: const ListTileThemeData(iconColor: Pin.skyText),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Pin.cardHi,
      selectedColor: const Color(0xFF16466A),
      labelStyle: const TextStyle(color: Pin.text, fontWeight: FontWeight.w600),
      secondaryLabelStyle: const TextStyle(color: Pin.text, fontWeight: FontWeight.w700),
      checkmarkColor: Pin.skyText,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: Pin.line),
      ),
      side: const BorderSide(color: Pin.line),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Pin.sky,
        foregroundColor: Colors.white,
        shape: pill,
        elevation: 0,
        shadowColor: Pin.sky,
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Pin.skyText,
        side: const BorderSide(color: Pin.sky, width: 2),
        shape: pill,
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Pin.skyText),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide(color: Pin.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? const Color(0xFF16466A) : Pin.card),
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? Pin.skyText : Pin.sub),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : Pin.sub),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Pin.sky : Pin.cardHi),
      trackOutlineColor: const WidgetStatePropertyAll(Pin.line),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Pin.skyText,
      unselectedLabelColor: Pin.sub,
      indicatorColor: Pin.yellow,
      dividerColor: Pin.line,
      indicatorSize: TabBarIndicatorSize.tab,
      labelStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Pin.bar,
      surfaceTintColor: Colors.transparent,
      indicatorColor: const Color(0xFF16466A),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? Pin.skyText : Pin.sub)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: s.contains(WidgetState.selected) ? Pin.skyText : Pin.sub)),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: Pin.sky,
      thumbColor: Pin.sky,
      inactiveTrackColor: Pin.cardHi,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Pin.sky, linearTrackColor: Pin.cardHi),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Pin.cardHi,
      contentTextStyle: TextStyle(color: Pin.text),
      behavior: SnackBarBehavior.floating,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Pin.card, surfaceTintColor: Colors.transparent),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Pin.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: Pin.line,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      iconColor: Pin.skyText,
      collapsedIconColor: Pin.sub,
    ),
  );
}
