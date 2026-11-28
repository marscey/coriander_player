import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 全量页面/功能点点击巡检（真实数据 + 真实网络）
/// 目标：逐个页面、逐个功能点点击，记录任何异常/断言，最终输出汇总。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final failures = <String>[];
  final visited = <String>[];

  Future<void> ensureAppData() async {
    final docDir = await getApplicationDocumentsDirectory();
    final appDir = Directory(p.join(docDir.path, 'coriander_player'));
    if (!appDir.existsSync()) appDir.createSync(recursive: true);
  }

  testWidgets('全量 UI 点击巡检', (tester) async {
    await ensureAppData();
    await app.main(testMode: true);
    /// 真实等待：插件/网络/文件 IO 需要真实事件循环，光 pump 假时钟不够
    Future<void> realWait(int ms) async {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: ms)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }

    await realWait(6000);

    /// 玻璃主题含常驻动画，pumpAndSettle 永远不会 settle；
    /// 这里改用固定帧推进，保证每一步都能继续点下去
    Future<void> settle([int ms = 500]) async {
      var remain = ms;
      while (remain > 0) {
        final dt = remain > 60 ? 60 : remain;
        await tester.pump(Duration(milliseconds: dt));
        remain -= dt;
      }
    }

    Future<void> step(
      String name,
      Future<void> Function() action, {
      int settleMs = 600,
    }) async {
      try {
        await action();
        await settle(settleMs);
        visited.add(name);
        final ex = tester.takeException();
        if (ex != null) {
          failures.add('$name → 异常: $ex');
          // 异常后尽量回到干净状态
          try {
            await tester.pageBack();
            await settle(400);
          } catch (_) {}
        } else {
          // ignore: avoid_print
          print('✓ $name');
        }
      } catch (e) {
        failures.add('$name → 抛出: $e');
        // ignore: avoid_print
        print('✗ $name: $e');
        try {
          await tester.pageBack();
          await settle(400);
        } catch (_) {}
      }
    }

    Future<void> tapText(String text, {bool warnIfMissing = true}) async {
      final f = find.text(text);
      if (f.evaluate().isEmpty) {
        if (warnIfMissing) {
          final texts = find.byType(Text).evaluate().take(40).map((e) {
            final w = e.widget as Text;
            return w.data ?? '';
          }).where((t) => t.trim().isNotEmpty).toList();
          throw '找不到文本「$text」，当前文本=$texts';
        }
        return;
      }
      await tester.tap(f.first, warnIfMissed: false);
      await settle(400);
    }

    Future<void> tapIcon(IconData icon) async {
      final f = find.byIcon(icon);
      if (f.evaluate().isEmpty) throw '找不到图标 $icon';
      await tester.tap(f.first, warnIfMissed: false);
      await settle(400);
    }

    // ── 0. 启动 ────────────────────────────────────────────
    step('启动并确认首屏', () async {
      // 启动会先进“更新音乐索引”，加载完成后才进入音乐库
      for (var i = 0; i < 12; i++) {
        if (find.text('音乐库').evaluate().isNotEmpty) break;
        await realWait(2000);
      }
      if (find.text('音乐库').evaluate().isEmpty) {
        final texts = find.byType(Text).evaluate().take(40).map((e) {
          final w = e.widget as Text;
          return w.data ?? '';
        }).where((t) => t.trim().isNotEmpty).toList();
        // ignore: avoid_print
        print('[首屏文本] $texts');
        throw '首屏不是音乐库，文本=$texts';
      }
    });

    // ── 1. 音乐库：点歌、右键菜单、编辑标签 ─────────────────
    step('音乐库-点击歌曲播放', () async {
      for (var i = 0; i < 6; i++) {
        if (find.text('Angelina').evaluate().isNotEmpty) break;
        await settle(600);
      }
      final song = find.text('Angelina');
      if (song.evaluate().isEmpty) throw '列表中没有 Angelina';
      await tester.tap(song.first, warnIfMissed: false);
      await settle(800);
    });

    // ── 2. 歌单 tab ───────────────────────────────────────
    step('切换到歌单页', () async {
      await tapText('歌单');
      expect(find.text('我的最爱'), findsWidgets);
    });

    step('歌单-我的最爱', () async {
      await tapText('我的最爱');
      expect(find.text('顺序播放'), findsWidgets);
    });

    step('歌单-我的最爱返回', () async {
      await tester.pageBack();
      await settle(400);
    });

    step('歌单-最近播放', () async {
      await tapText('最近播放');
      await settle(600);
    });

    step('歌单-最近播放返回', () async {
      await tester.pageBack();
      await settle(400);
    });

    step('歌单-右上菜单', () async {
      await tapIcon(Icons.more_horiz);
      expect(find.text('新建歌单'), findsWidgets);
    });

    step('歌单-新建歌单弹窗取消', () async {
      await tapText('新建歌单');
      await settle(500);
      expect(find.text('创建'), findsWidgets);
      await tapText('取消', warnIfMissing: false);
      await settle(400);
    });

    step('歌单-设置入口', () async {
      await tapIcon(Icons.more_horiz);
      await tapText('设置');
      await settle(800);
      expect(find.text('设置'), findsWidgets);
    });

    // ── 3. 设置页：滚动全页 ──────────────────────────────
    step('设置-滚动到底部', () async {
      final scrollable = find.byType(Scrollable);
      if (scrollable.evaluate().isEmpty) throw '设置页无滚动容器';
      await tester.fling(scrollable.first, const Offset(0, -1200), 800);
      await settle(800);
      await tester.fling(scrollable.first, const Offset(0, 1200), 800);
      await settle(800);
    });

    step('设置-返回', () async {
      await tester.pageBack();
      await settle(400);
    });

    // ── 4. 类别 tab：艺术家/专辑/流派 + 详情 ────────────────
    step('切换到类别页', () async {
      await tapText('类别');
      expect(find.text('艺术家'), findsWidgets);
    });

    step('类别-艺术家列表', () async {
      await tapText('艺术家');
      await settle(600);
      expect(find.text('Lou Bega'), findsWidgets);
    });

    step('类别-艺术家详情', () async {
      await tapText('Lou Bega');
      await settle(800);
    });

    step('类别-艺术家详情返回', () async {
      await tester.pageBack();
      await settle(400);
    });

    step('类别-艺术家列表返回', () async {
      await tester.pageBack();
      await settle(400);
    });

    step('类别-专辑列表', () async {
      await tapText('专辑');
      await settle(600);
    });

    step('类别-专辑详情', () async {
      final album = find.text('Ladies & Gentlemen');
      if (album.evaluate().isEmpty) throw '专辑列表为空';
      await tester.tap(album.first, warnIfMissed: false);
      await settle(800);
    });

    step('类别-专辑详情返回', () async {
      await tester.pageBack();
      await settle(400);
      await tester.pageBack();
      await settle(400);
    });

    step('类别-流派列表', () async {
      await tapText('流派');
      await settle(600);
      expect(find.text('Blues'), findsWidgets);
    });

    step('类别-流派详情', () async {
      await tapText('Blues');
      await settle(700);
    });

    step('类别-流派详情返回', () async {
      await tester.pageBack();
      await settle(400);
      await tester.pageBack();
      await settle(400);
    });

    // ── 5. 连接 tab：WebDAV 目录 + 目录菜单 ────────────────
    step('切换到连接页', () async {
      await tapText('连接');
      expect(find.text('冲浪猫'), findsWidgets);
    });

    step('连接-进入云端根目录', () async {
      await tapText('冲浪猫');
      await settle(2000);
    });

    step('连接-进入歌单目录', () async {
      await tapText('歌单');
      await settle(2500);
    });

    step('连接-歌单目录返回', () async {
      await tester.pageBack();
      await settle(2000);
    });

    step('连接-进入歌手目录', () async {
      await tapText('歌手');
      await settle(2500);
    });

    step('连接-歌手目录返回', () async {
      await tester.pageBack();
      await settle(1000);
    });

    step('连接-返回连接列表', () async {
      await tester.pageBack();
      await settle(600);
    });

    // ── 6. 搜索：分类卡片、输入搜索、结果 tabs ──────────────
    step('进入搜索面板', () async {
      final icon = find.byIcon(CupertinoIcons.search);
      if (icon.evaluate().isEmpty) {
        final alt = find.byIcon(Icons.search);
        if (alt.evaluate().isEmpty) throw '找不到搜索入口';
        await tester.tap(alt.first, warnIfMissed: false);
      } else {
        await tester.tap(icon.first, warnIfMissed: false);
      }
      await settle(600);
      expect(find.text('搜索'), findsWidgets);
    });

    step('搜索-分类卡片跳转', () async {
      await tapText('歌曲');
      await settle(800);
      expect(find.text('音乐库'), findsWidgets);
    });

    step('搜索-输入关键字并回车', () async {
      final icon = find.byIcon(CupertinoIcons.search);
      if (icon.evaluate().isNotEmpty) {
        await tester.tap(icon.first, warnIfMissed: false);
        await settle(500);
      }
      final field = find.byType(TextField);
      if (field.evaluate().isEmpty) throw '搜索输入框不存在';
      await tester.enterText(field.first, 'Angelina');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(800);
    });

    step('搜索-结果页切音乐tab', () async {
      await tapText('音乐');
      await settle(400);
    });

    step('搜索-结果页切艺术家tab', () async {
      await tapText('艺术家');
      await settle(400);
    });

    step('搜索-结果页切专辑tab', () async {
      await tapText('专辑');
      await settle(400);
    });

    step('搜索-结果页返回', () async {
      await tester.pageBack();
      await settle(600);
    });

    // ── 7. 回到音乐库，确认播放仍在 ─────────────────────────
    step('回到音乐库', () async {
      await tapText('音乐库');
      await settle(600);
    });

    // 汇总
    // ignore: avoid_print
    print('\n========== 巡检汇总 ==========');
    // ignore: avoid_print
    print('已执行步骤: ${visited.length}');
    // ignore: avoid_print
    print('失败/异常: ${failures.length}');
    for (final f in failures) {
      // ignore: avoid_print
      print('  ✗ $f');
    }
    // ignore: avoid_print
    print('==============================\n');

    expect(failures, isEmpty);
  });
}
