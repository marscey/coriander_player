import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 多级跳转/返回巡检：歌单 → 歌曲列表 → 播放 → 逐级返回；
/// 正在播放页「…」菜单的艺术家 / 查看专辑 / 详细信息跳转与返回。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final failures = <String>[];

  testWidgets('多级跳转与返回巡检', (tester) async {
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

    final size = tester.view.physicalSize / tester.view.devicePixelRatio;

    // ── 歌单 → 详情 → 歌曲 → 返回链 ──────────────────────
    await step('打开歌单页', () async {
      await tapText('歌单', last: true);
      await settle(500);
    });
    await step('进入最近播放列表', () async {
      await tapText('最近播放');
      await settle(700);
      expect(find.text('最近播放'), findsWidgets);
    });
    await step('点第一首歌曲', () async {
      // 列表第一行的歌曲标题未知，点列表区域第一行左侧
      await tester.tapAt(Offset(size.width * 0.30, size.height * 0.36));
      await settle(700);
    });
    await step('从歌曲列表返回歌单页', () async {
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new).first,
          warnIfMissed: false);
      await settle(600);
      // 可能还有一层（歌曲详情），再退一次
      final back = find.byIcon(Icons.arrow_back_ios_new);
      if (back.evaluate().isNotEmpty) {
        await tester.tap(back.first, warnIfMissed: false);
        await settle(600);
      }
      expect(find.text('我的最爱'), findsWidgets);
    });

    // ── 正在播放页菜单跳转 ──────────────────────────────
    await step('进入正在播放页', () async {
      // 播放条标题区：用“下一首”图标的左侧固定距离定位，避免窗口尺寸变化点空
      final next = find.byIcon(CupertinoIcons.forward_end_fill);
      if (next.evaluate().isEmpty) throw '找不到播放条';
      final c = tester.getCenter(next.first);
      await tester.tapAt(Offset(c.dx - 200, c.dy));
      await settle(900);
      // 正在播放页的判据：右上“…”菜单里有“查看专辑”
      await tester.tap(find.byIcon(Icons.more_vert).first,
          warnIfMissed: false);
      await settle(600);
      expect(find.text('查看专辑'), findsWidgets);
      await tester.tapAt(Offset(size.width * 0.2, size.height * 0.2));
      await settle(400);
    });

    Future<void> openMenu() async {
      await tester.tap(find.byIcon(Icons.more_vert).first, warnIfMissed: false);
      await settle(500);
      expect(find.text('查看专辑'), findsWidgets);
    }

    Future<void> goBack() async {
      for (final icon in [
        Icons.arrow_back_ios_new,
        Icons.arrow_back_ios,
        Icons.arrow_back,
        Icons.arrow_back_rounded,
        Icons.chevron_left,
        CupertinoIcons.chevron_back,
        CupertinoIcons.chevron_down,
      ]) {
        final f = find.byIcon(icon);
        if (f.evaluate().isNotEmpty) {
          await tester.tap(f.first, warnIfMissed: false);
          await settle(700);
          return;
        }
      }
      throw '找不到返回按钮';
    }

    await step('菜单-进入艺术家详情', () async {
      await openMenu();
      // 艺术家菜单项就是当前歌曲的艺术家名字
      final menuTexts = find.byType(Text).evaluate();
      // 用菜单里第二段之后的第一个“人名”不可靠，改为点「刘德华」若存在
      final artist = find.text('刘德华');
      if (artist.evaluate().isEmpty) throw '菜单里没有艺术家项';
      await tester.tap(artist.last, warnIfMissed: false);
      await settle(900);
      expect(find.text('查看专辑'), findsNothing);
    });
    await step('从艺术家详情返回正在播放', () async {
      await goBack();
      await openMenu();
      expect(find.text('查看专辑'), findsWidgets);
      await tester.tapAt(Offset(size.width * 0.2, size.height * 0.2));
      await settle(400);
    });

    await step('菜单-查看专辑', () async {
      await openMenu();
      await tapText('查看专辑');
      await settle(900);
      expect(find.text('查看专辑'), findsNothing);
    });
    await step('从专辑详情返回正在播放', () async {
      await goBack();
      await openMenu();
      expect(find.text('查看专辑'), findsWidgets);
      await tester.tapAt(Offset(size.width * 0.2, size.height * 0.2));
      await settle(400);
    });

    await step('菜单-详细信息', () async {
      await openMenu();
      await tapText('详细信息');
      await settle(900);
      // 音频详情页标题是歌名，不是「详细信息」；用返回按钮存在作为判据
      final hasBack = [
        Icons.arrow_back_ios_new,
        Icons.arrow_back_ios,
        Icons.arrow_back,
        Icons.arrow_back_rounded,
        CupertinoIcons.chevron_back,
      ].any((i) => find.byIcon(i).evaluate().isNotEmpty);
      expect(hasBack, isTrue);
    });
    await step('从详细信息返回正在播放', () async {
      await goBack();
      await openMenu();
      expect(find.text('查看专辑'), findsWidgets);
      await tester.tapAt(Offset(size.width * 0.2, size.height * 0.2));
      await settle(400);
    });

    // ignore: avoid_print
    print('\n========== 多级跳转巡检汇总 ==========');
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
