import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:coriander_player/app_storage.dart';
import 'package:coriander_player/platform_helper.dart';
import 'package:coriander_player/utils.dart';

class _CacheEntry {
  String filePath;
  int fileSize;
  DateTime lastAccessed;

  _CacheEntry({
    required this.filePath,
    required this.fileSize,
    required this.lastAccessed,
  });

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'fileSize': fileSize,
        'lastAccessed': lastAccessed.toIso8601String(),
      };

  factory _CacheEntry.fromJson(Map<String, dynamic> json) => _CacheEntry(
        filePath: json['filePath'] as String,
        fileSize: json['fileSize'] as int? ?? 0,
        lastAccessed: json['lastAccessed'] != null
            ? DateTime.parse(json['lastAccessed'] as String)
            : DateTime.now(),
      );
}

class CloudCacheManager {
  static final CloudCacheManager _instance = CloudCacheManager._();
  static CloudCacheManager get instance => _instance;

  CloudCacheManager._();

  static String _defaultCacheDir = '';
  static String _customCacheDir = '';

  int _maxCacheSizeBytes = 2 * 1024 * 1024 * 1024;
  int get maxCacheSizeBytes => _maxCacheSizeBytes;

  static const int noLimit = -1;

  void setMaxCacheSizeMB(int sizeMB) {
    if (sizeMB == noLimit) {
      _maxCacheSizeBytes = noLimit;
    } else {
      _maxCacheSizeBytes = sizeMB * 1024 * 1024;
    }
  }

  int get maxCacheSizeMB {
    if (_maxCacheSizeBytes == noLimit) return noLimit;
    return (_maxCacheSizeBytes / (1024 * 1024)).round();
  }

  static Future<void> init() async {
    final appData = await _getAppDataDir();
    _defaultCacheDir = path.join(appData, 'cloud_cache');
    await _loadCustomDirConfig();
    final dir = Directory(_instance.cacheDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    await _instance._migrateLegacyCache();
    await _instance._loadIndex();
  }

  /// 旧版本把云音频缓存放在 Application Support/cloud_cache，
  /// 现在统一到应用数据目录；这里做一次性搬运，避免用户已缓存的歌曲被丢弃。
  Future<void> _migrateLegacyCache() async {
    try {
      if (_customCacheDir.isNotEmpty) return;
      final indexFile = File(path.join(cacheDir, 'cache_index.json'));
      if (await indexFile.exists()) return;
      final legacy = Directory(path.join(
        (await getApplicationSupportDirectory()).path,
        'cloud_cache',
      ));
      if (!await legacy.exists()) return;
      await for (final entity in legacy.list()) {
        if (entity is! File) continue;
        if (path.basename(entity.path) == 'cache_index.json') continue;
        final target = File(path.join(cacheDir, path.basename(entity.path)));
        if (!await target.exists()) {
          await entity.copy(target.path);
        }
      }
      final legacyIndex = File(path.join(legacy.path, 'cache_index.json'));
      if (await legacyIndex.exists()) {
        await legacyIndex.copy(indexFile.path);
      }
      LOGGER.i('[CloudCache] migrated legacy cache from ${legacy.path}');
    } catch (e) {
      LOGGER.w('[CloudCache] legacy migration skipped: $e');
    }
  }

  static Future<String> _getAppDataDir() async {
    // 与应用其它数据（索引、数据库、日志）同一个根目录：
    // iOS 为 <Documents>/coriander_player，macOS 为 ~/Library/Application Support/coriander_player
    final dir = await getAppDataDir();
    return dir.path;
  }

  static Future<File> _getConfigFile() async {
    final appDir = await getApplicationSupportDirectory();
    return File(path.join(appDir.path, 'cloud_cache_config.json'));
  }

  static Future<void> _loadCustomDirConfig() async {
    final configFile = await _getConfigFile();
    if (await configFile.exists()) {
      try {
        final content = await configFile.readAsString();
        final Map<String, dynamic> json = jsonDecode(content);
        final customDir = json['cacheDir'] as String?;
        if (customDir != null &&
            customDir.isNotEmpty &&
            await Directory(customDir).exists()) {
          _customCacheDir = customDir;
        }
      } catch (e) {
        LOGGER.e('[CloudCache] failed to load config: $e');
      }
    }
  }

  static Future<void> _saveCustomDirConfig() async {
    final configFile = await _getConfigFile();
    await configFile.parent.create(recursive: true);
    await configFile.writeAsString(jsonEncode({'cacheDir': _customCacheDir}));
  }

  String _cacheDir = '';
  String get cacheDir {
    if (_cacheDir.isNotEmpty) return _cacheDir;
    if (_customCacheDir.isNotEmpty) return _customCacheDir;
    return _defaultCacheDir;
  }

  set cacheDir(String value) {
    _cacheDir = value;
  }

  Future<void> setCacheDirAndPersist(String newDir) async {
    final oldDir = cacheDir;
    _cacheDir = newDir;
    _customCacheDir = newDir;
    await _saveCustomDirConfig();

    final newDirectory = Directory(newDir);
    if (!await newDirectory.exists()) {
      await newDirectory.create(recursive: true);
    }

    if (oldDir != newDir) {
      await _migrateCache(oldDir, newDir);
    }
  }

  Future<void> _migrateCache(String oldDir, String newDir) async {
    final oldDirectory = Directory(oldDir);
    if (!await oldDirectory.exists()) return;

    await for (final entity in oldDirectory.list()) {
      if (entity is File) {
        final fileName = path.basename(entity.path);
        try {
          final newPath = path.join(newDir, fileName);
          await entity.rename(newPath);
        } catch (e) {
          try {
            final newPath = path.join(newDir, path.basename(entity.path));
            await entity.copy(newPath);
            await entity.delete();
          } catch (e2) {
            LOGGER.e('[CloudCache] migration failed for ${entity.path}: $e2');
          }
        }
      }
    }

    _cacheEntries.clear();
    await _loadIndex();
    LOGGER.i('[CloudCache] migrated cache from $oldDir to $newDir');
  }

  final Map<String, _CacheEntry> _cacheEntries = {};

  Map<String, String> get cacheIndex =>
      Map.unmodifiable(_cacheEntries.map((k, v) => MapEntry(k, v.filePath)));

  File _getIndexFile() => File(path.join(cacheDir, 'cache_index.json'));

  Future<void> _loadIndex() async {
    final indexFile = _getIndexFile();
    if (!await indexFile.exists()) {
      await _migrateFromOldIndex();
      return;
    }

    try {
      final content = await indexFile.readAsString();
      final Map<String, dynamic> json = jsonDecode(content);

      if (json.isEmpty) {
        await _migrateFromOldIndex();
        return;
      }

      final firstValue = json.values.first;
      if (firstValue is String) {
        await _migrateFromOldIndex();
        return;
      }

      _cacheEntries.clear();
      json.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          _cacheEntries[key] = _CacheEntry.fromJson(value);
        }
      });
      LOGGER.i('[CloudCache] loaded ${_cacheEntries.length} cache entries');
    } catch (e) {
      LOGGER.e('[CloudCache] failed to load index: $e');
      await _migrateFromOldIndex();
    }
  }

  Future<void> _migrateFromOldIndex() async {
    final indexFile = _getIndexFile();
    if (!await indexFile.exists()) return;

    try {
      final content = await indexFile.readAsString();
      final Map<String, dynamic> json = jsonDecode(content);
      _cacheEntries.clear();

      for (final entry in json.entries) {
        if (entry.value is String) {
          final filePath = entry.value as String;
          final file = File(filePath);
          int fileSize = 0;
          if (await file.exists()) {
            try {
              fileSize = await file.length();
            } catch (_) {}
          }
          _cacheEntries[entry.key] = _CacheEntry(
            filePath: filePath,
            fileSize: fileSize,
            lastAccessed: await _getFileLastModified(file),
          );
        }
      }

      await _saveIndex();
      LOGGER.i(
          '[CloudCache] migrated ${_cacheEntries.length} entries from old index format');
    } catch (e) {
      LOGGER.e('[CloudCache] failed to migrate old index: $e');
    }
  }

  Future<DateTime> _getFileLastModified(File file) async {
    try {
      if (await file.exists()) {
        return await file.lastModified();
      }
    } catch (_) {}
    return DateTime.now();
  }

  Future<void> _saveIndex() async {
    final indexFile = _getIndexFile();
    final json = _cacheEntries.map((k, v) => MapEntry(k, v.toJson()));
    await indexFile.writeAsString(jsonEncode(json));
  }

  String _cacheKey(String webdavPath) {
    return md5.convert(utf8.encode(webdavPath)).toString();
  }

  /// 这条路径被 UI 每帧调用（封面/播放条会在 build 里查询），
  /// 所以不能每次都打日志 + 全量 stat：日志 I/O 和同步文件检查本身就是发热源。
  /// 文件存在性校验改为 30 秒一次，其余直接命中内存索引。
  final Map<String, DateTime> _verifiedAt = {};
  static const _verifyInterval = Duration(seconds: 30);

  String? getCachedFilePath(String webdavPath) {
    final key = _cacheKey(webdavPath);
    final entry = _cacheEntries[key];
    if (entry == null) return null;

    final verified = _verifiedAt[key];
    final now = DateTime.now();
    if (verified == null || now.difference(verified) > _verifyInterval) {
      if (!File(entry.filePath).existsSync()) {
        _cacheEntries.remove(key);
        _verifiedAt.remove(key);
        return null;
      }
      _verifiedAt[key] = now;
    }

    entry.lastAccessed = now;
    return entry.filePath;
  }

  bool isCached(String webdavPath) {
    return getCachedFilePath(webdavPath) != null;
  }

  /// 非法文件名字符替换（Windows/macOS/iOS 取交集）
  static String _sanitizeSegment(String s) {
    var out = s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    if (out.isEmpty) out = '_';
    // 长度兜底，避免单段过长导致路径超过文件系统限制
    if (out.length > 60) {
      final dot = out.lastIndexOf('.');
      final ext = dot > 0 ? out.substring(dot) : '';
      final base = dot > 0 ? out.substring(0, dot) : out;
      out = '${base.substring(0, base.length > 50 ? 50 : base.length)}$ext';
    }
    return out;
  }

  /// 按 WebDAV 原始层级生成缓存路径：
  /// 歌手/专辑/歌手 - 歌名.flac → <cache>/歌手/专辑/歌手 - 歌名.flac
  /// 这样缓存目录本身就是一棵可读的音乐树，用户可以直接打开浏览。
  /// 路径过长或层级异常时退回 md5 平铺命名。
  String _cacheFilePath(String webdavPath, String key, String? originalName,
      {String? scope}) {
    try {
      final parts =
          webdavPath.split('/').where((e) => e.trim().isNotEmpty).toList();
      if (parts.isEmpty) return path.join(cacheDir, '$key.audio');

      final segments = <String>[];
      for (var i = 0; i < parts.length; i++) {
        final isLast = i == parts.length - 1;
        final raw = isLast ? (originalName ?? parts[i]) : parts[i];
        segments.add(_sanitizeSegment(raw));
      }

      final baseSegments = <String>[];
      if (scope != null && scope.trim().isNotEmpty) {
        for (final part in scope.split('/')) {
          if (part.trim().isEmpty) continue;
          baseSegments.add(_sanitizeSegment(part));
        }
      }
      final rel = path.joinAll([...baseSegments, ...segments]);
      // 单条路径限制在 180 字符以内（各平台 filename 上限 255，留足余量）
      if (rel.length > 180) {
        return path.join(
            cacheDir,
            '${_sanitizeSegment(key)}'
            '${path.extension(originalName ?? parts.last)}');
      }
      return path.join(cacheDir, rel);
    } catch (_) {
      return path.join(cacheDir, '$key.audio');
    }
  }

  Future<String> saveToCache(String webdavPath, List<int> bytes,
      {String? originalName, String? scope}) async {
    final key = _cacheKey(webdavPath);

    final existing = _cacheEntries[key];
    if (existing != null) {
      final oldFile = File(existing.filePath);
      if (await oldFile.exists()) {
        await oldFile.delete();
      }
      _cacheEntries.remove(key);
    }

    final cacheFilePath =
        _cacheFilePath(webdavPath, key, originalName, scope: scope);

    final cacheFile = File(cacheFilePath);
    await cacheFile.parent.create(recursive: true);
    await cacheFile.writeAsBytes(bytes);

    _cacheEntries[key] = _CacheEntry(
      filePath: cacheFilePath,
      fileSize: bytes.length,
      lastAccessed: DateTime.now(),
    );
    await _saveIndex();

    LOGGER.i(
        '[CloudCache] cached: $webdavPath -> $cacheFilePath (${bytes.length} bytes)');

    await _evictIfNeeded();
    return cacheFilePath;
  }

  Future<String> saveStreamToCache(String webdavPath, Stream<List<int>> stream,
      {String? originalName, String? scope}) async {
    final key = _cacheKey(webdavPath);

    final existing = _cacheEntries[key];
    if (existing != null) {
      final oldFile = File(existing.filePath);
      if (await oldFile.exists()) {
        await oldFile.delete();
      }
      _cacheEntries.remove(key);
    }

    final cacheFilePath =
        _cacheFilePath(webdavPath, key, originalName, scope: scope);

    final cacheFile = File(cacheFilePath);
    await cacheFile.parent.create(recursive: true);
    final sink = cacheFile.openWrite();
    int totalBytes = 0;
    await for (final chunk in stream) {
      sink.add(chunk);
      totalBytes += chunk.length;
    }
    await sink.close();

    _cacheEntries[key] = _CacheEntry(
      filePath: cacheFilePath,
      fileSize: totalBytes,
      lastAccessed: DateTime.now(),
    );
    await _saveIndex();

    LOGGER.i(
        '[CloudCache] stream cached: $webdavPath -> $cacheFilePath ($totalBytes bytes)');

    await _evictIfNeeded();
    return cacheFilePath;
  }

  Future<void> _evictIfNeeded() async {
    if (_maxCacheSizeBytes == noLimit) return;

    final totalSize =
        _cacheEntries.values.fold<int>(0, (sum, e) => sum + e.fileSize);
    if (totalSize <= _maxCacheSizeBytes) return;

    final sorted = _cacheEntries.entries.toList()
      ..sort((a, b) => a.value.lastAccessed.compareTo(b.value.lastAccessed));

    int currentSize = totalSize;
    final targetSize = (_maxCacheSizeBytes * 0.8).round();

    for (final entry in sorted) {
      if (currentSize <= targetSize) break;

      final file = File(entry.value.filePath);
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        LOGGER.w(
            '[CloudCache] failed to delete evicted file: ${entry.value.filePath}: $e');
      }

      currentSize -= entry.value.fileSize;
      _cacheEntries.remove(entry.key);
      LOGGER.i(
          '[CloudCache] evicted: ${entry.key} (${formatSize(entry.value.fileSize)})');
    }

    await _saveIndex();
    LOGGER.i(
        '[CloudCache] eviction complete, cache size: ${formatSize(currentSize)}');
  }

  Future<void> evictIfNeeded() async => await _evictIfNeeded();

  Future<int> getCacheSize() async {
    int totalSize = 0;
    for (final entry in _cacheEntries.values) {
      final file = File(entry.filePath);
      if (await file.exists()) {
        try {
          final actualSize = await file.length();
          entry.fileSize = actualSize;
          totalSize += actualSize;
        } catch (_) {
          totalSize += entry.fileSize;
        }
      }
    }
    return totalSize;
  }

  int get cachedEntryCount => _cacheEntries.length;

  Future<int> getCacheFileCount() async {
    final dir = Directory(cacheDir);
    if (!await dir.exists()) return 0;

    int count = 0;
    await for (final entity in dir.list(recursive: true)) {
      if (entity is File) {
        final ext = path.extension(entity.path).toLowerCase();
        if ({
          '.mp3',
          '.flac',
          '.wav',
          '.aac',
          '.m4a',
          '.ogg',
          '.opus',
          '.ape',
          '.wma'
        }.contains(ext)) {
          count++;
        }
      }
    }
    return count;
  }

  Future<void> clearCache() async {
    final dir = Directory(cacheDir);
    if (await dir.exists()) {
      await for (final entity in dir.list()) {
        if (entity is File &&
            path.basename(entity.path) != 'cache_index.json') {
          await entity.delete();
        }
      }
    }
    _cacheEntries.clear();
    await _saveIndex();
    LOGGER.i('[CloudCache] cache cleared');
  }

  Future<void> removeCache(String webdavPath) async {
    final key = _cacheKey(webdavPath);
    final entry = _cacheEntries.remove(key);
    if (entry != null) {
      final file = File(entry.filePath);
      if (await file.exists()) {
        await file.delete();
      }
      await _saveIndex();
    }
  }

  String formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
