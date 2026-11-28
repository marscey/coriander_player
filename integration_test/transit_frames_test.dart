import 'dart:io';
import 'dart:ui' as ui;

import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/library/playlist.dart';
import 'package:coriander_player/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('详情返回逐帧抓图', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final outDir = Directory('/tmp/transit_frames');
    if (!outDir.existsSync()) outDir.createSync(recursive: true);

    int seq = 0;
    Future<void> shot(String tag) async {
      final view = tester.binding.renderView;
      final size = view.size;
      final rootLayer = OffsetLayer();
      final pc = PaintingContext(rootLayer, Offset.zero & size);
      view.paint(pc, Offset.zero);
      final image = await rootLayer.toImage(Offset.zero & size);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final name =
          '${(seq++).toString().padLeft(3, '0')}_${tag.replaceAll(' ', '_')}.png';
      File('${outDir.path}/$name').writeAsBytesSync(
          data!.buffer.asUint8List(), flush: true);
    }

    Future<void> hold(int ms, {String tag = 'idle'}) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
        await shot(tag);
      }
    }

    final ctx = tester.element(find.byType(Scaffold).first);
    final router = GoRouter.of(ctx);
    final artist = AudioLibrary.instance.artistCollection.values.first;

    router.go(app_paths.CATEGORIES_PAGE);
    await hold(400, tag: 'categories');

    router.push(app_paths.ARTISTS_PAGE).catchError((Object _) => null);
    await hold(1200, tag: 'enter_artists');

    router.push(app_paths.ARTIST_DETAIL_PAGE, extra: artist)
        .catchError((Object _) => null);
    await hold(1500, tag: 'enter_detail');

    router.pop();
    await hold(900, tag: 'pop_detail');

    await hold(600, tag: 'after_pop');

    // 专辑链路
    router.push(app_paths.ALBUMS_PAGE).catchError((Object _) => null);
    await hold(900, tag: 'enter_albums');
    final album = AudioLibrary.instance.albumCollection.values.first;
    router.push(app_paths.ALBUM_DETAIL_PAGE, extra: album)
        .catchError((Object _) => null);
    await hold(1200, tag: 'enter_album_detail');
    router.pop();
    await hold(900, tag: 'pop_album_detail');

    router.pop();
    await hold(600);

    // 歌单链路
    router.go(app_paths.PLAYLISTS_PAGE);
    await hold(700);
    final playlist = PlaylistManager.instance.allPlaylists.first;
    router
        .push(app_paths.PLAYLIST_DETAIL_PAGE, extra: playlist)
        .catchError((Object _) => null);
    await hold(1200, tag: 'enter_playlist_detail');
    router.pop();
    await hold(900, tag: 'pop_playlist_detail');

    // ignore: avoid_print
    print('✓ 抓帧完成，共 $seq 帧');
    Future<void>.delayed(const Duration(seconds: 1), () => exit(0));
  });
}
