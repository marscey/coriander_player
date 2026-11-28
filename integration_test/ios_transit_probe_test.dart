import 'dart:io';

import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/library/playlist.dart';
import 'package:coriander_player/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('移动端详情返回转场抓帧', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 4)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> hold(int ms) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
      }
    }

    void mark(String s) {
      // ignore: avoid_print
      print('MARK $s ${DateTime.now().millisecondsSinceEpoch}');
    }

    final ctx = tester.element(find.byType(Scaffold).first);
    final router = GoRouter.of(ctx);
    final artist = AudioLibrary.instance.artistCollection.values.first;
    final album = AudioLibrary.instance.albumCollection.values.first;
    final playlist = PlaylistManager.instance.allPlaylists.first;

    router.go(app_paths.CATEGORIES_PAGE);
    await hold(1500);
    mark('CATEGORIES');

    // 艺术家链路
    unawaitedPush(router, app_paths.ARTISTS_PAGE);
    await hold(2000);
    mark('ARTISTS');
    unawaitedPush(router, app_paths.ARTIST_DETAIL_PAGE, extra: artist);
    await hold(2500);
    mark('ARTIST_DETAIL');
    mark('POP_ARTIST_DETAIL');
    router.pop();
    await hold(1500);
    mark('AFTER_ARTIST_POP');
    router.pop();
    await hold(1500);

    // 专辑链路
    unawaitedPush(router, app_paths.ALBUMS_PAGE);
    await hold(1500);
    mark('ALBUMS');
    unawaitedPush(router, app_paths.ALBUM_DETAIL_PAGE, extra: album);
    await hold(2000);
    mark('ALBUM_DETAIL');
    mark('POP_ALBUM_DETAIL');
    router.pop();
    await hold(1500);
    mark('AFTER_ALBUM_POP');
    router.pop();
    await hold(1000);

    // 歌单链路
    router.go(app_paths.PLAYLISTS_PAGE);
    await hold(1500);
    unawaitedPush(router, app_paths.PLAYLIST_DETAIL_PAGE, extra: playlist);
    await hold(2000);
    mark('PLAYLIST_DETAIL');
    mark('POP_PLAYLIST_DETAIL');
    router.pop();
    await hold(1500);
    mark('AFTER_PLAYLIST_POP');

    // ignore: avoid_print
    print('✓ 移动端转场探针结束');
    Future<void>.delayed(const Duration(seconds: 2), () => exit(0));
  });
}

/// push 的 Future 在页面 pop 时才完成，不能 await。
void unawaitedPush(GoRouter router, String location, {Object? extra}) {
  router.push(location, extra: extra).catchError((Object _) => null);
}
