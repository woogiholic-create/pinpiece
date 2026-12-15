import 'package:photo_manager/photo_manager.dart';

/// 동영상까지 볼 수 있으면 사진+동영상, 아니면 사진만. [ask]면 동영상 권한을 한 번 묻는다.
/// 동영상을 거절해도 사진만으로 계속한다.
Future<RequestType> mediaTypeAllowed({bool ask = false}) async {
  const both = PermissionRequestOption(
    androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: false),
  );
  var ps = await PhotoManager.getPermissionState(requestOption: both);
  if (!ps.hasAccess && ask) {
    try {
      ps = await PhotoManager.requestPermissionExtend(requestOption: both);
    } catch (_) {
      return RequestType.image;
    }
  }
  return ps.hasAccess ? RequestType.common : RequestType.image;
}
