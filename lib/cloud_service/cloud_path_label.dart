import '../library/audio_library.dart';
import 'cloud_connection.dart';
import 'cloud_service_manager.dart';

/// 把音频路径渲染成人类可读的完整来源描述。
///
/// 云音频：`[WebDAV] 连接名 / 连接内相对路径`，方便判断曲目来自哪一条连接；
/// 本地音频：直接返回原始路径。
String describeAudioPath(Audio audio) {
  if (!audio.isCloudAudio) return audio.path;

  CloudConnection? conn;
  for (final c in CloudServiceManager.instance.connections) {
    if (c.id == audio.connectionId) {
      conn = c;
      break;
    }
  }

  String typeLabel = "云服务";
  switch (conn?.type) {
    case CloudServiceType.webdav:
      typeLabel = "WebDAV";
      break;
    case null:
      break;
  }

  final name =
      conn?.displayName ?? conn?.name ?? audio.connectionId ?? "云服务";
  return "[$typeLabel] $name / ${audio.path}";
}
