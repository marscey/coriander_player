import 'dart:io';

import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/component/audio_tile.dart';
import 'package:coriander_player/main.dart' as app;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('音乐库右键菜单与编辑标签逐项点击', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> hold(String stage, int seconds) async {
      // ignore: avoid_print
      print('STAGE $stage');
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 60));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
      }
    }

    final ctx = tester.element(find.byType(Scaffold).first);
    GoRouter.of(ctx).go(app_paths.AUDIOS_PAGE);
    await hold('LIBRARY', 4);

    final tile = find.byType(AudioTile).first;
    expect(tile, findsOneWidget);

    Future<void> openMenu() async {
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      final center = tester.getCenter(tile);
      await tester.tapAt(center, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
    }

    Future<void> dismissMenu() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
    }

    await openMenu();
    await hold('MENU_OPEN', 5);

    await tester.tap(find.text('下一首播放'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await hold('MENU_NEXT_PLAYED', 3);

    await openMenu();
    await tester.tap(find.text('艺术家').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await hold('MENU_ARTIST_SUB', 3);
    await dismissMenu();

    await openMenu();
    await tester.tap(find.text('添加到歌单').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await hold('MENU_PLAYLIST_SUB', 3);
    await dismissMenu();

    await openMenu();
    await tester.tap(find.text('详细信息'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await hold('MENU_DETAIL_PAGE', 4);
    GoRouter.of(ctx).pop();
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    await openMenu();
    await tester.tap(find.text('编辑标签'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await hold('EDIT_TAG_DIALOG', 5);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await openMenu();
    await tester.tap(find.text('刮削元数据'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await hold('SCRAPE_DIALOG', 5);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await openMenu();
    await tester.tap(find.text('移除').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await hold('REMOVE_CONFIRM', 4);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // ignore: avoid_print
    print('✓ 音乐库右键菜单巡检完成');
    Future<void>.delayed(const Duration(seconds: 2), () => exit(0));
  });
}
