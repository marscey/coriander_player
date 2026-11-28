import 'dart:convert';

/// WebDAV 路径工具：把服务端返回的 `<D:href>` 归一化成「相对配置根」的路径。
///
/// 这里集中处理历史实现里的几类坑：
/// 1. href 可能是绝对 URL（`https://host/dav/a.mp3`）、绝对路径（`/dav/a.mp3`）或相对路径；
/// 2. 配置的根可能本身就是子目录（如 `https://host/dav/天翼云/F/音乐`），
///    href 却仍是 `/dav/天翼云/F/音乐/xxx` —— 直接拼会变成双路径；
/// 3. 服务端前缀不一定是 `/dav`（Nextcloud 是 `/remote.php/dav`），不能写死；
/// 4. href 是 percent-encoded，且 XML 里还有 `&amp;` 之类的实体。
class WebDavPath {
  const WebDavPath._();

  /// XML 实体反转义
  static String xmlUnescape(String raw) {
    return raw
        .trim()
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'");
  }

  /// 还原 percent-encoding（按 UTF-8 解码，非法序列保留原样）
  static String percentDecode(String input) {
    if (!input.contains('%')) return input;
    final bytes = <int>[];
    final buffer = StringBuffer();

    void flush() {
      if (buffer.isEmpty) return;
      bytes.addAll(utf8.encode(buffer.toString()));
      buffer.clear();
    }

    var i = 0;
    while (i < input.length) {
      final ch = input[i];
      if (ch == '%' && i + 2 < input.length) {
        final hex = input.substring(i + 1, i + 3);
        final value = int.tryParse(hex, radix: 16);
        if (value != null) {
          flush();
          bytes.add(value);
          i += 3;
          continue;
        }
      }
      buffer.write(ch);
      i++;
    }
    flush();
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// 解码 XML 实体 + percent-encoding，得到「人类可读」的路径
  static String decodeHref(String raw) => percentDecode(xmlUnescape(raw));

  /// 归一化路径：单斜杠、去掉尾部 `/`（根路径保留 `/`）
  static String normalize(String path) {
    var p = path.trim();
    if (p.isEmpty) return '';
    p = p.replaceAll(RegExp(r'/+'), '/');
    if (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  /// 把配置的 serverUrl 归一化成根路径（如 `https://h/dav/` → `/dav`）
  static String rootPathOf(String serverUrl) {
    try {
      final uri = Uri.parse(serverUrl);
      // Uri.path 是 percent-encoded 的（中文目录会变成 %E5...），
      // 必须先解码，否则和已解码的 href 永远匹配不上，配置根会被当成子目录。
      return normalize(decodeHref(uri.path));
    } catch (_) {
      return '';
    }
  }

  /// 把 href 转成相对于 [rootPath] 的路径（不含首尾斜杠）。
  ///
  /// 返回空字符串表示「就是请求目录自身」。
  static String relativeOf({
    required String href,
    required String requestPath,
    required String rootPath,
  }) {
    final raw = href.trim();
    final uri = Uri.tryParse(raw);

    // 1. 绝对 URL / 绝对路径 / 相对路径，统一成绝对路径（保留编码，稍后统一解码）
    String absRaw;
    if (uri != null && uri.hasScheme) {
      absRaw = uri.path;
    } else if (raw.startsWith('/')) {
      absRaw = raw;
    } else {
      absRaw = '${normalize(requestPath)}/$raw';
    }
    absRaw = absRaw.split('?').first.split('#').first;
    var absPath = normalize(decodeHref(absRaw));

    final root = normalize(rootPath);
    final requestRel = _relativeAgainstRoot(requestPath, root);

    // 2. 去掉配置根；配置根不匹配时兜底剥 /dav，再兜底剥「去掉 dav 的配置根」
    String rel;
    if (root.isNotEmpty && root != '/' && _isUnder(absPath, root)) {
      rel = _stripPrefix(absPath, root);
    } else if (_isUnder(absPath, '/dav')) {
      rel = _stripPrefix(absPath, '/dav');
    } else {
      final rootWithoutDav = _stripLeadingDav(root);
      if (rootWithoutDav.isNotEmpty && _isUnder(absPath, '/$rootWithoutDav')) {
        rel = _stripPrefix(absPath, '/$rootWithoutDav');
      } else {
        rel = _stripSlashes(absPath);
      }
    }
    rel = _stripSlashes(rel);

    // 3. 请求目录自身的条目
    if (requestRel.isNotEmpty && rel == requestRel) return '';

    // 4. 防御：服务端/客户端把「请求目录」又拼了一遍（请求 A/B，返回 A/B/A/B/x）
    if (requestRel.isNotEmpty) {
      final doubled = '$requestRel/$requestRel';
      if (rel == doubled) return '';
      if (rel.startsWith('$doubled/')) {
        rel = rel.substring(doubled.length + 1);
      }
    }

    rel = normalize(rel);
    return _stripSlashes(rel);
  }

  /// 拼接下载/请求 URL：用 Uri 的 pathSegments，自动处理中文与空格编码，
  /// 并对「filePath 已经带了配置根 / 重复拼接」的情况做折叠。
  static Uri join(String serverUrl, String filePath) {
    final base = Uri.parse(serverUrl);
    final baseSegs = base.pathSegments.where((s) => s.isNotEmpty).toList();
    var fileSegs = filePath
        .split('/')
        .where((s) => s.isNotEmpty)
        .map((s) => decodeHref(s))
        .toList();

    // filePath 与配置根的重叠部分折叠（配置根 /dav/A/B，filePath 为 A/B/x）
    final overlap = _overlapLength(baseSegs, fileSegs);
    if (overlap > 0) {
      fileSegs = fileSegs.sublist(overlap);
    }

    // 自身重复（A/B 出现两次）再折叠一次
    final half = fileSegs.length ~/ 2;
    if (half >= 1 &&
        _startsWithSegments(
            fileSegs.sublist(half), fileSegs.sublist(0, half))) {
      fileSegs = fileSegs.sublist(half);
    }

    return base.replace(
      pathSegments: [...baseSegs, ...fileSegs],
    );
  }

  /// baseSegs 的某个后缀是 fileSegs 前缀时，返回该后缀长度（取最长）
  static int _overlapLength(List<String> baseSegs, List<String> fileSegs) {
    for (var k = baseSegs.length; k >= 1; k--) {
      if (_startsWithSegments(
          fileSegs, baseSegs.sublist(baseSegs.length - k))) {
        return k;
      }
    }
    return 0;
  }

  /// `a/b` 是否以 `prefix` 开头
  static bool _startsWithSegments(List<String> a, List<String> prefix) {
    if (prefix.isEmpty || a.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (a[i] != prefix[i]) return false;
    }
    return true;
  }

  static String _relativeAgainstRoot(String path, String root) {
    final p = normalize(path);
    if (root.isNotEmpty && root != '/' && _isUnder(p, root)) {
      return _stripSlashes(_stripPrefix(p, root));
    }
    if (_isUnder(p, '/dav')) {
      return _stripSlashes(_stripPrefix(p, '/dav'));
    }
    return _stripSlashes(p);
  }

  static bool _isUnder(String path, String prefix) {
    if (prefix.isEmpty) return false;
    return path == prefix || path.startsWith('$prefix/');
  }

  static String _stripPrefix(String path, String prefix) {
    if (path == prefix) return '';
    return path.substring(prefix.length);
  }

  static String _stripSlashes(String path) =>
      path.replaceAll(RegExp(r'^/+'), '').replaceAll(RegExp(r'/+$'), '');

  /// 去掉开头的 `dav` 段
  static String _stripLeadingDav(String root) {
    final r = _stripSlashes(root);
    if (r == 'dav') return '';
    if (r.startsWith('dav/')) return r.substring(4);
    return r;
  }

  /// 相对路径的显示名（取最后一段）
  static String nameOf(String relativePath, {bool isDirectory = false}) {
    var p = normalize(relativePath);
    if (p.isEmpty) return '/';
    final parts = p.split('/');
    if (parts.last.isEmpty && parts.length > 1) return parts[parts.length - 2];
    return p.split('/').last;
  }

  /// 判断归一化后的路径是否等于本次请求的目录（用于过滤 PROPFIND 返回的自身条目）
  static bool isSelf({
    required String relative,
    required String requestPath,
    required String rootPath,
  }) {
    final rel = normalize(relative);
    final req = normalize(requestPath);
    if (rel.isEmpty || rel == req) return true;

    // 双路径形态：请求 A/B，返回 A/B/A/B
    if (req.isNotEmpty && rel.startsWith('$req/')) {
      final rest = rel.substring(req.length + 1);
      if (rest == req) return true;
    }
    return false;
  }
}
