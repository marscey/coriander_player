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

  testWidgets('刮削弹窗与移除确认', (tester) async {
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
    await hold('LIBRARY2', 4);

    final tile = find.byType(AudioTile).at(1);

    Future<void> openMenu() async {
      final center = tester.getCenter(tile);
      await tester.tapAt(center, buttons: kSecondaryMouseButton);
      await tester.pump(const Duration(milliseconds: 300));
    }

    await openMenu();
    await tester.tap(find.text('刮削元数据'));
    await tester.pump(const Duration(milliseconds: 300));
    await hold('SCRAPE2', 6);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));

    await openMenu();
    await tester.tap(find.text('移除').first);
    await tester.pump(const Duration(milliseconds: 400));
    await hold('REMOVE2', 4);
    await tester.tap(find.text('取消').last);
    await hold('REMOVE_CANCELLED', 3);

    // ignore: avoid_print
    print('✓ 刮削/移除巡检完成');
    Future<void>.delayed(const Duration(seconds: 2), () => exit(0));
  });
}
