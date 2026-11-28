import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:coriander_player/app_storage.dart';
import 'package:coriander_player/cloud_service/cloud_service_manager.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:path_provider/path_provider.dart';

/// 封面和歌词本地缓存管理
///
/// 新版缓存目录结构（按网盘层级组织，便于直接浏览和排障）：
///   cache_dir/
///     covers/
///       webdav/
///         {连接名}/{艺术家}/{专辑}/{歌名}.{audioId前8位}.jpg
///     lyrics/
///       webdav/
///         {连接名}/{艺术家}/{专辑}/{歌名}.{audioId前8位}.lrc
///     _index.json   ← audioId -> 相对路径，读取时用它定位，不必重算层级
///
/// 旧版平铺文件（covers/{audioId}.jpg、lyrics/{audioId}.lrc）仍可命中，
/// 新写入进入层级目录，写成功后清掉对应 audioId 的平铺旧文件。
class MediaCache {
  static MediaCache? _instance;
  final Logger _log = Logger(printer: PrettyPrinter(methodCount: 0));

  Directory? _cacheDir;

  /// audioId -> 相对 cache_dir 的文件路径
  final Map<String, String> _coverIndex = {};
  final Map<String, String> _lyricIndex = {};
  bool _indexLoaded = false;
  Timer? _saveTimer;

  static const List<String> _coverExts = ['.jpg', '.png', '.webp', '.bmp'];
  static const List<String> _lyricExts = ['.lrc', '.txt'];

  MediaCache._();

  static MediaCache get instance {
    _instance ??= MediaCache._();
    return _instance!;
  }

  /// 获取缓存根目录
  Future<Directory> get cacheDir async {
    if (_cacheDir != null) return _cacheDir!;

    final appDir = await getAppDataDir();
    _cacheDir = Directory(p.join(appDir.path, 'media_cache'));

    // 旧版本放在 Application Support/media_cache，搬过来免得封面、歌词全部重下。
    if (!_cacheDir!.existsSync()) {
      try {
        final legacy = Directory(
          p.join((await getApplicationSupportDirectory()).path, 'media_cache'),
        );
        if (legacy.existsSync()) {
          await _copyDir(legacy, _cacheDir!);
          _log.i('[MediaCache] migrated legacy cache from ${legacy.path}');
        }
      } catch (e) {
        _log.w('[MediaCache] legacy migration skipped: $e');
      }
    }

    if (!_cacheDir!.existsSync()) {
      _cacheDir!.createSync(recursive: true);
      _log.i('[MediaCache] Created cache directory: ${_cacheDir!.path}');
    }

    return _cacheDir!;
  }

  Future<void> _copyDir(Directory from, Directory to) async {
    if (!to.existsSync()) to.createSync(recursive: true);
    await for (final entity in from.list()) {
      final name = p.basename(entity.path);
      if (entity is File) {
        await entity.copy(p.join(to.path, name));
      } else if (entity is Directory) {
        await _copyDir(entity, Directory(p.join(to.path, name)));
      }
    }
  }

  /// 获取封面缓存目录
  Future<Directory> get coversDir async {
    final dir = Directory(p.join((await cacheDir).path, 'covers'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// 获取歌词缓存目录
  Future<Directory> get lyricsDir async {
    final dir = Directory(p.join((await cacheDir).path, 'lyrics'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  // ==================== 索引 ====================

  Future<void> _ensureIndex() async {
    if (_indexLoaded) return;
    _indexLoaded = true;
    try {
      final file = File(p.join((await cacheDir).path, '_index.json'));
      if (file.existsSync()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          final covers = decoded['covers'];
          if (covers is Map) {
            covers.forEach((k, v) {
              if (v is String) _coverIndex[k.toString()] = v;
            });
          }
          final lyrics = decoded['lyrics'];
          if (lyrics is Map) {
            lyrics.forEach((k, v) {
              if (v is String) _lyricIndex[k.toString()] = v;
            });
          }
        }
      }
    } catch (e) {
      _log.w('[MediaCache] index load failed: $e');
    }
  }

  void _scheduleIndexSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), _saveIndex);
  }

  Future<void> _saveIndex() async {
    try {
      final dir = await cacheDir;
      final file = File(p.join(dir.path, '_index.json'));
      await file.writeAsString(jsonEncode({
        'covers': _coverIndex,
        'lyrics': _lyricIndex,
      }));
    } catch (e) {
      _log.w('[MediaCache] index save failed: $e');
    }
  }

  String? _absOf(String relPath) {
    final dir = _cacheDir;
    if (dir == null) return null;
    return p.join(dir.path, relPath);
  }

  // ==================== 层级命名 ====================

  String _sanitize(String input, {int maxLen = 48}) {
    var s = input.trim();
    if (s.isEmpty) return '_';
    s = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
    s = s.replaceAll(RegExp(r'[.\s]+$'), '');
    if (s.isEmpty) return '_';
    if (s.length > maxLen) s = s.substring(0, maxLen);
    return s;
  }

  /// 由 Audio 生成层级目录（相对 covers/、lyrics/ 之下）
  /// 形如 webdav/{连接名}/{艺术家}/{专辑}
  String _dirHintForAudio(Audio audio) {
    final parts = <String>[];
    if (audio.isCloudAudio) {
      final type = _connectionTypeName(audio.connectionId);
      if (type != null) parts.add(type);
      final name = _connectionName(audio.connectionId);
      if (name != null) parts.add(name);
    }
    if (audio.artist.trim().isNotEmpty) {
      final first = audio.splitedArtists.isNotEmpty
          ? audio.splitedArtists.first
          : audio.artist;
      parts.add(first);
    }
    if (audio.album.trim().isNotEmpty) parts.add(audio.album);
    if (parts.isEmpty) return '';
    return parts.map((e) => _sanitize(e)).join('/');
  }

  String? _connectionTypeName(String? connectionId) {
    try {
      for (final conn in CloudServiceManager.instance.connections) {
        if (conn.id == connectionId) return conn.type.name;
      }
    } catch (_) {}
    return null;
  }

  String? _connectionName(String? connectionId) {
    try {
      for (final conn in CloudServiceManager.instance.connections) {
        if (conn.id == connectionId) return conn.name;
      }
    } catch (_) {}
    return null;
  }

  /// 文件名主干：{歌名}.{audioId前8位}
  String _fileStemForAudio(String audioId, Audio? audio) {
    final shortId = audioId.length > 8 ? audioId.substring(0, 8) : audioId;
    final title = audio?.title.trim() ?? '';
    if (title.isEmpty) return shortId;
    return '${_sanitize(title)}.$shortId';
  }

  // ==================== 封面缓存 ====================

  /// 保存封面到缓存（传入 [audio] 时按 网盘类型/连接名/艺术家/专辑 分层存放）
  Future<String> saveCover(String audioId, Uint8List data,
      {String mimeType = 'image/jpeg', Audio? audio}) async {
    await _ensureIndex();
    final base = await coversDir;
    final ext = _mimeTypeToExtension(mimeType);

    final dirHint = audio == null ? '' : _dirHintForAudio(audio);
    final stem = _fileStemForAudio(audioId, audio);

    final dir = dirHint.isEmpty ? base : Directory(p.join(base.path, dirHint));
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final file = File(p.join(dir.path, '$stem$ext'));
    await file.writeAsBytes(data);
    _log.i('[MediaCache] Cover saved: ${file.path} (${data.length} bytes)');

    final newRel = p.relative(file.path, from: (await cacheDir).path);
    final oldRel = _coverIndex[audioId];
    _coverIndex[audioId] = newRel;
    _scheduleIndexSave();
    await _removeStaleCoverFiles(audioId, keep: file.path, oldRel: oldRel);

    return file.path;
  }

  Future<void> _removeStaleCoverFiles(String audioId,
      {required String keep, String? oldRel}) async {
    if (oldRel != null) {
      final abs = _absOf(oldRel);
      if (abs != null && abs != keep) {
        final f = File(abs);
        if (f.existsSync()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
    final base = await coversDir;
    for (final ext in _coverExts) {
      final f = File(p.join(base.path, '$audioId$ext'));
      if (f.existsSync() && f.path != keep) {
        try {
          await f.delete();
          _log.d('[MediaCache] Removed legacy cover cache: ${f.path}');
        } catch (_) {}
      }
    }
  }

  /// 获取缓存的封面，返回 (字节, mimeType) 或 null
  Future<(Uint8List, String)?> getCover(String audioId) async {
    final path = await getCoverPath(audioId);
    if (path == null) return null;
    final data = await File(path).readAsBytes();
    final mimeType = _extensionToMimeType(p.extension(path).toLowerCase());
    return (Uint8List.fromList(data), mimeType);
  }

  /// 获取缓存的封面文件路径
  Future<String?> getCoverPath(String audioId) async {
    await _ensureIndex();

    final rel = _coverIndex[audioId];
    if (rel != null) {
      final abs = _absOf(rel);
      if (abs != null && File(abs).existsSync()) return abs;
    }

    final base = await coversDir;
    for (final ext in _coverExts) {
      final file = File(p.join(base.path, '$audioId$ext'));
      if (file.existsSync()) return file.path;
    }
    return null;
  }

  /// 删除封面缓存
  Future<bool> deleteCover(String audioId) async {
    await _ensureIndex();
    bool deleted = false;

    final rel = _coverIndex.remove(audioId);
    if (rel != null) {
      final abs = _absOf(rel);
      if (abs != null && File(abs).existsSync()) {
        await File(abs).delete();
        deleted = true;
      }
    }

    final base = await coversDir;
    for (final ext in _coverExts) {
      final file = File(p.join(base.path, '$audioId$ext'));
      if (file.existsSync()) {
        await file.delete();
        deleted = true;
      }
    }

    if (deleted) {
      _scheduleIndexSave();
      _log.i('[MediaCache] Cover deleted for: $audioId');
    }
    return deleted;
  }

  Future<bool> hasCover(String audioId) async {
    final path = await getCoverPath(audioId);
    return path != null;
  }

  // ==================== 歌词缓存 ====================

  /// 保存歌词到缓存；synced=true 存 .lrc，否则 .txt
  Future<String> saveLyric(String audioId, String lyricText,
      {bool synced = true, Audio? audio}) async {
    await _ensureIndex();
    final base = await lyricsDir;
    final ext = synced ? '.lrc' : '.txt';

    final dirHint = audio == null ? '' : _dirHintForAudio(audio);
    final stem = _fileStemForAudio(audioId, audio);

    final dir = dirHint.isEmpty ? base : Directory(p.join(base.path, dirHint));
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final file = File(p.join(dir.path, '$stem$ext'));
    await file.writeAsString(lyricText);
    _log.i('[MediaCache] Lyric saved: ${file.path}');

    final newRel = p.relative(file.path, from: (await cacheDir).path);
    final oldRel = _lyricIndex[audioId];
    _lyricIndex[audioId] = newRel;
    _scheduleIndexSave();
    await _removeStaleLyricFiles(audioId, keep: file.path, oldRel: oldRel);

    return file.path;
  }

  Future<void> _removeStaleLyricFiles(String audioId,
      {required String keep, String? oldRel}) async {
    if (oldRel != null) {
      final abs = _absOf(oldRel);
      if (abs != null && abs != keep) {
        final f = File(abs);
        if (f.existsSync()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
    final base = await lyricsDir;
    for (final ext in _lyricExts) {
      final f = File(p.join(base.path, '$audioId$ext'));
      if (f.existsSync() && f.path != keep) {
        try {
          await f.delete();
          _log.d('[MediaCache] Removed legacy lyric cache: ${f.path}');
        } catch (_) {}
      }
    }
  }

  /// 获取缓存的歌词，返回 (文本, isSynced) 或 null
  Future<(String, bool)?> getLyric(String audioId) async {
    final path = await getLyricPath(audioId);
    if (path == null) return null;
    final text = await File(path).readAsString();
    return (text, p.extension(path).toLowerCase() == '.lrc');
  }

  /// 获取缓存的歌词文件路径
  Future<String?> getLyricPath(String audioId) async {
    await _ensureIndex();

    final rel = _lyricIndex[audioId];
    if (rel != null) {
      final abs = _absOf(rel);
      if (abs != null && File(abs).existsSync()) return abs;
    }

    final base = await lyricsDir;
    for (final ext in _lyricExts) {
      final file = File(p.join(base.path, '$audioId$ext'));
      if (file.existsSync()) return file.path;
    }
    return null;
  }

  /// 删除歌词缓存
  Future<bool> deleteLyric(String audioId) async {
    await _ensureIndex();
    bool deleted = false;

    final rel = _lyricIndex.remove(audioId);
    if (rel != null) {
      final abs = _absOf(rel);
      if (abs != null && File(abs).existsSync()) {
        await File(abs).delete();
        deleted = true;
      }
    }

    final base = await lyricsDir;
    for (final ext in _lyricExts) {
      final file = File(p.join(base.path, '$audioId$ext'));
      if (file.existsSync()) {
        await file.delete();
        deleted = true;
      }
    }

    if (deleted) {
      _scheduleIndexSave();
      _log.i('[MediaCache] Lyric deleted for: $audioId');
    }
    return deleted;
  }

  Future<bool> hasLyric(String audioId) async {
    final path = await getLyricPath(audioId);
    return path != null;
  }

  // ==================== 缓存管理 ====================

  /// 获取缓存总大小（字节）
  Future<int> getCacheSize() async {
    final dir = await cacheDir;
    if (!dir.existsSync()) return 0;

    int totalSize = 0;
    await for (final entity in dir.list(recursive: true)) {
      if (entity is File) {
        totalSize += await entity.length();
      }
    }
    return totalSize;
  }

  /// 清理所有缓存
  Future<void> clearAll() async {
    final dir = await cacheDir;
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
      dir.createSync(recursive: true);
      _coverIndex.clear();
      _lyricIndex.clear();
      _scheduleIndexSave();
      _log.i('[MediaCache] All cache cleared');
    }
  }

  /// 清理指定 audioId 的所有缓存
  Future<void> clearForAudio(String audioId) async {
    await deleteCover(audioId);
    await deleteLyric(audioId);
  }

  // ==================== 私有方法 ====================

  String _mimeTypeToExtension(String mimeType) {
    switch (mimeType.toLowerCase()) {
      case 'image/png':
        return '.png';
      case 'image/webp':
        return '.webp';
      case 'image/bmp':
        return '.bmp';
      case 'image/gif':
        return '.gif';
      case 'image/jpeg':
      case 'image/jpg':
      default:
        return '.jpg';
    }
  }

  String _extensionToMimeType(String ext) {
    switch (ext) {
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      case '.bmp':
        return 'image/bmp';
      case '.gif':
        return 'image/gif';
      case '.jpg':
      default:
        return 'image/jpeg';
    }
  }
}
