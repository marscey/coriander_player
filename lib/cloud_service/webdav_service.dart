import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:coriander_player/cloud_service/webdav_path.dart';
import 'package:coriander_player/utils.dart';

class WebDavFile {
  final String path;
  final String name;
  final bool isDirectory;
  final int size;
  final DateTime lastModified;
  final String? contentType;

  /// 服务端返回的 ETag（可能为空）；索引同步用它做文件变化检测
  final String? etag;

  const WebDavFile({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.size,
    required this.lastModified,
    this.contentType,
    this.etag,
  });

  bool get isAudioFile {
    final audioExtensions = {
      '.mp3',
      '.flac',
      '.wav',
      '.aac',
      '.m4a',
      '.ogg',
      '.opus',
      '.ape',
      '.wma'
    };
    final ext = p.extension(name).toLowerCase();
    return !isDirectory && audioExtensions.contains(ext);
  }
}

class WebDavService {
  final String serverUrl;
  final String username;
  final String password;

  const WebDavService({
    required this.serverUrl,
    required this.username,
    required this.password,
  });

  String get serverUrlPathPrefix {
    final uri = Uri.parse(serverUrl);
    return uri.path.replaceAll(RegExp(r'/+$'), '');
  }

  String get _authHeader {
    final credentials = base64.encode(utf8.encode('$username:$password'));
    return 'Basic $credentials';
  }

  /// 测试连接。
  ///
  /// 优先使用 `PROPFIND Depth: 0`（WebDAV 标准探测），因为不少服务端对根路径的
  /// HEAD 直接返回 403（例如带角色/权限链的聚合网盘），HEAD 会被误判成"连不上"。
  Future<bool> testConnection() async {
    try {
      LOGGER.d('[WebDAV] 测试连接: $serverUrl');
      final response = await _propfind(Uri.parse(serverUrl), depth: '0');
      LOGGER.d('[WebDAV] 连接状态: ${response.statusCode}');
      if (response.statusCode == 207 || response.statusCode == 200) {
        return true;
      }
      // 退化：有些实现不支持 Depth: 0，用 HEAD 兜底
      final head = await http.head(
        Uri.parse(serverUrl),
        headers: {'Authorization': _authHeader},
      );
      return head.statusCode == 200 || head.statusCode == 204;
    } catch (e) {
      LOGGER.e('[WebDAV] 连接测试失败: $e');
      return false;
    }
  }

  /// 统一的 PROPFIND 请求
  Future<http.Response> _propfind(Uri url, {required String depth}) async {
    final request = http.Request('PROPFIND', url);
    request.headers.addAll({
      'Authorization': _authHeader,
      'Depth': depth,
      'Content-Type': 'application/xml; charset=utf-8',
    });
    request.body = '''<?xml version="1.0" encoding="utf-8"?>
<propfind xmlns="DAV:">
  <prop>
    <displayname/>
    <getcontentlength/>
    <getcontenttype/>
    <getlastmodified/>
    <getetag/>
    <resourcetype/>
  </prop>
</propfind>''';
    return http.Response.fromStream(await request.send());
  }

  Future<List<WebDavFile>> listFiles(String directoryPath) async {
    try {
      final url = WebDavPath.join(serverUrl, directoryPath);

      LOGGER.d('[WebDAV] 列出文件: $url');
      final response = await _propfind(url, depth: '1');

      LOGGER.d('[WebDAV] 响应状态: ${response.statusCode}');

      if (response.statusCode != 207) {
        LOGGER.e('[WebDAV] 列出文件失败: ${response.statusCode}');
        throw Exception('Failed to list files: ${response.statusCode}');
      }

      final files = _parseWebDavResponse(
        response.body,
        directoryPath,
        requestUri: url,
      );
      LOGGER.d('[WebDAV] 解析到 ${files.length} 个文件/目录');

      return files;
    } catch (e) {
      LOGGER.e('[WebDAV] 列出文件错误: $e');
      throw Exception('Failed to connect to WebDAV: $e');
    }
  }

  List<WebDavFile> _parseWebDavResponse(
    String xmlResponse,
    String basePath, {
    required Uri requestUri,
  }) {
    final files = <WebDavFile>[];
    final rootPath = WebDavPath.rootPathOf(serverUrl);
    final requestPath = WebDavPath.normalize(requestUri.path);
    final normalizedBase = WebDavPath.normalize(basePath);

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
    final collectionRegex = RegExp(
      r'<[Dd]:collection',
      caseSensitive: false,
    );
    final etagRegex = RegExp(
      r'<[Dd]:getetag[^>]*>(.*?)</[Dd]:getetag>',
      caseSensitive: false,
      dotAll: true,
    );

    var logged = 0;

    for (final responseMatch in responseRegex.allMatches(xmlResponse)) {
      final content = responseMatch.group(1) ?? '';
      final hrefMatch = hrefRegex.firstMatch(content);
      if (hrefMatch == null) continue;

      final rawHref = hrefMatch.group(1) ?? '';
      final isCollection = collectionRegex.hasMatch(content);

      // 统一走路径工具：处理绝对 URL / percent 编码 / 配置根为子目录等情况
      final relative = WebDavPath.relativeOf(
        href: rawHref,
        requestPath: requestPath,
        rootPath: rootPath,
      );

      // 过滤「自身条目」（含服务端把路径拼成 A/B/A/B 的畸形返回）
      if (WebDavPath.isSelf(
        relative: relative,
        requestPath: normalizedBase,
        rootPath: rootPath,
      )) {
        continue;
      }
      if (relative.isEmpty) continue;

      var name = displayNameRegex.firstMatch(content)?.group(1) ?? '';
      name = WebDavPath.decodeHref(name);
      if (name.isEmpty || name.startsWith('.')) {
        name = WebDavPath.nameOf(relative, isDirectory: isCollection);
      }
      if (name.isEmpty || name.startsWith('.')) continue;

      if (logged < 3) {
        LOGGER.d(
            '[WebDAV] href=$rawHref → path=$relative (collection=$isCollection)');
        logged++;
      }

      final sizeStr = contentLengthRegex.firstMatch(content)?.group(1) ?? '0';
      final lastModifiedRaw =
          lastModifiedRegex.firstMatch(content)?.group(1) ?? '';

      DateTime modifiedDate;
      try {
        modifiedDate = lastModifiedRaw.isNotEmpty
            ? DateTime.parse(lastModifiedRaw)
            : DateTime.now();
      } catch (e) {
        modifiedDate = DateTime.now();
      }

      var etag = etagRegex.firstMatch(content)?.group(1)?.trim();
      if (etag != null && (etag.isEmpty || etag == '""')) etag = null;

      files.add(WebDavFile(
        path: relative,
        name: name,
        isDirectory: isCollection,
        size: int.tryParse(sizeStr) ?? 0,
        lastModified: modifiedDate,
        contentType: isCollection ? null : _getContentType(name),
        etag: etag,
      ));
    }

    return files;
  }

  String? _getContentType(String filename) {
    final extension = p.extension(filename).toLowerCase();
    const contentTypes = {
      '.mp3': 'audio/mpeg',
      '.flac': 'audio/flac',
      '.wav': 'audio/wav',
      '.aac': 'audio/aac',
      '.m4a': 'audio/mp4',
      '.ogg': 'audio/ogg',
      '.opus': 'audio/opus',
    };
    return contentTypes[extension];
  }

  Future<List<int>> downloadFile(String filePath) async {
    final response = await http.get(
      Uri.parse(getFileUrl(filePath)),
      headers: {'Authorization': _authHeader},
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to download file: ${response.statusCode}');
    }

    return response.bodyBytes;
  }

  /// 通过 HTTP Range 请求下载文件的指定字节范围。
  /// [start] 起始字节偏移（包含），[end] 结束字节偏移（包含）。
  /// 返回 null 表示服务器不支持 Range 请求。
  Future<Uint8List?> downloadRange(String filePath, int start, int end) async {
    try {
      final url = getFileUrl(filePath);
      final response = await http.get(
        Uri.parse(url),
        headers: {
          'Authorization': _authHeader,
          'Range': 'bytes=$start-$end',
        },
      );

      if (response.statusCode == 206) {
        return response.bodyBytes;
      } else if (response.statusCode == 200) {
        // 服务器不支持 Range，返回完整文件中截取需要的部分
        final bytes = response.bodyBytes;
        if (start < bytes.length) {
          return bytes.sublist(start, (end + 1).clamp(0, bytes.length));
        }
        return null;
      }
      LOGGER.w('[WebDAV] downloadRange failed: ${response.statusCode}');
      return null;
    } catch (e) {
      LOGGER.e('[WebDAV] downloadRange error: $e');
      return null;
    }
  }

  /// 获取文件大小（通过 HEAD 请求）。
  /// 返回 null 表示无法获取。
  /// 获取文件大小：HEAD 优先；HEAD 不被允许（如 403）时退化到 PROPFIND Depth: 0
  Future<int?> getFileSize(String filePath) async {
    try {
      final url = Uri.parse(getFileUrl(filePath));
      final head = await http.head(
        url,
        headers: {'Authorization': _authHeader},
      );
      if (head.statusCode == 200) {
        final contentLength = head.headers['content-length'];
        if (contentLength != null) return int.tryParse(contentLength);
      }
      if (head.statusCode == 403 || head.statusCode == 405) {
        LOGGER.w('[WebDAV] HEAD 不被允许(${head.statusCode})，改用 PROPFIND');
        final resp = await _propfind(url, depth: '0');
        if (resp.statusCode == 207) {
          final m = RegExp(
            r'<[Dd]:getcontentlength[^>]*>(\d+)</[Dd]:getcontentlength>',
          ).firstMatch(resp.body);
          final len = m?.group(1);
          if (len != null) return int.tryParse(len);
        }
      }
      return null;
    } catch (e) {
      LOGGER.e('[WebDAV] getFileSize error: $e');
      return null;
    }
  }

  String getFileUrl(String filePath) {
    return WebDavPath.join(serverUrl, filePath).toString();
  }

  Future<String> getStreamingUrl(String filePath) async {
    try {
      final url = getFileUrl(filePath);
      final client = HttpClient();
      client.autoUncompress = false;
      client.findProxy = HttpClient.findProxyFromEnvironment;
      final request = await client.getUrl(Uri.parse(url));
      request.followRedirects = false;
      request.headers.set('Authorization', _authHeader);
      request.headers.set('Range', 'bytes=0-0');
      final response = await request.close();
      final statusCode = response.statusCode;
      final location = response.headers.value('location');
      await response.drain<void>();
      client.close();

      if ((statusCode == 302 || statusCode == 301) &&
          location != null &&
          location.isNotEmpty) {
        LOGGER.i('[WebDAV] redirect to CDN: $location');
        return location;
      }
      LOGGER.i('[WebDAV] no redirect, status=$statusCode, using original url');
      return url;
    } catch (e) {
      LOGGER.e('[WebDAV] getStreamingUrl failed: $e');
      return getFileUrl(filePath);
    }
  }

  Future<Map<String, String>> getAuthHeadersForStreaming(
      String filePath) async {
    return {'Authorization': _authHeader};
  }

  Map<String, String> getAuthHeaders() {
    return {'Authorization': _authHeader};
  }

  Future<List<WebDavFile>> scanAudioFiles(String directoryPath) async {
    final result = <WebDavFile>[];
    await _scanAudioFilesRecursive(directoryPath, result);
    return result;
  }

  Future<void> _scanAudioFilesRecursive(
      String directoryPath, List<WebDavFile> result) async {
    final files = await listFiles(directoryPath);
    for (final file in files) {
      if (file.isAudioFile) {
        result.add(file);
      } else if (file.isDirectory) {
        try {
          await _scanAudioFilesRecursive(file.path, result);
        } catch (e) {
          LOGGER.w('[WebDAV] 递归扫描子文件夹失败: ${file.path} - $e');
        }
      }
    }
  }
}
