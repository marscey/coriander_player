import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 补充巡检：播放队列、设置页滚动、文件夹对话框、检查更新、云连接菜单。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final failures = <String>[];

  testWidgets('补充入口点击巡检', (tester) async {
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

    Future<void> tapText(String text, {bool last = false}) async {
      final f = find.text(text);
      if (f.evaluate().isEmpty) throw '找不到文本「$text」';
      await tester.tap(last ? f.last : f.first, warnIfMissed: false);
    }

    // 1) 播放条队列按钮 → 播放列表面板
    await step('打开播放列表面板', () async {
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      final candidates = find.byIcon(CupertinoIcons.music_note_list);
      Finder? target;
      for (final e in candidates.evaluate()) {
        final c = tester.getCenter(find.byWidget(e.widget));
        // 播放条在右下角，歌单 tab 在中下部，用 x 区分
        if (c.dx > size.width * 0.7 && c.dy > size.height * 0.75) {
          target = find.byWidget(e.widget);
        }
      }
      if (target == null) {
        await tester.tapAt(Offset(size.width * 0.80, size.height * 0.87));
      } else {
        await tester.tap(target, warnIfMissed: false);
      }
      await settle(700);
      expect(find.text('播放列表'), findsWidgets);
    });
    await step('关闭播放列表面板', () async {
      await tester.tapAt(const Offset(40, 120));
      await settle(700);
      expect(find.text('播放列表'), findsNothing);
    });

    // 2) 设置页入口
    await step('进入设置页', () async {
      await tapText('歌单', last: true);
      await settle(400);
      await tester.tap(find.byIcon(Icons.more_horiz).first,
          warnIfMissed: false);
      await settle(500);
      await tapText('设置');
      await settle(1000);
      expect(find.text('设置'), findsWidgets);
    });

    // 3) 文件夹管理对话框：取消关闭
    await step('打开文件夹管理对话框', () async {
      await tester.dragFrom(const Offset(400, 300), const Offset(0, 1200));
      await settle(700);
      await tester.tap(
          find.widgetWithText(FilledButton, '文件夹管理').first,
          warnIfMissed: false);
      await settle(600);
      expect(find.text('管理文件夹'), findsOneWidget);
    });
    await step('文件夹管理取消关闭', () async {
      await tapText('取消');
      await settle(600);
      expect(find.text('管理文件夹'), findsNothing);
    });

    // 4) 设置页滚动（此前会触发 hasSize 断言）
    await step('设置页滚动到底部', () async {
      final scrollable = find.byType(Scrollable).first;
      await tester.dragFrom(const Offset(400, 400), const Offset(0, -600));
      await settle(700);
      await tester.dragFrom(const Offset(400, 400), const Offset(0, -600));
      await settle(700);
      expect(scrollable, findsWidgets);
      expect(find.text('检查更新'), findsWidgets);
    });

    // 5) 检查更新（只点按钮，不校验网络结果）
    await step('触发检查更新', () async {
      await tester.dragFrom(const Offset(400, 500), const Offset(0, -800));
      await settle(700);
      await tapText('检查更新');
      await settle(300);
      // 等网络返回，避免 pending timer
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 3)),
      );
      await settle(500);
    });

    // 6) 云连接列表 + 更多菜单
    await step('返回并打开连接页', () async {
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new).first,
          warnIfMissed: false);
      await settle(600);
      await tapText('连接', last: true);
      await settle(800);
      expect(find.text('冲浪猫'), findsWidgets);
    });
    await step('打开连接更多菜单', () async {
      await tester.tap(find.byIcon(Icons.more_horiz).first,
          warnIfMissed: false);
      await settle(600);
      expect(find.text('编辑连接'), findsWidgets);
    });
    await step('关闭连接更多菜单', () async {
      await tester.tapAt(const Offset(40, 300));
      await settle(600);
    });

    // ignore: avoid_print
    print('\n========== 补充巡检汇总 ==========');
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
