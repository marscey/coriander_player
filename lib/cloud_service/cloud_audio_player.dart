import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as path;
import 'package:coriander_player/cloud_index/cloud_index_store.dart';
import 'package:coriander_player/cloud_service/webdav_service.dart' as webdav;
import 'package:coriander_player/cloud_service/cloud_cache_manager.dart';
import 'package:coriander_player/cloud_service/cloud_cover_prefetcher.dart';
import 'package:coriander_player/cloud_service/cloud_service_manager.dart';
import 'package:coriander_player/cloud_service/cloud_connection.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/metadata/media_cache.dart';
import 'package:coriander_player/metadata/metadata_service.dart';
import 'package:coriander_player/metadata/metadata_store.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/play_service/engine/player_engine_type.dart';
import 'package:coriander_player/src/rust/api/tag_reader.dart';
import 'package:coriander_player/theme_provider.dart';
import 'package:coriander_player/app_settings.dart';
import 'package:coriander_player/utils.dart';

class ResolvedStreaming {
  final String url;
  final Map<String, String>? headers;
  ResolvedStreaming({required this.url, this.headers});
}

class CloudAudioPlayer {
  static bool get _supportsStreaming {
    final engineType = AppSettings.instance.playerEngineType ??
        PlayerEngineType.defaultForPlatform;
    return engineType == PlayerEngineType.mediaKit;
  }

  static final Map<String, webdav.WebDavService> _pathToService = {};

  static void registerPath(String webdavPath, webdav.WebDavService service) {
    _pathToService[webdavPath] = service;
  }

  static Future<webdav.WebDavService?> _findServiceForPath(
      String webdavPath) async {
    var service = _pathToService[webdavPath];
    if (service != null) return service;

    try {
      final manager = CloudServiceManager.instance;
      await manager.ready;

      final audio = AudioLibrary.instance.audioCollection
          .where((a) => a.path == webdavPath)
          .firstOrNull;
      if (audio?.connectionId != null) {
        service = manager.getService(audio!.connectionId!);
        if (service != null) {
          _pathToService[webdavPath] = service;
          return service;
        }
      }

      for (final conn in manager.connections) {
        if (conn.type == CloudServiceType.webdav) {
          final svc = manager.getService(conn.id);
          if (svc != null) {
            _pathToService[webdavPath] = svc;
            return svc;
          }
        }
      }
    } catch (e) {
      LOGGER.w('[CloudAudioPlayer] CloudServiceManager not available: $e');
    }

    return null;
  }

  static Future<ResolvedStreaming> resolveStreamingUrl(
      String webdavPath) async {
    final service = await _findServiceForPath(webdavPath);
    if (service == null) {
      throw Exception(
          '[CloudAudioPlayer] no service registered for path: $webdavPath');
    }
    final streamingUrl = await service.getStreamingUrl(webdavPath);
    final isCdnUrl = streamingUrl.startsWith('https://') ||
        streamingUrl.startsWith('http://');
    final authHeaders = isCdnUrl &&
            (streamingUrl.contains('X-Amz-Signature') ||
                streamingUrl.contains('x-amz'))
        ? null
        : service.getAuthHeaders();
    LOGGER.i(
        '[CloudAudioPlayer] resolved: $webdavPath -> CDN=$isCdnUrl, hasHeaders=${authHeaders != null}');
    return ResolvedStreaming(url: streamingUrl, headers: authHeaders);
  }

  /// 从文件名解析标题和艺术家。
  /// 支持格式："艺术家 - 标题.ext"、"标题.ext"
  static ({String title, String artist}) parseFileName(String fileName) {
    final ext = path.extension(fileName);
    final nameWithoutExt = fileName.replaceAll(ext, '');

    // 尝试按 "艺术家 - 标题" 格式解析
    // 支持的分隔符: " - ", " — ", " – "
    final separators = [' - ', ' — ', ' – '];
    for (final sep in separators) {
      final idx = nameWithoutExt.indexOf(sep);
      if (idx > 0 && idx < nameWithoutExt.length - sep.length) {
        final artist = nameWithoutExt.substring(0, idx).trim();
        final title = nameWithoutExt.substring(idx + sep.length).trim();
        if (artist.isNotEmpty && title.isNotEmpty) {
          return (title: title, artist: artist);
        }
      }
    }

    return (title: nameWithoutExt, artist: '');
  }

  static Audio _createStreamingAudio(
      webdav.WebDavFile file, webdav.WebDavService service,
      {String? connectionId}) {
    registerPath(file.path, service);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final parsed = parseFileName(file.name);
    return Audio(
      parsed.title,
      parsed.artist,
      '',
      '', // genre
      null, // year
      '', // date
      0,
      0,
      null,
      null,
      file.path,
      now,
      now,
      'Cloud',
      connectionId: connectionId,
      fileSize: file.size > 0 ? file.size : null,
    );
  }

  /// 统一的云音频元数据获取入口（单链路）。
  ///
  /// 流程：
  /// 1. 检查 nowPlaying 是否已有完整元数据：
  ///    a. 元数据完整 + 封面存在 → 直接返回，无需任何操作
  ///    b. 元数据完整 + 封面缺失 → 只补封面 → applyThemeFromAudio
  ///    c. 元数据缺失 → 进入步骤 2
  /// 2. 从音乐库查找 → 命中则复制元数据+封面 → applyThemeFromAudio
  /// 3. Range 请求快速获取 → applyThemeFromAudio
  /// 4. 等待缓存完成后全量读取 → applyThemeFromAudio
  static Future<void> _updateMetadataAsync(
    webdav.WebDavService service,
    webdav.WebDavFile file,
  ) async {
    try {
      final webdavPath = file.path;
      final playbackService = PlayService.instance.playbackService;

      // 安全检查：nowPlaying 已经不是这首歌了，跳过
      if (playbackService.nowPlaying?.path != webdavPath) return;
      final np = playbackService.nowPlaying!;

      // Step 1: 元数据已存在？
      if (np.artist.isNotEmpty && np.duration > 0) {
        if (np.coverImage != null) {
          // 元数据和封面都存在，无需更新
          return;
        }
        // 只缺封面，从缓存文件获取
        LOGGER.i(
            '[CloudAudioPlayer] metadata complete, fetching cover only: $webdavPath');
        await _fetchCoverFromCacheFile(np, webdavPath);
        if (playbackService.nowPlaying?.path != webdavPath) return;
        playbackService.refreshNowPlaying();
        AudioLibrary.instance.notifyUpdated();
        ThemeProvider.instance.applyThemeFromAudio(np);
        return;
      }

      // Step 2: 从音乐库查找
      final library = AudioLibrary.instance;
      final existingInLib = library.audioCollection
          .where((a) => a.path == webdavPath && a.artist.isNotEmpty)
          .firstOrNull;
      if (existingInLib != null) {
        LOGGER.i('[CloudAudioPlayer] metadata from library: $webdavPath');
        _copyMetadataFromLibrary(np, existingInLib);
        if (np.coverImage == null) {
          await _fetchCoverFromCacheFile(np, webdavPath);
        } else {
          // 已有封面，确保音乐库同步
          AudioLibrary.instance.notifyUpdated();
        }
        if (playbackService.nowPlaying?.path != webdavPath) return;
        playbackService.refreshNowPlaying();
        AudioLibrary.instance.notifyUpdated();
        ThemeProvider.instance.applyThemeFromAudio(np);
        return;
      }

      // Step 3: Range 请求快速获取元数据
      final rangeOk = await _updateMetadataViaRange(service, file);
      if (rangeOk) return;

      // Step 4: 等待缓存完成后全量读取
      await _updateMetadataViaFullDownload(service, file);
    } catch (e) {
      LOGGER.e('[CloudAudioPlayer] 异步更新元数据失败: $e');
    }
  }

  /// 统一应用封面到 Audio：设置封面 + 保存缓存 + 设置 source + 通知 UI 刷新
  static Future<void> _applyCoverToAudio(
    Audio audio,
    Uint8List picBytes,
  ) async {
    final coverImg = MemoryImage(picBytes);
    audio.setCover(coverImg);
    for (final libAudio in AudioLibrary.instance.audioCollection) {
      if (libAudio.path == audio.path && !identical(libAudio, audio)) {
        libAudio.setCover(coverImg);
      }
    }
    try {
      final audioId = await MetadataService.instance.computeAudioId(audio);
      if (audioId != null) {
        await MediaCache.instance
            .saveCover(audioId, picBytes, mimeType: 'image/png', audio: audio);
        await MetadataStore.instance.updateCoverSource(audioId, 'embedded');
      }
    } catch (_) {}
    await audio.setCoverSource('embedded');
    CloudCoverPrefetcher.instance.reset(audio.path);
    AudioLibrary.instance.notifyUpdated();
  }

  /// 从缓存文件提取封面并设置到 audio 上。
  static Future<void> _fetchCoverFromCacheFile(
    Audio audio,
    String webdavPath,
  ) async {
    try {
      final cachedPath =
          CloudCacheManager.instance.getCachedFilePath(webdavPath);
      if (cachedPath != null) {
        final pic = await getPictureFromPath(
          path: cachedPath,
          width: 400,
          height: 400,
        );
        if (pic != null && pic.isNotEmpty) {
          await _applyCoverToAudio(audio, pic);
        }
      }
    } catch (_) {}
  }

  /// 从已下载的 head+tail bytes 中提取封面
  static Future<Uint8List?> _extractCoverFromBytes({
    required Uint8List headBytes,
    required Uint8List tailBytes,
    required int fileSize,
    required String fileName,
  }) async {
    try {
      return await getPictureFromBytes(
        headBytes: headBytes,
        tailBytes: tailBytes,
        fileSize: fileSize,
        fileName: fileName,
        width: 400,
        height: 400,
      );
    } catch (e) {
      LOGGER.w('[CloudAudioPlayer] extract cover from bytes failed: $e');
      return null;
    }
  }

  /// 从音乐库音频复制元数据到目标音频。
  static void _copyMetadataFromLibrary(Audio target, Audio source) {
    target.title = source.title;
    target.artist = source.artist;
    target.splitedArtists = source.splitedArtists;
    target.album = source.album;
    target.track = source.track;
    target.duration = source.duration;
    target.bitrate = source.bitrate;
    target.sampleRate = source.sampleRate;
    target.genre = source.genre;
    target.year = source.year;
    target.date = source.date;
    if (source.coverImage != null) {
      target.setCover(source.coverImage!);
    }
  }

  /// 通过 HTTP Range 请求快速获取云音频元数据（仅下载头尾约 192KB）。
  /// 返回 true 表示成功获取并更新了元数据。
  static Future<bool> _updateMetadataViaRange(
    webdav.WebDavService service,
    webdav.WebDavFile file,
  ) async {
    try {
      final webdavPath = file.path;
      final fileSize = await service.getFileSize(webdavPath);
      if (fileSize == null || fileSize < 128) {
        LOGGER.w(
            '[CloudAudioPlayer] cannot get file size for Range request: $webdavPath');
        return false;
      }

      final isMp4 = file.name.toLowerCase().endsWith('.m4a') ||
          file.name.toLowerCase().endsWith('.mp4');

      // 使用与 CloudCoverPrefetcher 一致的 head/tail 大小，确保能提取封面
      final headSize = (256 * 1024).clamp(0, fileSize);
      final tailSize = isMp4
          ? (256 * 1024).clamp(0, fileSize)
          : (128 * 1024).clamp(0, fileSize);
      final tailStart = (fileSize - tailSize).clamp(0, fileSize - 1);

      // 并行下载头尾
      final results = await Future.wait([
        service.downloadRange(webdavPath, 0, headSize - 1),
        service.downloadRange(webdavPath, tailStart, fileSize - 1),
      ]);

      Uint8List? headBytes = results[0];
      Uint8List? tailBytes = results[1];

      if (headBytes == null || tailBytes == null) {
        LOGGER.w('[CloudAudioPlayer] Range request failed for: $webdavPath');
        return false;
      }

      // M4A: 探测 moov 位置，必要时重新下载完整 moov
      if (isMp4) {
        String? headProbeJson;
        try {
          headProbeJson = await probeMoovInHead(headBytes: headBytes);
        } catch (_) {}

        if (headProbeJson != null) {
          final headProbe = json.decode(headProbeJson) as Map<String, dynamic>;
          final moovEnd = headProbe['moov_end'] as int;
          final complete = headProbe['complete'] as bool;
          if (!complete && moovEnd > headBytes.length) {
            final downloadEnd = moovEnd.clamp(headBytes.length, fileSize);
            LOGGER.i(
                '[CloudAudioPlayer] M4A moov in head incomplete, re-downloading 0~${downloadEnd - 1}');
            final newHeadBytes =
                await service.downloadRange(webdavPath, 0, downloadEnd - 1);
            if (newHeadBytes != null && newHeadBytes.isNotEmpty) {
              headBytes = newHeadBytes;
            }
          }
        } else {
          try {
            final tailProbeJson = await probeMoovInTail(
              tailBytes: tailBytes,
              fileSize: fileSize,
            );
            if (tailProbeJson != null) {
              final probe = json.decode(tailProbeJson) as Map<String, dynamic>;
              final moovAbsOffset = probe['moov_abs_offset'] as int;
              final moovSize = probe['moov_size'] as int;
              final complete = probe['complete'] as bool;
              if (!complete && moovSize > 0) {
                final newTailStart = moovAbsOffset.clamp(0, fileSize - 1);
                LOGGER.i(
                    '[CloudAudioPlayer] M4A moov in tail incomplete, re-downloading from $newTailStart');
                final newTailBytes = await service.downloadRange(
                    webdavPath, newTailStart, fileSize - 1);
                if (newTailBytes != null && newTailBytes.isNotEmpty) {
                  tailBytes = newTailBytes;
                }
              }
            }
          } catch (_) {}
        }
      }

      final Uint8List finalHeadBytes = headBytes!;
      final Uint8List finalTailBytes = tailBytes!;

      final jsonStr = await readMetadataFromBytes(
        headBytes: finalHeadBytes,
        tailBytes: finalTailBytes,
        fileSize: fileSize,
        fileName: file.name,
      );

      if (jsonStr == null) {
        LOGGER.w(
            '[CloudAudioPlayer] readMetadataFromBytes returned null for: $webdavPath');
        return false;
      }

      final Map<String, dynamic> meta = json.decode(jsonStr);
      LOGGER.i(
          '[CloudAudioPlayer] Range metadata: title=${meta['title']}, artist=${meta['artist']}, album=${meta['album']}, duration=${meta['duration']}');

      final playbackService = PlayService.instance.playbackService;
      if (playbackService.nowPlaying?.path == webdavPath) {
        final np = playbackService.nowPlaying!;
        if (meta['title'] != null && (meta['title'] as String).isNotEmpty) {
          np.title = meta['title'] as String;
        }
        if (meta['artist'] != null && (meta['artist'] as String).isNotEmpty) {
          np.artist = meta['artist'] as String;
          np.splitedArtists =
              np.artist.split(RegExp(AppSettings.instance.artistSplitPattern));
        }
        if (meta['album'] != null && (meta['album'] as String).isNotEmpty) {
          np.album = meta['album'] as String;
        }
        if (meta['track'] != null) {
          np.track = meta['track'] as int;
        }
        if (meta['duration'] != null && (meta['duration'] as num) > 0) {
          np.duration = (meta['duration'] as num).toInt();
        }
        if (meta['bitrate'] != null) {
          np.bitrate = meta['bitrate'] as int?;
        }
        if (meta['sample_rate'] != null) {
          np.sampleRate = meta['sample_rate'] as int?;
        }
        if (meta['genre'] != null && (meta['genre'] as String).isNotEmpty) {
          np.genre = meta['genre'] as String;
        }
        if (meta['year'] != null) {
          np.year = meta['year'] as int?;
          if (meta['date'] != null && (meta['date'] as String).isNotEmpty) {
            np.date = meta['date'] as String;
          }
        }
        np.fileSize = fileSize;

        // 优先从已下载的 Range bytes 提取封面（最快，无需等待缓存）
        bool coverSet = false;
        try {
          final picFromBytes = await _extractCoverFromBytes(
            headBytes: finalHeadBytes,
            tailBytes: finalTailBytes,
            fileSize: fileSize,
            fileName: file.name,
          );
          if (picFromBytes != null && picFromBytes.isNotEmpty) {
            await _applyCoverToAudio(np, picFromBytes);
            coverSet = true;
            LOGGER.i('[CloudAudioPlayer] cover extracted from Range bytes');
          }
        } catch (e) {
          LOGGER.w('[CloudAudioPlayer] extract cover from bytes failed: $e');
        }

        // 如果从 bytes 提取封面失败，尝试从缓存文件获取
        if (!coverSet) {
          await _fetchCoverFromCacheFile(np, webdavPath);
        }

        playbackService.refreshNowPlaying();
        AudioLibrary.instance.notifyUpdated();
        try {
          ThemeProvider.instance.applyThemeFromAudio(np);
        } catch (_) {}

        _updateLibraryAudioMetadata(np);
        _writeBackToIndex(np);
      }

      return true;
    } catch (e) {
      LOGGER.w('[CloudAudioPlayer] Range metadata failed, will fallback: $e');
      return false;
    }
  }

  /// 回退方案：等待缓存完成后从完整文件读取元数据。
  static Future<void> _updateMetadataViaFullDownload(
    webdav.WebDavService service,
    webdav.WebDavFile file,
  ) async {
    final webdavPath = file.path;

    String? localFilePath;

    final cachedPath = CloudCacheManager.instance.getCachedFilePath(webdavPath);
    if (cachedPath != null) {
      localFilePath = cachedPath;
      LOGGER.i('[CloudAudioPlayer] metadata from cache: $cachedPath');
    } else {
      for (int i = 0; i < 30; i++) {
        await Future.delayed(const Duration(seconds: 2));
        final cached = CloudCacheManager.instance.getCachedFilePath(webdavPath);
        if (cached != null) {
          localFilePath = cached;
          LOGGER.i(
              '[CloudAudioPlayer] metadata from cache after ${i + 1}x2s: $cached');
          break;
        }
      }
    }

    final metaDir = Directory(path.join(
      Directory.systemTemp.path,
      'coriander_meta_${DateTime.now().millisecondsSinceEpoch}',
    ));
    await metaDir.create(recursive: true);

    if (localFilePath != null) {
      final originalName = webdavPath.split('/').last;
      final tempCopyPath = path.join(metaDir.path, originalName);
      await File(localFilePath).copy(tempCopyPath);
      localFilePath = tempCopyPath;
    } else {
      LOGGER.w(
          '[CloudAudioPlayer] cache not ready, downloading file for metadata: $webdavPath');
      final originalName = webdavPath.split('/').last;
      final tempFilePath = path.join(metaDir.path, originalName);
      final bytes = await service.downloadFile(webdavPath);
      await File(tempFilePath).writeAsBytes(bytes);
      localFilePath = tempFilePath;
    }

    final localFile = File(localFilePath);
    if (!await localFile.exists()) {
      LOGGER.w(
          '[CloudAudioPlayer] local file not found for metadata: $localFilePath');
      await metaDir.delete(recursive: true);
      return;
    }

    final metaIndexDir = Directory(path.join(
      Directory.systemTemp.path,
      'coriander_metaidx_${DateTime.now().millisecondsSinceEpoch}',
    ));
    await metaIndexDir.create(recursive: true);

    await buildIndexFromFoldersRecursively(
      folders: [metaDir.path],
      indexPath: metaIndexDir.path,
    ).drain();

    final indexFile = File(path.join(metaIndexDir.path, 'index.json'));
    if (await indexFile.exists()) {
      final indexStr = await indexFile.readAsString();
      final Map indexJson = json.decode(indexStr);
      final List foldersJson = indexJson["folders"];
      if (foldersJson.isNotEmpty) {
        final List audiosJson = foldersJson[0]["audios"];
        if (audiosJson.isNotEmpty) {
          final updatedAudio = Audio.fromMap(audiosJson[0]);
          final playbackService = PlayService.instance.playbackService;
          if (playbackService.nowPlaying?.path == webdavPath) {
            final np = playbackService.nowPlaying!;
            np.title = updatedAudio.title;
            np.artist = updatedAudio.artist;
            np.splitedArtists = updatedAudio.splitedArtists;
            np.album = updatedAudio.album;
            np.track = updatedAudio.track;
            np.duration = updatedAudio.duration;
            np.bitrate = updatedAudio.bitrate;
            np.sampleRate = updatedAudio.sampleRate;
            np.genre = updatedAudio.genre;
            np.year = updatedAudio.year;
            np.date = updatedAudio.date;
            LOGGER.i(
                '[CloudAudioPlayer] metadata updated: title=${updatedAudio.title}, artist=${updatedAudio.artist}, album=${updatedAudio.album}, duration=${updatedAudio.duration}');

            try {
              final pic = await getPictureFromPath(
                path: updatedAudio.path,
                width: 400,
                height: 400,
              );
              LOGGER.i(
                  '[CloudAudioPlayer] getPictureFromPath result: ${pic != null ? "${pic.length} bytes" : "null"}, path=${updatedAudio.path}');
              if (pic != null && pic.isNotEmpty) {
                await _applyCoverToAudio(np, pic);
                LOGGER.i(
                    '[CloudAudioPlayer] cover set on nowPlaying, _cover=${np.coverImage != null}');
              }
            } catch (_) {}

            playbackService.refreshNowPlaying();
            AudioLibrary.instance.notifyUpdated();
            try {
              ThemeProvider.instance.applyThemeFromAudio(np);
            } catch (_) {}

            _updateLibraryAudioMetadata(np);
            _writeBackToIndex(np);
          }
        }
      }
    }

    await metaDir.delete(recursive: true);
    await metaIndexDir.delete(recursive: true);
  }

  /// 把读到的标签写回网盘索引，搜索页下次直接显示真实标题/艺术家/专辑/时长。
  static void _writeBackToIndex(Audio audio) {
    try {
      final cid = audio.connectionId;
      if (cid == null) return;
      CloudIndexStore.instance.updateAudioTags(
        cid,
        audio.path,
        title: audio.title,
        artist: audio.artist,
        album: audio.album,
        durationMs: audio.duration * 1000,
      );
    } catch (_) {}
  }

  /// 播放中的云音频若缺标签（来自搜索索引、还没扫到音乐库），按需读一次。
  ///
  /// 同步索引时故意不读标签（一万多首每首两次 Range 请求太重），所以索引命中
  /// 的歌只有文件名：时长 0、艺术家/专辑靠文件名猜。这里在它真正被播放时才花
  /// 一次 Range（头尾约 192KB）读标签，读到后回填 nowPlaying、写进音乐库
  /// （艺术家/专辑页才能打开）、再写回索引（下次搜索直接显示）。
  static Future<void> ensureMetadataForPlayingAudio(Audio audio) async {
    try {
      if (!audio.isCloudAudio) return;
      if (audio.artist.isNotEmpty && audio.duration > 0) return;
      final service = await _findServiceForPath(audio.path);
      if (service == null) {
        LOGGER.w(
            '[CloudAudioPlayer] ensureMetadata: no service for ${audio.path}');
        return;
      }
      final file = webdav.WebDavFile(
        path: audio.path,
        name: audio.path.split('/').last,
        isDirectory: false,
        size: audio.fileSize ?? 0,
        lastModified: DateTime.now(),
      );
      await _updateMetadataAsync(service, file);
    } catch (e) {
      LOGGER.w('[CloudAudioPlayer] ensureMetadata failed: $e');
    }
  }

  static void _updateLibraryAudioMetadata(Audio updatedAudio) {
    try {
      final library = AudioLibrary.instance;
      final existing = library.audioCollection
          .where((a) => a.path == updatedAudio.path)
          .toList();
      if (existing.isEmpty) {
        // 搜索索引命中、未入库的歌：读到标签后入库，艺术家/专辑页才有数据可展示
        if (updatedAudio.isCloudAudio &&
            (updatedAudio.artist.isNotEmpty || updatedAudio.duration > 0)) {
          library.addCloudAudios([updatedAudio]).then((_) {
            PlayService.instance.playbackService.refreshNowPlaying();
          });
        }
      }
      for (final audio in existing) {
        audio.title = updatedAudio.title;
        audio.artist = updatedAudio.artist;
        audio.splitedArtists = updatedAudio.splitedArtists;
        audio.album = updatedAudio.album;
        audio.track = updatedAudio.track;
        audio.duration = updatedAudio.duration;
        audio.bitrate = updatedAudio.bitrate;
        audio.sampleRate = updatedAudio.sampleRate;
        audio.genre = updatedAudio.genre;
        audio.year = updatedAudio.year;
        audio.date = updatedAudio.date;
        if (updatedAudio.coverImage != null) {
          audio.setCover(updatedAudio.coverImage!);
        }
      }
      if (existing.isNotEmpty) {
        library.rebuildCollections();
        library.saveCloudAudios();
        library.notifyUpdated();
        PlayService.instance.playbackService.refreshNowPlaying();
      }
    } catch (e) {
      LOGGER.e('[CloudAudioPlayer] 更新音乐库元数据失败: $e');
    }
  }

  /// 通过 HTTP Range 请求快速获取云音频元数据并创建 Audio 对象（仅下载头尾约 192KB）。
  /// 失败时回退到文件名解析。
  static Future<Audio> _createAudioViaRange(
    webdav.WebDavService service,
    webdav.WebDavFile file, {
    String? connectionId,
  }) async {
    final webdavPath = file.path;
    final parsed = parseFileName(file.name);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final knownFileSize = file.size > 0 ? file.size : null;
    LOGGER.i(
        '[DEBUG] _createAudioViaRange: path=$webdavPath, fileName=${file.name}, file.size=${file.size}, knownFileSize=$knownFileSize');

    final fallbackAudio = Audio(
      parsed.title,
      parsed.artist,
      '',
      '', // genre
      null, // year
      '', // date
      0,
      0,
      null,
      null,
      webdavPath,
      now,
      now,
      'Cloud',
      connectionId: connectionId,
      fileSize: knownFileSize,
    );

    try {
      final fileSize = knownFileSize ?? await service.getFileSize(webdavPath);
      LOGGER.i(
          '[DEBUG] _createAudioViaRange: fileSize=$fileSize (from ${knownFileSize != null ? "PROPFIND" : "HEAD"})');
      if (fileSize == null || fileSize < 128) {
        LOGGER.w(
            '[CloudAudioPlayer] cannot get file size for Range request: $webdavPath');
        return fallbackAudio;
      }

      final headSize = (64 * 1024).clamp(0, fileSize);
      final isMp4 = file.name.toLowerCase().endsWith('.m4a') ||
          file.name.toLowerCase().endsWith('.mp4');

      // M4A/MP4: moov atom 含元数据+封面，可能很大（几 MB）
      // 先下载 tail 128KB 探测 moov 位置和大小，若不完整则重新下载完整 moov
      // 其他格式: tail 128KB 足够
      final initialTailSize = isMp4
          ? (256 * 1024).clamp(0, fileSize)
          : (128 * 1024).clamp(0, fileSize);
      final initialTailStart =
          (fileSize - initialTailSize).clamp(0, fileSize - 1);
      LOGGER.i(
          '[DEBUG] _createAudioViaRange: headSize=$headSize, initialTailSize=$initialTailSize, initialTailStart=$initialTailStart, fileSize=$fileSize, isMp4=$isMp4');

      final results = await Future.wait([
        service.downloadRange(webdavPath, 0, headSize - 1),
        service.downloadRange(webdavPath, initialTailStart, fileSize - 1),
      ]);

      var headBytes = results[0];
      var tailBytes = results[1];
      LOGGER.i(
          '[DEBUG] _createAudioViaRange: headBytes=${headBytes != null ? headBytes.length : "null"}, tailBytes=${tailBytes != null ? tailBytes.length : "null"}');

      if (headBytes == null || tailBytes == null) {
        LOGGER.w('[CloudAudioPlayer] Range request failed for: $webdavPath');
        return fallbackAudio;
      }

      // M4A: 优先探测 moov 在 head 中（moov 在开头的常见情况），
      // 不在 head 才探测 tail。精准下载所需部分，避免下载完整文件。
      if (isMp4) {
        // 步骤 1: probe head，看 moov 是否在 head 中
        String? headProbeJson;
        try {
          headProbeJson = await probeMoovInHead(headBytes: headBytes!);
          LOGGER.i(
              '[DEBUG] _createAudioViaRange: probeMoovInHead result=$headProbeJson');
        } catch (e) {
          LOGGER.w('[DEBUG] _createAudioViaRange: probeMoovInHead failed: $e');
        }

        if (headProbeJson != null) {
          // moov 在 head 中
          final headProbe = json.decode(headProbeJson) as Map<String, dynamic>;
          final moovEnd = headProbe['moov_end'] as int;
          final complete = headProbe['complete'] as bool;

          if (!complete && moovEnd > headBytes!.length) {
            // moov 在 head 中但不完整，精准下载 0~moov_end 作为新 head
            // moov_end 可能接近文件末尾（小文件 moov 占大部分），需 clamp
            final downloadEnd = moovEnd.clamp(headBytes!.length, fileSize);
            LOGGER.i(
                '[DEBUG] _createAudioViaRange: moov in head but NOT complete (moov_end=$moovEnd), downloading 0~${downloadEnd - 1}');
            final newHeadBytes = await service.downloadRange(
              webdavPath,
              0,
              downloadEnd - 1,
            );
            if (newHeadBytes != null && newHeadBytes.isNotEmpty) {
              headBytes = newHeadBytes;
              LOGGER.i(
                  '[DEBUG] _createAudioViaRange: re-downloaded headBytes=${headBytes!.length} bytes (covers moov)');
            } else {
              LOGGER.w(
                  '[DEBUG] _createAudioViaRange: head re-download failed, using original head');
            }
          } else {
            LOGGER.i(
                '[DEBUG] _createAudioViaRange: moov complete in head (moov_end=$moovEnd)');
          }
        } else {
          // moov 不在 head 中，探测 tail
          LOGGER.i(
              '[DEBUG] _createAudioViaRange: moov NOT in head, probing tail');
          try {
            final tailProbeJson = await probeMoovInTail(
              tailBytes: tailBytes!,
              fileSize: fileSize,
            );
            LOGGER.i(
                '[DEBUG] _createAudioViaRange: probeMoovInTail result=$tailProbeJson');

            if (tailProbeJson != null) {
              final probe = json.decode(tailProbeJson) as Map<String, dynamic>;
              final moovAbsOffset = probe['moov_abs_offset'] as int;
              final moovSize = probe['moov_size'] as int;
              final complete = probe['complete'] as bool;

              if (!complete && moovSize > 0) {
                // moov 不完整，重新下载从 moov_abs_offset 到文件尾的所有字节
                final newTailStart = moovAbsOffset.clamp(0, fileSize - 1);
                LOGGER.i(
                    '[DEBUG] _createAudioViaRange: moov NOT complete in tail (size=$moovSize), re-downloading from $newTailStart to ${fileSize - 1}');
                final newTailBytes = await service.downloadRange(
                  webdavPath,
                  newTailStart,
                  fileSize - 1,
                );
                if (newTailBytes != null && newTailBytes.isNotEmpty) {
                  tailBytes = newTailBytes;
                  LOGGER.i(
                      '[DEBUG] _createAudioViaRange: re-downloaded tailBytes=${tailBytes!.length} bytes');
                } else {
                  LOGGER.w(
                      '[DEBUG] _createAudioViaRange: tail re-download failed, using original tail');
                }
              } else {
                LOGGER.i(
                    '[DEBUG] _createAudioViaRange: moov complete in tail (size=$moovSize)');
              }
            } else {
              LOGGER.w(
                  '[DEBUG] _createAudioViaRange: moov NOT found in tail either');
            }
          } catch (e) {
            LOGGER
                .w('[DEBUG] _createAudioViaRange: probeMoovInTail failed: $e');
          }
        }
      }

      // 此时 headBytes 和 tailBytes 已确认非空（前面已检查）
      final Uint8List finalHeadBytes = headBytes!;
      final Uint8List finalTailBytes = tailBytes!;

      LOGGER.i(
          '[DEBUG] _createAudioViaRange: calling readMetadataFromBytes(headBytes=${finalHeadBytes.length}, tailBytes=${finalTailBytes.length}, fileSize=$fileSize, fileName=${file.name})');
      var jsonStr = await readMetadataFromBytes(
        headBytes: finalHeadBytes,
        tailBytes: finalTailBytes,
        fileSize: fileSize,
        fileName: file.name,
      );

      LOGGER.i(
          '[DEBUG] _createAudioViaRange: readMetadataFromBytes result=${jsonStr != null ? jsonStr : "NULL"}');

      // M4A 最后兜底：moov 在 head 中但 moov_end 接近文件末尾时，
      // 上面下载的 head 可能已经接近完整文件大小，
      // 若仍失败且文件较小（< 10MB），下载完整文件作为最后回退
      if (jsonStr == null && isMp4 && fileSize <= 10 * 1024 * 1024) {
        LOGGER.i(
            '[DEBUG] _createAudioViaRange: M4A still failed, downloading full file ($fileSize bytes) as last resort');
        final fullBytes =
            await service.downloadRange(webdavPath, 0, fileSize - 1);
        if (fullBytes != null && fullBytes.isNotEmpty) {
          LOGGER.i(
              '[DEBUG] _createAudioViaRange: downloaded full file bytes=${fullBytes.length}');
          final retryJsonStr = await readMetadataFromBytes(
            headBytes: fullBytes,
            tailBytes: Uint8List(0),
            fileSize: fileSize,
            fileName: file.name,
          );
          LOGGER.i(
              '[DEBUG] _createAudioViaRange: retry readMetadataFromBytes result=${retryJsonStr != null ? retryJsonStr : "NULL"}');
          if (retryJsonStr != null) {
            jsonStr = retryJsonStr;
          }
        } else {
          LOGGER.w('[DEBUG] _createAudioViaRange: full file download failed');
        }
      }

      if (jsonStr == null) {
        LOGGER.w(
            '[CloudAudioPlayer] readMetadataFromBytes returned null for: $webdavPath');
        return fallbackAudio;
      }

      final Map<String, dynamic> meta = json.decode(jsonStr);
      final metaTitle = meta['title'] as String?;
      final metaArtist = meta['artist'] as String?;
      final metaAlbum = meta['album'] as String?;
      final metaTrack = meta['track'] as int?;
      final metaGenre = meta['genre'] as String?;
      final metaYear = meta['year'] as int?;
      final metaDate = meta['date'] as String?;
      final metaDuration = meta['duration'] as int?;
      LOGGER.i(
          '[DEBUG] _createAudioViaRange: genre=$metaGenre, year=$metaYear, title=$metaTitle, artist=$metaArtist, album=$metaAlbum');
      final metaBitrate = meta['bitrate'] as int?;
      final metaSampleRate = meta['sample_rate'] as int?;

      LOGGER.i(
          '[DEBUG] _createAudioViaRange: parsed meta => title=$metaTitle, artist=$metaArtist, album=$metaAlbum, track=$metaTrack, duration=$metaDuration, bitrate=$metaBitrate, sampleRate=$metaSampleRate');

      int duration = metaDuration ?? 0;
      int? bitrate = metaBitrate;
      int? sampleRate = metaSampleRate;

      // duration=0 时用 fileSize/bitrate 估算
      if (duration == 0 && bitrate != null && bitrate > 0) {
        duration = ((fileSize * 8) / (bitrate * 1000)).round();
        LOGGER.i(
            '[DEBUG] _createAudioViaRange: estimated duration from fileSize/bitrate: ${duration}s');
      }

      // bitrate=0 时用 fileSize/duration 估算（FLAC 虚拟文件无音频帧，lofty 返回 bitrate=0）
      if ((bitrate == null || bitrate == 0) && duration > 0) {
        bitrate = ((fileSize * 8) / (duration * 1000)).round();
        LOGGER.i(
            '[DEBUG] _createAudioViaRange: estimated bitrate from fileSize/duration: ${bitrate}kbps');
      }

      LOGGER.i(
          '[DEBUG] _createAudioViaRange: final Audio => duration=$duration, bitrate=$bitrate, sampleRate=$sampleRate, fileSize=$fileSize');

      return Audio(
        (metaTitle != null && metaTitle.isNotEmpty) ? metaTitle : parsed.title,
        (metaArtist != null && metaArtist.isNotEmpty)
            ? metaArtist
            : parsed.artist,
        (metaAlbum != null && metaAlbum.isNotEmpty) ? metaAlbum : '',
        (metaGenre != null && metaGenre.isNotEmpty) ? metaGenre : '', // genre
        metaYear, // year
        metaDate ?? '', // date
        metaTrack ?? 0,
        duration,
        bitrate,
        sampleRate,
        webdavPath,
        now,
        now,
        'Cloud',
        connectionId: connectionId,
        fileSize: fileSize,
      );
    } catch (e, stackTrace) {
      LOGGER
          .w('[DEBUG] _createAudioViaRange: exception caught: $e\n$stackTrace');
      return fallbackAudio;
    }
  }

  static Future<Audio> _createAudioWithMetadata(File downloadedFile) async {
    try {
      final metaIndexDir = Directory(path.join(
        Directory.systemTemp.path,
        'coriander_meta_${DateTime.now().millisecondsSinceEpoch}',
      ));
      await metaIndexDir.create(recursive: true);

      await buildIndexFromFoldersRecursively(
        folders: [downloadedFile.parent.path],
        indexPath: metaIndexDir.path,
      ).drain();

      final indexFile = File(path.join(metaIndexDir.path, 'index.json'));
      if (await indexFile.exists()) {
        final indexStr = await indexFile.readAsString();
        final Map indexJson = json.decode(indexStr);
        final List foldersJson = indexJson["folders"];
        if (foldersJson.isNotEmpty) {
          final List audiosJson = foldersJson[0]["audios"];
          if (audiosJson.isNotEmpty) {
            final audio = Audio.fromMap(audiosJson[0]);
            await metaIndexDir.delete(recursive: true);
            return audio;
          }
        }
      }
      await metaIndexDir.delete(recursive: true);
    } catch (e) {
      LOGGER.e('[CloudAudioPlayer] 读取云音频元数据失败: $e');
    }

    final parsed = parseFileName(path.basename(downloadedFile.path));
    return Audio(
      parsed.title,
      parsed.artist,
      '',
      '', // genre
      null, // year
      '', // date
      0,
      0,
      null,
      null,
      downloadedFile.path,
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'Cloud',
    );
  }

  static Future<File> _downloadToTempDir(
    webdav.WebDavService service,
    String filePath,
    String fileName,
  ) async {
    final cloudDir = Directory(path.join(
      Directory.systemTemp.path,
      'coriander_cloud_${DateTime.now().millisecondsSinceEpoch}',
    ));
    await cloudDir.create(recursive: true);

    final tempFilePath =
        path.join(cloudDir.path, fileName.replaceAll('/', '_'));
    final bytes = await service.downloadFile(filePath);
    final downloadedFile = File(tempFilePath);
    await downloadedFile.writeAsBytes(bytes);

    if (!await downloadedFile.exists()) {
      throw Exception('文件下载失败');
    }

    return downloadedFile;
  }

  static Future<void> playCloudFile({
    required webdav.WebDavService service,
    required String filePath,
    required String fileName,
    required List<webdav.WebDavFile> folderFiles,
    String? connectionId,
    void Function()? onPlayStarted,
  }) async {
    try {
      LOGGER.i(
          '[CloudAudioPlayer] playCloudFile: filePath=$filePath, folderFiles=${folderFiles.length}, _supportsStreaming=$_supportsStreaming');

      final audioFiles = folderFiles.where((f) => f.isAudioFile).toList();
      if (audioFiles.isEmpty) {
        LOGGER.w('[CloudAudioPlayer] no audio files in folder');
        return;
      }

      final startIndex = audioFiles.indexWhere((f) => f.path == filePath);
      final playIndex = startIndex >= 0 ? startIndex : 0;

      if (_supportsStreaming) {
        final playbackService = PlayService.instance.playbackService;
        final audioList = <Audio>[];
        int adjustedPlayIndex = -1;

        for (int i = 0; i < audioFiles.length; i++) {
          final audio = _createStreamingAudio(audioFiles[i], service,
              connectionId: connectionId);
          if (i == playIndex) {
            adjustedPlayIndex = audioList.length;
            audioList.add(audio);
          } else if (!playbackService.isInPlaylist(audio.path)) {
            audioList.add(audio);
          }
        }

        if (adjustedPlayIndex < 0) adjustedPlayIndex = 0;

        PlayService.instance.playbackService.play(
          adjustedPlayIndex,
          audioList,
        );
        LOGGER.i(
            '[CloudAudioPlayer] play() called with ${audioList.length} cloud audios (skipped duplicates), starting at index $adjustedPlayIndex');

        _updateMetadataAsync(service, audioFiles[playIndex]);
      } else {
        final firstFile = audioFiles[playIndex];
        final downloadedFile =
            await _downloadToTempDir(service, firstFile.path, firstFile.name);
        final firstAudio = await _createAudioWithMetadata(downloadedFile);
        LOGGER.i(
            '[CloudAudioPlayer] Downloaded first audio: title=${firstAudio.title}');

        PlayService.instance.playbackService.play(0, [firstAudio]);

        Future.delayed(const Duration(minutes: 5), () {
          downloadedFile.parent
              .delete(recursive: true)
              .catchError((_) => downloadedFile.parent);
        });

        for (int i = 0; i < audioFiles.length; i++) {
          if (i == playIndex) continue;
          try {
            final dlFile = await _downloadToTempDir(
                service, audioFiles[i].path, audioFiles[i].name);
            final audio = await _createAudioWithMetadata(dlFile);
            PlayService.instance.playbackService.addToNext(audio);

            Future.delayed(const Duration(minutes: 30), () {
              dlFile.parent
                  .delete(recursive: true)
                  .catchError((_) => dlFile.parent);
            });
          } catch (e) {
            LOGGER.e('[CloudAudioPlayer] 添加文件失败: ${audioFiles[i].path} - $e');
          }
        }
      }

      onPlayStarted?.call();
    } catch (e) {
      LOGGER.e('[CloudAudioPlayer] 播放云文件失败: $e');
      rethrow;
    }
  }

  static Future<void> addCloudFolderToPlaylist({
    required webdav.WebDavService service,
    required String folderPath,
    String? connectionId,
    void Function(int addedCount)? onProgress,
  }) async {
    try {
      final audioFiles = await service.scanAudioFiles(folderPath);

      int addedCount = 0;
      for (final file in audioFiles) {
        try {
          if (_supportsStreaming) {
            final audio = _createStreamingAudio(file, service,
                connectionId: connectionId);
            PlayService.instance.playbackService.addToNext(audio);
          } else {
            final downloadedFile =
                await _downloadToTempDir(service, file.path, file.name);
            final audio = await _createAudioWithMetadata(downloadedFile);
            PlayService.instance.playbackService.addToNext(audio);

            Future.delayed(const Duration(minutes: 30), () {
              downloadedFile.parent
                  .delete(recursive: true)
                  .catchError((_) => downloadedFile.parent);
            });
          }
          addedCount++;
          onProgress?.call(addedCount);
        } catch (e) {
          LOGGER.e('[CloudAudioPlayer] 添加文件失败: ${file.path} - $e');
          continue;
        }
      }

      onProgress?.call(addedCount);
    } catch (e) {
      LOGGER.e('[CloudAudioPlayer] 添加云文件夹到播放列表失败: $e');
      rethrow;
    }
  }

  static Future<void> addCloudFilesToPlaylist({
    required webdav.WebDavService service,
    required List<webdav.WebDavFile> files,
    String? connectionId,
    void Function(int addedCount)? onProgress,
  }) async {
    int addedCount = 0;

    for (final file in files) {
      try {
        if (!file.isAudioFile) continue;

        if (_supportsStreaming) {
          final audio =
              _createStreamingAudio(file, service, connectionId: connectionId);
          PlayService.instance.playbackService.addToNext(audio);
        } else {
          final downloadedFile =
              await _downloadToTempDir(service, file.path, file.name);
          final audio = await _createAudioWithMetadata(downloadedFile);
          PlayService.instance.playbackService.addToNext(audio);

          Future.delayed(const Duration(minutes: 30), () {
            downloadedFile.parent
                .delete(recursive: true)
                .catchError((_) => downloadedFile.parent);
          });
        }
        addedCount++;
        onProgress?.call(addedCount);
      } catch (e) {
        LOGGER.e('[CloudAudioPlayer] 添加文件失败: ${file.path} - $e');
        continue;
      }
    }

    onProgress?.call(addedCount);
  }

  static Future<void> addCloudFolderToLibrary({
    required webdav.WebDavService service,
    required String folderPath,
    String? connectionId,
    void Function(int addedCount)? onProgress,
    void Function(String status)? onStatus,
  }) async {
    try {
      onStatus?.call('正在扫描音频文件...');

      final audioFiles = await service.scanAudioFiles(folderPath);
      onStatus?.call('找到 ${audioFiles.length} 个音频文件，正在读取元数据...');

      final library = AudioLibrary.instance;
      final cloudAudios = <Audio>[];
      final needUpdateAudios = <Audio>[]; // 已存在但缺少 genre/year 的音频

      for (int i = 0; i < audioFiles.length; i++) {
        final file = audioFiles[i];
        try {
          final existing = library.audioCollection
              .where((a) => a.path == file.path)
              .firstOrNull;

          if (existing != null) {
            // 已存在：检查是否缺少 genre/year，如果是则重新读取元数据
            if (existing.genre.isEmpty && existing.year == null) {
              needUpdateAudios.add(existing);
              registerPath(file.path, service);
              onStatus?.call(
                  '正在更新元数据 (${i + 1}/${audioFiles.length}): ${file.name}');
              try {
                final updatedAudio = await _createAudioViaRange(service, file,
                    connectionId: connectionId);
                // 更新已有音频的元数据
                existing.title = updatedAudio.title;
                existing.artist = updatedAudio.artist;
                existing.splitedArtists = updatedAudio.splitedArtists;
                existing.album = updatedAudio.album;
                existing.genre = updatedAudio.genre;
                existing.year = updatedAudio.year;
                existing.date = updatedAudio.date;
                existing.track = updatedAudio.track;
                existing.duration = updatedAudio.duration;
                existing.bitrate = updatedAudio.bitrate;
                existing.sampleRate = updatedAudio.sampleRate;
                if (updatedAudio.coverImage != null) {
                  existing.setCover(updatedAudio.coverImage!);
                }
                LOGGER.i(
                    '[DEBUG] addCloudFolderToLibrary: 更新已有音频元数据 genre=${existing.genre}, year=${existing.year}, path=${existing.path}');
              } catch (e) {
                LOGGER.w('[CloudAudioPlayer] 更新已有音频元数据失败: ${file.path} - $e');
              }
            }
            continue;
          }

          registerPath(file.path, service);
          onStatus?.call('正在处理 (${i + 1}/${audioFiles.length}): ${file.name}');

          final audio = await _createAudioViaRange(service, file,
              connectionId: connectionId);

          cloudAudios.add(audio);
          onProgress?.call(cloudAudios.length);
        } catch (e) {
          LOGGER.e('[CloudAudioPlayer] 处理文件失败: ${file.path} - $e');
          final parsed = parseFileName(file.name);
          final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          cloudAudios.add(Audio(
            parsed.title,
            parsed.artist,
            '',
            '', // genre
            null, // year
            '', // date
            0,
            0,
            null,
            null,
            file.path,
            now,
            now,
            'Cloud',
            connectionId: connectionId,
            fileSize: file.size > 0 ? file.size : null,
          ));
          onProgress?.call(cloudAudios.length);
        }
      }

      if (cloudAudios.isNotEmpty || needUpdateAudios.isNotEmpty) {
        if (cloudAudios.isNotEmpty) {
          await library.addCloudAudios(cloudAudios);
        }
        library.rebuildCollections();
        await library.saveCloudAudios();
        library.notifyUpdated();
        final addedMsg =
            cloudAudios.isNotEmpty ? '已添加 ${cloudAudios.length} 首音频' : '';
        final updatedMsg = needUpdateAudios.isNotEmpty
            ? '已更新 ${needUpdateAudios.length} 首音频的元数据'
            : '';
        onStatus?.call(
            '完成！$addedMsg${addedMsg.isNotEmpty && updatedMsg.isNotEmpty ? '，' : ''}$updatedMsg');
      } else {
        onStatus?.call('未找到新的音频文件');
      }
    } catch (e) {
      LOGGER.e('[CloudAudioPlayer] 扫描云文件夹到库失败: $e');
      onStatus?.call('扫描失败: $e');
      rethrow;
    }
  }

  /// 后台更新指定音频的元数据（封面等），不阻塞主线程
  static Future<void> updateAudioMetadataInBackground({
    required List<Audio> audios,
    void Function(int completed, int total)? onProgress,
    void Function()? onComplete,
  }) async {
    if (audios.isEmpty) return;

    LOGGER.i(
        '[CloudAudioPlayer] Starting background metadata update for ${audios.length} audios');

    final total = audios.length;
    for (int i = 0; i < total; i++) {
      final audio = audios[i];
      try {
        // 触发封面加载（这会缓存封面）
        await audio.cover;
        onProgress?.call(i + 1, total);

        // 每处理 5 首歌曲刷新一次 UI
        if ((i + 1) % 5 == 0 || i == total - 1) {
          AudioLibrary.instance.notifyUpdated();
        }
      } catch (e) {
        LOGGER.e(
            '[CloudAudioPlayer] Failed to update metadata for ${audio.title}: $e');
      }
    }

    LOGGER.i('[CloudAudioPlayer] Background metadata update completed');
    onComplete?.call();
  }

  /// 将指定的云音频文件添加到音乐库（非递归扫描文件夹）。
  static Future<void> addCloudFilesToLibrary({
    required webdav.WebDavService service,
    required List<webdav.WebDavFile> files,
    String? connectionId,
    void Function(int addedCount)? onProgress,
    void Function(String status)? onStatus,
  }) async {
    try {
      final audioFiles = files.where((f) => f.isAudioFile).toList();
      if (audioFiles.isEmpty) {
        onStatus?.call('未找到音频文件');
        return;
      }

      onStatus?.call('正在处理 ${audioFiles.length} 个音频文件...');

      final library = AudioLibrary.instance;
      final cloudAudios = <Audio>[];
      final needUpdateAudios = <Audio>[];

      for (int i = 0; i < audioFiles.length; i++) {
        final file = audioFiles[i];
        try {
          final existing = library.audioCollection
              .where((a) => a.path == file.path)
              .firstOrNull;

          if (existing != null) {
            // 已存在：检查是否缺少 genre/year，如果是则重新读取元数据
            if (existing.genre.isEmpty && existing.year == null) {
              needUpdateAudios.add(existing);
              registerPath(file.path, service);
              onStatus?.call(
                  '正在更新元数据 (${i + 1}/${audioFiles.length}): ${file.name}');
              try {
                final updatedAudio = await _createAudioViaRange(service, file,
                    connectionId: connectionId);
                existing.title = updatedAudio.title;
                existing.artist = updatedAudio.artist;
                existing.splitedArtists = updatedAudio.splitedArtists;
                existing.album = updatedAudio.album;
                existing.genre = updatedAudio.genre;
                existing.year = updatedAudio.year;
                existing.date = updatedAudio.date;
                existing.track = updatedAudio.track;
                existing.duration = updatedAudio.duration;
                existing.bitrate = updatedAudio.bitrate;
                existing.sampleRate = updatedAudio.sampleRate;
                if (updatedAudio.coverImage != null) {
                  existing.setCover(updatedAudio.coverImage!);
                }
                LOGGER.i(
                    '[DEBUG] addCloudFilesToLibrary: 更新已有音频元数据 genre=${existing.genre}, year=${existing.year}');
              } catch (e) {
                LOGGER.w('[CloudAudioPlayer] 更新已有音频元数据失败: ${file.path} - $e');
              }
            }
            continue;
          }

          registerPath(file.path, service);
          onStatus?.call('正在处理 (${i + 1}/${audioFiles.length}): ${file.name}');

          final audio = await _createAudioViaRange(service, file,
              connectionId: connectionId);

          cloudAudios.add(audio);
          onProgress?.call(cloudAudios.length);
        } catch (e) {
          LOGGER.e('[CloudAudioPlayer] 处理文件失败: ${file.path} - $e');
          final parsed = parseFileName(file.name);
          final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          cloudAudios.add(Audio(
            parsed.title,
            parsed.artist,
            '',
            '', // genre
            null, // year
            '', // date
            0,
            0,
            null,
            null,
            file.path,
            now,
            now,
            'Cloud',
            connectionId: connectionId,
            fileSize: file.size > 0 ? file.size : null,
          ));
          onProgress?.call(cloudAudios.length);
        }
      }

      if (cloudAudios.isNotEmpty || needUpdateAudios.isNotEmpty) {
        if (cloudAudios.isNotEmpty) {
          await library.addCloudAudios(cloudAudios);
        }
        library.rebuildCollections();
        await library.saveCloudAudios();
        library.notifyUpdated();
        final addedMsg =
            cloudAudios.isNotEmpty ? '已添加 ${cloudAudios.length} 首音频' : '';
        final updatedMsg = needUpdateAudios.isNotEmpty
            ? '已更新 ${needUpdateAudios.length} 首音频的元数据'
            : '';
        onStatus?.call(
            '完成！$addedMsg${addedMsg.isNotEmpty && updatedMsg.isNotEmpty ? '，' : ''}$updatedMsg');
      } else {
        onStatus?.call('所有文件已在音乐库中');
      }
    } catch (e) {
      LOGGER.e('[CloudAudioPlayer] 添加音频文件到库失败: $e');
      onStatus?.call('添加失败: $e');
      rethrow;
    }
  }
}
