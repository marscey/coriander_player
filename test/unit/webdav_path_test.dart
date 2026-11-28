import 'package:coriander_player/cloud_service/webdav_path.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WebDavPath.relativeOf', () {
    test('普通根：/dav + 绝对 href', () {
      expect(
        WebDavPath.relativeOf(
          href: '/dav/天翼云/F/a.mp3',
          requestPath: '/dav',
          rootPath: '/dav',
        ),
        '天翼云/F/a.mp3',
      );
    });

    test('配置根是子目录时不会产生双路径（用户报告的场景）', () {
      // 连接配到 /dav/天翼云/F/音乐，服务端 href 仍是 /dav/... 全路径
      expect(
        WebDavPath.relativeOf(
          href: '/dav/天翼云/F/音乐/x.mp3',
          requestPath: '/dav/天翼云/F/音乐',
          rootPath: '/dav/天翼云/F/音乐',
        ),
        'x.mp3',
      );
    });

    test('href 是绝对 URL', () {
      expect(
        WebDavPath.relativeOf(
          href: 'https://host/dav/A/b.flac',
          requestPath: '/dav',
          rootPath: '/dav',
        ),
        'A/b.flac',
      );
    });

    test('非 /dav 前缀（Nextcloud /remote.php/dav）', () {
      expect(
        WebDavPath.relativeOf(
          href: '/remote.php/dav/files/u/x.mp3',
          requestPath: '/remote.php/dav/files/u',
          rootPath: '/remote.php/dav/files/u',
        ),
        'x.mp3',
      );
    });

    test('percent 编码 + XML 实体', () {
      expect(
        WebDavPath.relativeOf(
          href: '/dav/A%20B%2Fc&amp;d.mp3',
          requestPath: '/dav',
          rootPath: '/dav',
        ),
        'A B/c&d.mp3',
      );
    });

    test('子目录返回自身条目 → 空字符串', () {
      expect(
        WebDavPath.relativeOf(
          href: '/dav/A/B/',
          requestPath: '/dav/A/B',
          rootPath: '/dav',
        ),
        '',
      );
    });

    test('服务端把请求目录拼了两遍时折叠', () {
      expect(
        WebDavPath.relativeOf(
          href: '/dav/A/B/A/B/x.mp3',
          requestPath: '/dav/A/B',
          rootPath: '/dav',
        ),
        'x.mp3',
      );
    });

    test('相对 href 按请求目录解析', () {
      expect(
        WebDavPath.relativeOf(
          href: 'x.mp3',
          requestPath: '/dav/A',
          rootPath: '/dav',
        ),
        'A/x.mp3',
      );
    });
  });

  group('WebDavPath.rootPathOf', () {
    test('serverUrl 里的中文目录要先解码，否则和 href 对不上', () {
      expect(
        WebDavPath.rootPathOf('http://8.163.29.62:5244/dav/天翼云/F/音乐'),
        '/dav/天翼云/F/音乐',
      );
      expect(
        WebDavPath.rootPathOf('http://8.163.29.62:5244/dav/%E5%A4%A9%E7%BF%BC%E4%BA%91/F/%E9%9F%B3%E4%B9%90'),
        '/dav/天翼云/F/音乐',
      );
    });
  });

  group('WebDavPath.join', () {
    test('配置根带中文目录', () {
      expect(
        WebDavPath.join('https://host/dav/天翼云/F/音乐', 'a b.mp3').toString(),
        'https://host/dav/%E5%A4%A9%E7%BF%BC%E4%BA%91/F/%E9%9F%B3%E4%B9%90/a%20b.mp3',
      );
    });

    test('filePath 自带 dav 前缀时折叠', () {
      expect(
        WebDavPath.join('https://host/dav', 'dav/A/x.mp3').toString(),
        'https://host/dav/A/x.mp3',
      );
    });

    test('filePath 重复配置根时折叠', () {
      expect(
        WebDavPath.join('https://host/dav/A/B', 'A/B/x.mp3').toString(),
        'https://host/dav/A/B/x.mp3',
      );
    });
  });

  group('WebDavPath.isSelf', () {
    test('识别双路径形态的自身条目', () {
      expect(
        WebDavPath.isSelf(
          relative: 'A/B/A/B',
          requestPath: 'A/B',
          rootPath: '/dav',
        ),
        isTrue,
      );
      expect(
        WebDavPath.isSelf(
          relative: 'A/B/x.mp3',
          requestPath: 'A/B',
          rootPath: '/dav',
        ),
        isFalse,
      );
    });
  });
}
