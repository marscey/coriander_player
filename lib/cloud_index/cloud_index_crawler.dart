/// 网盘目录爬取引擎 —— 在独立 Isolate 中运行。
///
/// 设计要点：
/// - 不依赖 Flutter / 平台通道 / 全局 LOGGER，只依赖 dart:http 与 WebDavPath，
///   保证可以安全地在后台 Isolate 里跑。
/// - 先尝试 `PROPFIND Depth: infinity` 一次拿整棵树；服务端不支持（403 等）或
///   只返回一层时，自动降级为 `Depth: 1` + 目录级并发的 DFS。
/// - 每列完一个目录就把「该目录的直接子项」整体发给主 Isolate（[SyncDirBatch]），
///   主 Isolate 据此做该目录的增量 diff 并落库。
/// - 支持 pause / resume / cancel：暂停只是不再取新目录，进行中的请求会做完。
///
/// 协议限制（见 RFC 4918 §9.1）：Depth: infinity 是 MAY，很多网关返回 403；
/// WebDAV 没有标准搜索（DASL/RFC 5323 几乎无人实现），所以只能客户端爬。
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:coriander_player/cloud_service/webdav_path.dart';
import 'package:coriander_player/cloud_index/cloud_index_models.dart';

/// Isolate 入口：用 `Isolate.spawn(crawlerEntry, request)` 启动。
void crawlerEntry(SyncRequest request) {
  final commands = ReceivePort();
  request.messages.send(SyncReady(commands.sendPort));

  final crawler = _Crawler(request);
  commands.listen((cmd) {
    if (cmd == SyncCommand.pause) crawler.paused = true;
    if (cmd == SyncCommand.resume) crawler.paused = false;
    if (cmd == SyncCommand.cancel) crawler.cancelled = true;
  });

  crawler.run().whenComplete(() {
    commands.close();
  });
}

class _Crawler {
  final SyncRequest req;
  final http.Client _client = http.Client();
  final String _authHeader;

  final Queue<String> _queue = Queue<String>();
  int _inFlight = 0;

  bool paused = false;
  bool cancelled = false;

  int dirsScanned = 0;
  int filesFound = 0;
  int audioFound = 0;
  final List<String> failedDirs = <String>[];
  String currentPath = '';

  DateTime _lastProgress = DateTime.fromMillisecondsSinceEpoch(0);
  String? _fatalError;
  bool? depthInfinityWorks;

  _Crawler(this.req)
      : _authHeader = 'Basic ${base64Encode(utf8.encode('${req.username}:${req.password}'))}';

  Future<void> run() async {
    try {
      final rootUrl = WebDavPath.join(req.serverUrl, '');
      final rootRequestPath = WebDavPath.normalize(rootUrl.path);

      // 1. 先试 Depth: infinity（已知不支持的连接跳过）
      var fullTree = false;
      if (req.tryDepthInfinity) {
        try {
          final res = await _propfind(rootUrl, depth: 'infinity',
              timeout: req.depthProbeTimeout);
          if (res.statusCode == 207) {
            final entries = _parse(res.body, '', rootRequestPath);
            // 有任何跨层级的路径，说明服务端真的把整棵树给我们了
            fullTree = entries.any((e) => e.path.contains('/'));
            depthInfinityWorks = fullTree;
            if (fullTree) {
              _applyFlatTree(entries);
            } else {
              _emitAndEnqueue('', entries);
            }
          } else {
            depthInfinityWorks = false;
            _log('Depth: infinity 不被支持 (${res.statusCode})，降级为 Depth: 1 递归');
          }
        } catch (e) {
          depthInfinityWorks = false;
          _log('Depth: infinity 失败 ($e)，降级为 Depth: 1 递归');
        }
      } else {
        _log('已知不支持 Depth: infinity，直接 Depth: 1 递归');
      }

      // 2. 降级：目录级并发 DFS
      if (!fullTree && _fatalError == null) {
        if (_queue.isEmpty && dirsScanned == 0) {
          // infinity 连一层都没拿到，手动列根目录
          await _processDir('');
        }
        final workers = List.generate(
          req.concurrency.clamp(1, 8),
          (_) => _worker(),
        );
        await Future.wait(workers);
      }
    } catch (e, st) {
      _fatalError ??= '$e\n$st';
    } finally {
      _client.close();
    }

    req.messages.send(SyncFinished(
      dirsScanned: dirsScanned,
      filesFound: filesFound,
      audioFound: audioFound,
      failedDirs: List.unmodifiable(failedDirs),
      cancelled: cancelled,
      error: _fatalError,
      depthInfinityWorks: depthInfinityWorks,
    ));
  }

  Future<void> _worker() async {
    while (true) {
      await _gate();
      if (cancelled || _fatalError != null) return;

      if (_queue.isEmpty) {
        if (_inFlight == 0) return;
        // 其他 worker 还在跑，它们可能会往队列里加目录
        await Future<void>.delayed(const Duration(milliseconds: 15));
        continue;
      }

      final dir = _queue.removeLast();
      _inFlight++;
      try {
        await _processDir(dir);
      } finally {
        _inFlight--;
      }
    }
  }

  /// 暂停时挂起；取消时直接放行让调用方退出
  Future<void> _gate() async {
    while (paused && !cancelled) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _processDir(String dir) async {
    currentPath = dir;
    final url = WebDavPath.join(req.serverUrl, dir);
    final requestPath = WebDavPath.normalize(url.path);

    http.Response? res;
    Object? lastErr;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final r = await _propfind(url, depth: '1');
        if (r.statusCode == 207) {
          res = r;
          break;
        }
        lastErr = 'HTTP ${r.statusCode}';
        if (!_retryable(r.statusCode)) break;
      } catch (e) {
        lastErr = e;
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }

    if (res == null || res.statusCode != 207) {
      final msg = 'HTTP ${res?.statusCode ?? lastErr}';
      failedDirs.add(dir);
      req.messages.send(SyncDirFailed(dir, msg));
      return;
    }

    final entries = _parse(res.body, dir, requestPath);
    _emitAndEnqueue(dir, entries);
    dirsScanned++;
    _maybeProgress(force: dirsScanned % 50 == 0);
  }

  void _emitAndEnqueue(String dir, List<IndexEntry> entries) {
    req.messages.send(SyncDirBatch(dir, entries));
    for (final e in entries) {
      if (e.isDir) {
        _queue.add(e.path);
      } else {
        filesFound++;
        if (e.isAudio) audioFound++;
      }
    }
  }

  /// Depth: infinity 拿到整棵树：按父目录分组成批，直接全部发出
  void _applyFlatTree(List<IndexEntry> entries) {
    final byParent = <String, List<IndexEntry>>{};
    for (final e in entries) {
      byParent.putIfAbsent(e.parentPath, () => []).add(e);
    }
    for (final item in byParent.entries) {
      req.messages.send(SyncDirBatch(item.key, item.value));
      dirsScanned++;
      for (final e in item.value) {
        if (!e.isDir) {
          filesFound++;
          if (e.isAudio) audioFound++;
        }
      }
    }
    _maybeProgress(force: true);
  }

  bool _retryable(int status) => status >= 500 || status == 429 || status == 408;

  Future<http.Response> _propfind(Uri url,
      {required String depth, Duration? timeout}) async {
    final t = timeout ?? req.requestTimeout;
    final request = http.Request('PROPFIND', url)
      ..headers.addAll({
        'Authorization': _authHeader,
        'Depth': depth,
        'Content-Type': 'application/xml; charset=utf-8',
        'User-Agent': 'coriander-player/index-sync',
      })
      ..body = '''<?xml version="1.0" encoding="utf-8"?>
<propfind xmlns="DAV:">
  <prop>
    <displayname/>
    <getcontentlength/>
    <getlastmodified/>
    <getetag/>
    <resourcetype/>
  </prop>
</propfind>''';
    final streamed = await _client
        .send(request)
        .timeout(t, onTimeout: () {
      throw TimeoutException('PROPFIND timeout: ${url.path}');
    });
    return http.Response.fromStream(streamed)
        .timeout(t, onTimeout: () {
      throw TimeoutException('PROPFIND body timeout: ${url.path}');
    });
  }

  /// 解析 multistatus。与 `WebDavService._parseWebDavResponse` 同一套口径，
  /// 保证索引里的 path 与文件浏览器 / 音乐库里看到的完全一致。
  List<IndexEntry> _parse(String xml, String dir, String requestPath) {
    final rootPath = WebDavPath.rootPathOf(req.serverUrl);
    final out = <IndexEntry>[];

    final responseRegex = RegExp(
      r'<[Dd]:response[^>]*>(.*?)</[Dd]:response>',
      caseSensitive: false,
      dotAll: true,
    );
    final hrefRegex = RegExp(
      r'<[Dd]:href[^>]*>(.*?)</[Dd]:href>',
      caseSensitive: false,
      dotAll: true,
    );
    final displayNameRegex = RegExp(
      r'<[Dd]:displayname[^>]*>(.*?)</[Dd]:displayname>',
      caseSensitive: false,
      dotAll: true,
    );
    final contentLengthRegex = RegExp(
      r'<[Dd]:getcontentlength[^>]*>(\d+)</[Dd]:getcontentlength>',
      caseSensitive: false,
    );
    final lastModifiedRegex = RegExp(
      r'<[Dd]:getlastmodified[^>]*>(.*?)</[Dd]:getlastmodified>',
      caseSensitive: false,
      dotAll: true,
    );
    final etagRegex = RegExp(
      r'<[Dd]:getetag[^>]*>(.*?)</[Dd]:getetag>',
      caseSensitive: false,
      dotAll: true,
    );
    final collectionRegex = RegExp(r'<[Dd]:collection', caseSensitive: false);

    for (final m in responseRegex.allMatches(xml)) {
      final content = m.group(1) ?? '';
      final hrefMatch = hrefRegex.firstMatch(content);
      if (hrefMatch == null) continue;

      final isCollection = collectionRegex.hasMatch(content);
      final relative = WebDavPath.relativeOf(
        href: hrefMatch.group(1) ?? '',
        requestPath: requestPath,
        rootPath: rootPath,
      );
      if (WebDavPath.isSelf(
        relative: relative,
        requestPath: WebDavPath.normalize(dir),
        rootPath: rootPath,
      )) {
        continue;
      }
      if (relative.isEmpty) continue;

      var name = WebDavPath.decodeHref(
        displayNameRegex.firstMatch(content)?.group(1) ?? '',
      );
      if (name.isEmpty || name.startsWith('.')) {
        name = WebDavPath.nameOf(relative, isDirectory: isCollection);
      }
      if (name.isEmpty || name.startsWith('.')) continue;

      // 只保留目录与音频，其他文件（封面图、lrc、cue…）不进索引
      if (!isCollection &&
          !IndexEntry.audioExtensions.contains(_extOf(name))) {
        continue;
      }

      final sizeStr = contentLengthRegex.firstMatch(content)?.group(1) ?? '0';
      final lm = lastModifiedRegex.firstMatch(content)?.group(1) ?? '';
      int mtimeMs = 0;
      try {
        if (lm.isNotEmpty) mtimeMs = HttpDate.parse(lm).millisecondsSinceEpoch;
      } catch (_) {
        try {
          mtimeMs = DateTime.parse(lm).millisecondsSinceEpoch;
        } catch (_) {}
      }
      var etag = etagRegex.firstMatch(content)?.group(1)?.trim();
      if (etag != null && (etag.isEmpty || etag == '""')) etag = null;

      out.add(IndexEntry(
        path: relative,
        parentPath: dir,
        name: name,
        isDir: isCollection,
        size: int.tryParse(sizeStr) ?? 0,
        mtimeMs: mtimeMs,
        etag: etag,
      ));
    }
    return out;
  }

  static String _extOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  void _maybeProgress({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastProgress).inMilliseconds < 200) return;
    _lastProgress = now;
    req.messages.send(SyncProgress(
      dirsScanned: dirsScanned,
      dirsQueued: _queue.length + _inFlight,
      filesFound: filesFound,
      audioFound: audioFound,
      currentPath: currentPath,
    ));
  }

  void _log(String msg) => stdout.writeln('[cloud-index] $msg');
}
