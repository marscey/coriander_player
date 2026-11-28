import 'package:coriander_player/main.dart' as app;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 补测：播放列表面板、检查更新、文件夹页、云连接编辑/删除确认
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final failures = <String>[];
  final visited = <String>[];

  testWidgets('补齐页面点击巡检', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> settle([int ms = 600]) async {
      var r = ms;
      while (r > 0) {
        final d = r > 60 ? 60 : r;
        await tester.pump(Duration(milliseconds: d));
        r -= d;
      }
    }

    Future<void> step(String name, Future<void> Function() action) async {
      try {
        await action();
        await settle();
        final ex = tester.takeException();
        if (ex != null) {
          failures.add('$name → 异常: $ex');
        } else {
          visited.add(name);
          // ignore: avoid_print
          print('✓ $name');
        }
      } catch (e) {
        failures.add('$name → 抛出: $e');
        // ignore: avoid_print
        print('✗ $name: $e');
      }
    }

    Future<void> tapText(String text) async {
      final f = find.text(text);
      if (f.evaluate().isEmpty) throw '找不到文本「$text」';
      await tester.tap(f.first, warnIfMissed: false);
      await settle(500);
    }

    Future<void> goBack() async {
      final icon = find.byIcon(Icons.arrow_back_ios_new);
      if (icon.evaluate().isEmpty) return;
      await tester.tap(icon.first, warnIfMissed: false);
      await settle(600);
    }

    String dumpTexts() => find
        .byType(Text)
        .evaluate()
        .take(25)
        .map((e) => (e.widget as Text).data ?? '')
        .where((t) => t.trim().isNotEmpty)
        .join(' | ');

    // 1. 播放列表面板（先播一首，迷你条才出现）
    await step('音乐库点击歌曲', () async {
      await tester.tap(find.text('17岁').first, warnIfMissed: false);
      await settle(1200);
    });
    await step('打开播放列表面板', () async {
      final fwd = find.byIcon(CupertinoIcons.forward_end_fill);
      if (fwd.evaluate().isEmpty) throw '播放条未出现，当前=${dumpTexts()}';
      final fwdBox = fwd.evaluate().first.renderObject as RenderBox;
      final fwdCenter = fwdBox.localToGlobal(fwdBox.size.center(Offset.zero));
      Element? best;
      double bestScore = double.infinity;
      for (final e in find.byIcon(CupertinoIcons.music_note_list).evaluate()) {
        final rb = e.renderObject as RenderBox;
        final c = rb.localToGlobal(rb.size.center(Offset.zero));
        final score = (c.dy - fwdCenter.dy).abs() + (c.dx - fwdCenter.dx).abs();
        if (score < bestScore) {
          bestScore = score;
          best = e;
        }
      }
      if (best == null) throw '找不到队列按钮，当前=${dumpTexts()}';
      final box = best.renderObject as RenderBox;
      await tester.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
      await settle(800);
      if (find.text('播放列表').evaluate().length < 2) {
        throw '面板未展开，当前=${dumpTexts()}';
      }
    });
    await step('关闭播放列表面板', () async {
      await tester.tapAt(const Offset(30, 60));
      await settle(600);
    });

    // 2. 设置 → 检查更新
    await step('打开歌单页', () async => tapText('歌单'));
    await step('打开歌单菜单', () async {
      await tester.tap(find.byIcon(Icons.more_horiz).first, warnIfMissed: false);
      await settle(500);
    });
    await step('进入设置页', () async {
      await tapText('设置');
      await settle(1000);
    });
    await step('滚动到「检查更新」', () async {
      if (find.text('检查更新').evaluate().isEmpty) {
        final sv = find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        );
        final state = tester.state<ScrollableState>(sv.last);
        state.position.jumpTo(state.position.maxScrollExtent);
        await settle(700);
      }
      if (find.text('检查更新').evaluate().isEmpty) {
        throw '未找到「检查更新」，当前=${dumpTexts()}';
      }
    });
    await step('点击「检查更新」', () async {
      await tester.tap(find.text('检查更新').first, warnIfMissed: false);
      await settle(1500);
    });
    await step('关闭更新结果弹窗', () async {
      const labels = ['确定', '关闭', '取消', '知道了'];
      for (final l in labels) {
        final f = find.text(l);
        if (f.evaluate().isNotEmpty) {
          await tester.tap(f.first, warnIfMissed: false);
          await settle(500);
          return;
        }
      }
      await tester.tapAt(const Offset(30, 60));
      await settle(500);
    });

    // 3. 文件夹管理页
    await step('进入文件夹管理', () async {
      if (find.text('文件夹管理').evaluate().isEmpty) throw '设置页无文件夹管理入口';
      await tester.tap(find.text('文件夹管理').first, warnIfMissed: false);
      await settle(800);
    });
    await step('文件夹页按钮存在性', () async {
      final add = find.byTooltip('添加文件夹');
      final rebuild = find.byTooltip('保存并重建索引');
      if (add.evaluate().isEmpty || rebuild.evaluate().isEmpty) {
        throw '缺少按钮，当前=${dumpTexts()}';
      }
    });
    await step('移除文件夹确认框（如有点取消）', () async {
      final remove = find.byTooltip('移除');
      if (remove.evaluate().isEmpty) return; // 无文件夹时可跳过
      await tester.tap(remove.first, warnIfMissed: false);
      await settle(500);
      if (find.text('移除文件夹').evaluate().isNotEmpty) {
        await tapText('取消');
      }
    });
    await step('返回设置页', () async => goBack());

    // 4. 云连接编辑 / 删除确认
    await step('返回歌单页', () async {
      await goBack();
      await settle(700);
      if (find.text('我的最爱').evaluate().isEmpty) {
        await tapText('歌单');
      }
    });
    await step('打开连接页', () async {
      await tapText('连接');
      await settle(800);
    });
    await step('打开连接更多菜单', () async {
      final m = find.byIcon(Icons.more_vert);
      if (m.evaluate().isEmpty) throw '无连接更多按钮，当前=${dumpTexts()}';
      await tester.tap(m.first, warnIfMissed: false);
      await settle(500);
    });
    await step('点击编辑连接', () async {
      await tapText('编辑连接');
      await settle(800);
      if (find.text('编辑云服务连接').evaluate().isEmpty) {
        throw '编辑表单未打开，当前=${dumpTexts()}';
      }
    });
    await step('取消编辑连接', () async => tapText('取消'));
    await step('打开更多菜单-删除', () async {
      await tester.tap(find.byIcon(Icons.more_vert).first, warnIfMissed: false);
      await settle(500);
      await tapText('删除连接');
      await settle(600);
      if (find.text('确认删除').evaluate().isEmpty) throw '删除确认框未出现';
    });
    await step('取消删除', () async {
      await tapText('取消');
      await settle(500);
    });

    // ignore: avoid_print
    print('\n========== 补齐页巡检汇总 ==========');
    // ignore: avoid_print
    print('已执行: ${visited.length}，失败: ${failures.length}');
    for (final f in failures) {
      // ignore: avoid_print
      print('  ✗ $f');
    }

    expect(failures, isEmpty);
  });
}
