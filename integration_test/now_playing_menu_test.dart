import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 正在播放页右上「…」菜单逐项点击：添加到歌单、查看专辑、详细信息、编辑标签。
/// 「添加到我的最爱」「刮削元数据」有副作用/联网，不在此自动执行。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final failures = <String>[];

  testWidgets('正在播放菜单巡检', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 4)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> settle([int ms = 600]) async {
      var remain = ms;
      while (remain > 0) {
        final dt = remain > 60 ? 60 : remain;
        await tester.pump(Duration(milliseconds: dt));
        remain -= dt;
      }
    }

    Future<void> step(String name, Future<void> Function() action) async {
      try {
        await action();
        await settle();
        final ex = tester.takeException();
        if (ex != null) {
          failures.add('$name → 异常: $ex');
          // ignore: avoid_print
          print('✗ $name: $ex');
        } else {
          // ignore: avoid_print
          print('✓ $name');
        }
      } catch (e) {
        failures.add('$name → 抛出: $e');
        // ignore: avoid_print
        print('✗ $name: $e');
      }
    }

    final size = tester.view.physicalSize / tester.view.devicePixelRatio;

    await step('进入正在播放页', () async {
      await tester.tapAt(Offset(size.width * 0.20, size.height * 0.87));
      await settle(800);
      expect(find.byIcon(CupertinoIcons.chevron_down), findsWidgets);
    });

    Future<void> openMenu() async {
      await tester.tap(find.byIcon(Icons.more_vert).first, warnIfMissed: false);
      await settle(500);
      expect(find.text('添加到歌单'), findsWidgets);
    }

    Future<void> backToNowPlaying() async {
      if (find.text('取消').evaluate().isNotEmpty) {
        await tester.tap(find.text('取消').first, warnIfMissed: false);
        await settle(500);
      }
      for (var i = 0; i < 2; i++) {
        final back = find.byIcon(Icons.arrow_back_ios_new);
        if (back.evaluate().isNotEmpty) {
          await tester.tap(back.first, warnIfMissed: false);
          await settle(600);
        }
      }
    }

    await step('菜单-添加到歌单弹层', () async {
      await openMenu();
      await tester.tap(find.text('添加到歌单').first, warnIfMissed: false);
      await settle(700);
      expect(find.text('添加到歌单'), findsWidgets);
      await tester.tapAt(Offset(size.width * 0.1, size.height * 0.2));
      await settle(500);
    });

    await step('菜单-查看专辑', () async {
      await openMenu();
      await tester.tap(find.text('查看专辑').first, warnIfMissed: false);
      await settle(800);
      expect(find.text('查看专辑'), findsNothing);
      await backToNowPlaying();
      expect(find.text('我的最爱'), findsNothing);
    });

    await step('菜单-详细信息', () async {
      await openMenu();
      await tester.tap(find.text('详细信息').first, warnIfMissed: false);
      await settle(800);
      await backToNowPlaying();
    });

    await step('菜单-编辑标签打开并取消', () async {
      await openMenu();
      await tester.tap(find.text('编辑标签').first, warnIfMissed: false);
      await settle(800);
      expect(find.text('取消'), findsWidgets);
      await tester.tap(find.text('取消').first, warnIfMissed: false);
      await settle(600);
      expect(find.text('取消'), findsNothing);
    });

    // ignore: avoid_print
    print('\n========== 正在播放菜单巡检汇总 ==========');
    // ignore: avoid_print
    print('失败: ${failures.length}');
    for (final f in failures) {
      // ignore: avoid_print
      print('  $f');
    }
    expect(failures, isEmpty);
    // 测试跑完主动退出宿主进程，避免 flutter test 在 Dock 里留下 App 实例。
    Future<void>.delayed(const Duration(seconds: 3), () => exit(0));

  });
}
