import 'package:photo_manager/photo_manager.dart';

/// 크기·길이·날짜 정보가 비어 있는 파일도 빠지지 않게 하는 거름망.
/// photo_manager 기본값은 너비·높이가 0이거나 비어 있는 사진(일부 HEIC, 다른 앱이 옮기거나 받은 파일 등),
/// 길이가 비어 있는 동영상, 추가된 날짜가 지금보다 뒤인 파일을 목록에서 뺀다.
/// 그러면 폴더 이름을 바꿀 때 그 파일들만 예전 폴더에 남는다(272장 중 240장만 옮겨진 일).
const anySize = FilterOption(
  sizeConstraint: SizeConstraint(ignoreSize: true),
  // 안드로이드 쪽이 길이를 int(밀리초)로 읽으므로 2^31 ms(약 24일)를 넘으면 안 된다.
  durationConstraint: DurationConstraint(max: Duration(days: 20), allowNullable: true),
);

FilterOptionGroup allMediaFilter({DateTimeCond? created, List<OrderOption> orders = const <OrderOption>[]}) =>
    FilterOptionGroup(
      imageOption: anySize,
      videoOption: anySize,
      createTimeCond: created ??
          DateTimeCond(min: DateTime.fromMillisecondsSinceEpoch(0), max: DateTime(2100), ignore: true),
      orders: orders,
    );
