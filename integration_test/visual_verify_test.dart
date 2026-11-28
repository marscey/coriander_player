import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_symbols_icons/symbols.dart';

/// 视觉复验：只驱动界面并停在关键页面，由外部 screencapture 抓帧。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('视觉复验', (tester) async {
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

    await hold('HOME', 6);

    final next = find.byIcon(CupertinoIcons.forward_end_fill);
    expect(next, findsWidgets, reason: '找不到播放条');
    final c = tester.getCenter(next.first);
    await tester.tapAt(Offset(c.dx - 200, c.dy));
    await hold('NOWPLAYING_PAUSED', 2);
    final playBtn = find.byIcon(Symbols.play_arrow);
    if (playBtn.evaluate().isNotEmpty) {
      await tester.tap(playBtn.first);
      await hold('NOWPLAYING_PLAYING', 9);
    } else {
      await hold('NOWPLAYING', 7);
    }

    final more = find.byIcon(Icons.more_vert);
    expect(more, findsWidgets, reason: '找不到右上菜单');
    await tester.tap(more.first);
    await hold('MENU', 3);

    await tester.tap(find.text('查看专辑').first, warnIfMissed: false);
    await hold('ALBUM', 6);

    await tester.binding.handlePopRoute();
    await hold('BACK_TRANSITION', 5);

    final more2 = find.byIcon(Icons.more_vert);
    if (more2.evaluate().isNotEmpty) {
      await tester.tap(more2.first);
      await hold('MENU2', 3);
      await tester.tap(find.text('详细信息').first, warnIfMissed: false);
      await hold('DETAIL', 7);
    }

    // ignore: avoid_print
    print('✓ 视觉复验完成');
    Future<void>.delayed(const Duration(seconds: 3), () => exit(0));
  });
}
