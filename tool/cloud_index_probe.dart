// 探针：直接跑索引导爬取 Isolate，验证 PROPFIND 解析、Depth 降级与增量批消息。
//
// 用法：
//   dart run tool/cloud_index_probe.dart --fake            # 本地假 WebDAV，不依赖外网
//   dart run tool/cloud_index_probe.dart <url> <user> <pw> # 真实服务器
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:coriander_player/cloud_index/cloud_index_crawler.dart';
import 'package:coriander_player/cloud_index/cloud_index_models.dart';

Future<void> main(List<String> args) async {
  HttpServer? fake;
  var serverUrl = args.isNotEmpty ? args[0] : '';
  var user = args.length > 1 ? args[1] : '';
  var password = args.length > 2 ? args[2] : '';
  var expectedAudio = -1;
  if (args.contains('--fake')) {
    final tree = _buildFakeTree();
    expectedAudio = tree.values
        .expand((e) => e)
        .where((e) => !e.isDir && _isAudio(e.name))
        .length;
    fake = await _serveFakeWebDav(tree);
    serverUrl = 'http://127.0.0.1:${fake.port}/dav/天翼云/F/音乐';
    user = 'u';
    password = 'p';
    print('[probe] fake server at $serverUrl, audio files = $expectedAudio');
    if (args.contains('--dump')) {
      final client = HttpClient();
      final r = await client.openUrl('PROPFIND', Uri.parse(serverUrl))
        ..headers.set('Authorization', 'Basic ${base64Encode(utf8.encode('u:p'))}')
        ..headers.set('Depth', '1');
      final resp = await r.close();
      final body = await resp.transform(utf8.decoder).join();
      print('[probe] root status=${resp.statusCode}\n$body');
      client.close(force: true);
    }
  }

  final port = ReceivePort();
  final done = Completer<SyncFinished>();
  final sw = Stopwatch()..start();
  int batches = 0;
  int entries = 0;
  int audio = 0;
  int failed = 0;
  final paths = <String>{};
  final sample = <String>[];

  final isolate = await Isolate.spawn(
    crawlerEntry,
    SyncRequest(
      connectionId: 'probe',
      serverUrl: serverUrl,
      username: user,
      password: password,
      messages: port.sendPort,
    ),
    onError: port.sendPort,
    onExit: port.sendPort,
  );

  port.listen((msg) {
    switch (msg) {
      case SyncReady():
        print('[probe] ready in ${sw.elapsedMilliseconds}ms');
      case SyncProgress():
        print('[probe] progress dirs=${msg.dirsScanned} queued=${msg.dirsQueued} '
            'files=${msg.filesFound} audio=${msg.audioFound} '
            '(${sw.elapsedMilliseconds}ms) ${msg.currentPath}');
      case SyncDirBatch():
        batches++;
        entries += msg.entries.length;
        audio += msg.entries.where((e) => e.isAudio).length;
        for (final e in msg.entries) {
          if (!paths.add(e.path)) print('[probe] DUPLICATE path: ${e.path}');
          if (e.parentPath != msg.parentPath) {
            print('[probe] BAD parent: ${e.path} → ${e.parentPath}');
          }
        }
        if (sample.length < 12) {
          for (final e in msg.entries.take(3)) {
            sample.add('${e.isDir ? 'D' : 'F'} ${e.path}  size=${e.size} etag=${e.etag}');
          }
        }
      case SyncDirFailed():
        failed++;
        print('[probe] FAILED dir=${msg.path} err=${msg.error}');
      case SyncFinished():
        done.complete(msg);
      case List():
        print('[probe] isolate error: $msg');
        done.complete(SyncFinished(
            dirsScanned: 0,
            filesFound: 0,
            audioFound: 0,
            failedDirs: const [],
            error: '$msg'));
      default:
        print('[probe] other: $msg');
    }
  });

  final result = await done.future.timeout(const Duration(minutes: 5),
      onTimeout: () {
    print('[probe] TIMEOUT');
    return SyncFinished(
        dirsScanned: 0,
        filesFound: 0,
        audioFound: 0,
        failedDirs: const [],
        error: 'timeout');
  });
  isolate.kill(priority: Isolate.immediate);

  print('[probe] ===== done in ${sw.elapsedMilliseconds}ms =====');
  print('[probe] batches=$batches entries=$entries audioEntries=$audio '
      'dirsScanned=${result.dirsScanned} files=${result.filesFound} '
      'audio=${result.audioFound} failedDirs=${result.failedDirs.length} '
      'error=${result.error}');
  print('[probe] sample:');
  for (final s in sample) {
    print('  $s');
  }
  if (expectedAudio >= 0) {
    final ok = audio == expectedAudio &&
        result.audioFound == expectedAudio &&
        result.failedDirs.isEmpty;
    print('[probe] ${ok ? "PASS" : "FAIL"}: expected audio=$expectedAudio got $audio');
    if (!ok) exitCode = 1;
  }
  port.close();
  await fake?.close(force: true);
}

// ───────────────────────── 假 WebDAV ─────────────────────────

class _Node {
  final String name;
  final bool isDir;
  final int size;
  const _Node(this.name, this.isDir, [this.size = 0]);
}

bool _isAudio(String name) =>
    IndexEntry.audioExtensions.contains(name.substring(name.lastIndexOf('.')));

/// 模拟「天翼云/F/音乐」下的 3 层目录：歌手/专辑/歌曲，夹杂封面图与 lrc。
Map<String, List<_Node>> _buildFakeTree() {
  final rnd = Random(7);
  final tree = <String, List<_Node>>{};
  final singers = ['伍佰', '周杰伦', 'Beyond', 'AKB48', '李宗盛 & 罗大佑'];
  for (final singer in singers) {
    final albums = ['精选', 'Live 2004', '1998-专辑'];
    for (final album in albums) {
      final dir = '$singer/$album';
      final files = <_Node>[];
      for (var i = 1; i <= 12; i++) {
        final ext = ['.mp3', '.flac', '.m4a'][rnd.nextInt(3)];
        files.add(_Node('$singer - ${i.toString().padLeft(2, '0')} 歌曲名$ext', false, 3000000 + rnd.nextInt(9000000)));
      }
      files.add(const _Node('cover.jpg', false, 120000));
      files.add(const _Node('01 歌曲名.lrc', false, 2048));
      tree[dir] = files;
    }
    tree[singer] = [for (final a in albums) _Node(a, true)];
  }
  tree[''] = [for (final s in singers) _Node(s, true)];
  return tree;
}

String _xmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// 列出 dir 的直接子项；dir 为 '' 表示配置根
List<_Node> _children(Map<String, List<_Node>> tree, String dir) =>
    tree[dir] ?? const [];

Future<HttpServer> _serveFakeWebDav(Map<String, List<_Node>> tree) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  const rootPath = '/dav/天翼云/F/音乐';

  server.listen((req) async {
    if (req.headers.value('authorization') !=
        'Basic ${base64Encode(utf8.encode('u:p'))}') {
      req.response.statusCode = 401;
      await req.response.close();
      return;
    }
    if (req.method != 'PROPFIND') {
      req.response.statusCode = 405;
      await req.response.close();
      return;
    }
    final depth = req.headers.value('depth') ?? '1';
    if (depth.toLowerCase() == 'infinity') {
      // 像 Alist / 多数网关一样拒绝
      req.response.statusCode = 403;
      await req.response.close();
      return;
    }
    // 请求路径（percent-decoded）→ 相对根目录
    final decoded = Uri.decodeComponent(req.uri.path);
    var rel = decoded.startsWith(rootPath) ? decoded.substring(rootPath.length) : decoded;
    rel = rel.replaceAll(RegExp(r'^/+|/+$'), '');
    if (!tree.containsKey(rel)) {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }

    final sb = StringBuffer(
        '<?xml version="1.0" encoding="utf-8"?><d:multistatus xmlns:d="DAV:">');
    // 自身条目
    final selfHref = '$rootPath${rel.isEmpty ? '' : '/$rel'}';
    sb.write('<d:response><d:href>${Uri.encodeComponent(selfHref).replaceAll('%2F', '/')}</d:href>'
        '<d:propstat><d:prop><d:displayname>${_xmlEscape(rel.split('/').last)}</d:displayname>'
        '<d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>');
    if (depth != '0') {
      for (final n in _children(tree, rel)) {
        final href = '$selfHref/${n.name}';
        sb.write('<d:response><d:href>${Uri.encodeFull(href)}</d:href><d:propstat><d:prop>'
            '<d:displayname>${_xmlEscape(n.name)}</d:displayname>');
        if (n.isDir) {
          sb.write('<d:resourcetype><d:collection/></d:resourcetype>');
        } else {
          sb.write('<d:getcontentlength>${n.size}</d:getcontentlength>'
              '<d:getlastmodified>Wed, 12 Nov 2025 08:00:00 GMT</d:getlastmodified>'
              '<d:getetag>"${n.name.hashCode.toRadixString(16)}"</d:getetag>'
              '<d:resourcetype/>');
        }
        sb.write('</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>');
      }
    }
    sb.write('</d:multistatus>');
    req.response.statusCode = 207;
    req.response.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
    req.response.write(sb.toString());
    await req.response.close();
  });
  return server;
}
