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

  testWidgets('路由 push/pop 层级探针', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> hold(int ms) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
    }

    final ctx = tester.element(find.byType(Scaffold).first);
    final router = GoRouter.of(ctx);

    void dump(String stage) {
      final cfg = router.routerDelegate.currentConfiguration;
      final keys = cfg.matches
          .map((m) => '${m.matchedLocation}:${m.runtimeType}')
          .join(' | ');
      final navCount = find.byType(Navigator).evaluate().length;
      // ignore: avoid_print
      print('DUMP $stage uri=${cfg.uri} navigators=$navCount matches=[$keys]');
    }

    final artist = AudioLibrary.instance.artistCollection.values.first;
    final album = AudioLibrary.instance.albumCollection.values.first;
    final playlist = PlaylistManager.instance.allPlaylists.first;

    router.go(app_paths.CATEGORIES_PAGE);
    await hold(1000);
    dump('CATEGORIES');

    try {
      await router.push(app_paths.ARTISTS_PAGE);
    } catch (e, st) {
      // ignore: avoid_print
      print('PUSH_ERR $e\n$st');
    }
    await hold(1000);
    dump('ARTISTS_LIST');

    try {
      await router.push(app_paths.ARTIST_DETAIL_PAGE, extra: artist);
    } catch (e) {
      // ignore: avoid_print
      print('PUSH_ERR2 $e');
    }
    await hold(1200);
    dump('ARTIST_DETAIL');

    router.pop();
    await hold(400);
    dump('POP_0.4s');
    await hold(800);
    dump('POP_1.2s');

    router.pop();
    await hold(800);
    dump('BACK_TO_CATEGORIES');

    // 专辑链路
    router.push(app_paths.ALBUMS_PAGE);
    await hold(800);
    router.push(app_paths.ALBUM_DETAIL_PAGE, extra: album);
    await hold(1000);
    dump('ALBUM_DETAIL');
    router.pop();
    await hold(1000);
    dump('ALBUM_BACK');
    router.pop();
    await hold(600);

    // 歌单链路
    router.go(app_paths.PLAYLISTS_PAGE);
    await hold(800);
    router.push(app_paths.PLAYLIST_DETAIL_PAGE, extra: playlist);
    await hold(1000);
    dump('PLAYLIST_DETAIL');
    router.pop();
    await hold(1000);
    dump('PLAYLIST_BACK');

    // ignore: avoid_print
    print('✓ 路由探针结束');
    Future<void>.delayed(const Duration(seconds: 1), () => exit(0));
  });
}
