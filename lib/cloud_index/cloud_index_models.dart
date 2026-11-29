/// 网盘索引同步 —— 跨 Isolate 传递的纯数据模型。
///
/// 这个文件不能依赖 Flutter / 平台通道，爬取 Isolate 会直接 import 它。
library;

import 'dart:isolate';

/// 索引中的一条记录（目录或音频文件）。
///
/// [path] 是「相对连接配置根目录」的路径，与 `WebDavFile.path`、
/// `AudioLibrary` 中云音频的 `Audio.path` 完全同一套口径，根目录为空串。
class IndexEntry {
  final String path;
  final String parentPath;
  final String name;
  final bool isDir;
  final int size;
  final int mtimeMs;
  final String? etag;

  /// 所属连接；爬取阶段为空，从索引库读出来时有值
  final String? connectionId;

  /// 标签层（按需补全）：同步只读文件名；某首歌被播放过之后，把读到的
  /// 标题/艺术家/专辑/时长写回索引，下次搜索直接显示。没补过时为空。
  final String title;
  final String artist;
  final String album;
  final int durationMs;

  const IndexEntry({
    required this.path,
    required this.parentPath,
    required this.name,
    required this.isDir,
    this.size = 0,
    this.mtimeMs = 0,
    this.etag,
    this.connectionId,
    this.title = '',
    this.artist = '',
    this.album = '',
    this.durationMs = 0,
  });

  bool get hasTag => durationMs > 0 || artist.isNotEmpty || album.isNotEmpty;

  IndexEntry copyWithTags({
    String? title,
    String? artist,
    String? album,
    int? durationMs,
  }) =>
      IndexEntry(
        path: path,
        parentPath: parentPath,
        name: name,
        isDir: isDir,
        size: size,
        mtimeMs: mtimeMs,
        etag: etag,
        connectionId: connectionId,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        durationMs: durationMs ?? this.durationMs,
      );

  bool get isAudio => !isDir && audioExtensions.contains(_extOf(name));

  static String _extOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  static const Set<String> audioExtensions = {
    '.mp3',
    '.flac',
    '.wav',
    '.aac',
    '.m4a',
    '.ogg',
    '.opus',
    '.ape',
    '.wma',
  };

  Map<String, Object?> toMap(String connectionId, int seenRun) => {
        'connection_id': connectionId,
        'path': path,
        'name': name,
        'parent_path': parentPath,
        'is_dir': isDir ? 1 : 0,
        'is_audio': isAudio ? 1 : 0,
        'size': size,
        'mtime': mtimeMs,
        'etag': etag,
        'seen_run': seenRun,
      };

  factory IndexEntry.fromRow(Map<String, Object?> row) => IndexEntry(
        path: row['path'] as String,
        parentPath: row['parent_path'] as String,
        name: row['name'] as String,
        isDir: (row['is_dir'] as int? ?? 0) == 1,
        size: row['size'] as int? ?? 0,
        mtimeMs: row['mtime'] as int? ?? 0,
        etag: row['etag'] as String?,
        connectionId: row['connection_id'] as String?,
        title: row['title'] as String? ?? '',
        artist: row['artist'] as String? ?? '',
        album: row['album'] as String? ?? '',
        durationMs: row['duration'] as int? ?? 0,
      );

  @override
  String toString() => 'IndexEntry(${isDir ? 'dir' : 'file'} $path)';
}

/// 同步任务参数：主 Isolate → 爬取 Isolate。
class SyncRequest {
  final String connectionId;
  final String serverUrl;
  final String username;
  final String password;

  /// 爬取 Isolate → 主 Isolate 的消息出口
  final SendPort messages;

  /// 目录级并发数
  final int concurrency;

  /// 单个 PROPFIND 请求超时
  final Duration requestTimeout;

  /// 是否先探测 `Depth: infinity`（已知不支持的连接直接跳过，省掉探测等待）
  final bool tryDepthInfinity;

  /// 探测 `Depth: infinity` 的超时（比常规请求短：服务端接受请求但算整棵树很慢时
  /// 不要干等 30 秒）
  final Duration depthProbeTimeout;

  const SyncRequest({
    required this.connectionId,
    required this.serverUrl,
    required this.username,
    required this.password,
    required this.messages,
    this.concurrency = 4,
    this.requestTimeout = const Duration(seconds: 30),
    this.tryDepthInfinity = true,
    this.depthProbeTimeout = const Duration(seconds: 8),
  });
}

/// 爬取 Isolate 启动后先把自己的命令端口发回来，主 Isolate 用它发 pause/resume/cancel。
class SyncReady {
  final SendPort commands;
  const SyncReady(this.commands);
}

/// 进度快照（节流发送）。
class SyncProgress {
  final int dirsScanned;
  final int dirsQueued;
  final int filesFound;
  final int audioFound;
  final String currentPath;
  const SyncProgress({
    required this.dirsScanned,
    required this.dirsQueued,
    required this.filesFound,
    required this.audioFound,
    required this.currentPath,
  });
}

/// 某个目录的直接子项（完整的一份，用来做该目录下的 diff）。
class SyncDirBatch {
  final String parentPath;
  final List<IndexEntry> entries;
  const SyncDirBatch(this.parentPath, this.entries);
}

/// 某个目录列举失败（网络 / 权限）。同步结束时这些子树不参与清理。
class SyncDirFailed {
  final String path;
  final String error;
  const SyncDirFailed(this.path, this.error);
}

/// 爬取结束。 [cancelled] 为 true 表示用户取消；[error] 非空表示致命错误。
class SyncFinished {
  final int dirsScanned;
  final int filesFound;
  final int audioFound;
  final List<String> failedDirs;
  final bool cancelled;
  final String? error;

  /// null = 本次没探测；true = Depth: infinity 可用；false = 不支持（下次跳过）
  final bool? depthInfinityWorks;

  const SyncFinished({
    required this.dirsScanned,
    required this.filesFound,
    required this.audioFound,
    required this.failedDirs,
    this.cancelled = false,
    this.error,
    this.depthInfinityWorks,
  });
}

/// 主 Isolate → 爬取 Isolate 的命令。
enum SyncCommand { pause, resume, cancel }
