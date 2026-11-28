import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 设置页 / 分类页 / 云连接页 无副作用点击巡检（不点歌、不触发播放）
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final failures = <String>[];
  final visited = <String>[];

  testWidgets('设置与分类页面点击巡检', (tester) async {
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
      if (f.evaluate().isEmpty) {
        final texts = find.byType(Text).evaluate().take(40).map((e) {
          final w = e.widget as Text;
          return w.data ?? '';
        }).where((t) => t.trim().isNotEmpty).toList();
        throw '找不到文本「$text」，当前文本=$texts';
      }
      await tester.tap(f.first, warnIfMissed: false);
      await settle(500);
    }

    await step('打开歌单页', () async => tapText('歌单'));
    await step('打开歌单菜单', () async {
      await tester.tap(find.byIcon(Icons.more_horiz).first,
          warnIfMissed: false);
      await settle(500);
    });
    await step('进入设置页', () async {
      await tapText('设置');
      await settle(1200);
    });

    Future<void> goBack() async {
      final backIcon = find.byIcon(Icons.arrow_back_ios_new);
      if (backIcon.evaluate().isEmpty) return;
      await tester.tap(backIcon.first, warnIfMissed: false);
      await settle(600);
    }

    for (final entry in <List<String>>[
      ['文件夹管理', '文件夹管理'],
      ['缓存管理', '缓存设置'],
      ['刮削设置', '刮削设置'],
      ['首选歌词来源', '首选歌词来源'],
      ['主题选择器', '主题选择器'],
      ['选择字体', '选择字体'],
      ['修改主题', '修改主题'],
      ['蓝牙歌词', '蓝牙歌词'],
    ]) {
      final label = entry[0];
      final expected = entry[1];
      await step('设置页点击-$label', () async {
        await tapText(label);
        await settle(800);
      });
      await step('设置页-$label-子页检查', () async {
        final tf = find.text(expected);
        if (tf.evaluate().isEmpty) throw '子页未出现「$expected」';
      });
      await step('设置页-$label-返回', () async {
        if (find.text('动态主题').evaluate().isEmpty &&
            find.text('文件夹管理').evaluate().isEmpty) {
          await goBack();
          await goBack();
          await settle(800);
        }
      });
    }

    await step('从设置返回歌单', () async {
      if (find.text('我的最爱').evaluate().isNotEmpty) return;
      await goBack();
      await settle(800);
      await tapText('歌单');
      await settle(900);
      if (find.text('我的最爱').evaluate().isEmpty) {
        throw '底部 tab 未能离开设置页';
      }
    });

    await step('打开类别页', () async => tapText('类别'));
    await step('艺术家列表', () async => tapText('艺术家'));
    await step('艺术家详情', () async {
      await tapText('Lou Bega');
      await settle(900);
    });
    await step('艺术家详情返回', () async {
      await goBack();
      await settle(500);
      await goBack();
      await settle(600);
    });
    await step('专辑列表', () async => tapText('专辑'));
    await step('专辑详情', () async {
      await tapText('Ladies & Gentlemen');
      await settle(900);
    });
    await step('专辑详情返回', () async {
      await goBack();
      await settle(500);
      await goBack();
      await settle(600);
    });
    await step('流派列表', () async => tapText('流派'));
    await step('流派详情', () async {
      await tapText('Blues');
      await settle(900);
    });
    await step('流派详情返回', () async {
      await goBack();
      await settle(500);
      await goBack();
      await settle(600);
    });

    await step('连接页', () async => tapText('连接'));
    await step('进入冲浪猫', () async {
      await tapText('冲浪猫');
      await settle(900);
    });
    await step('展开歌单目录', () async {
      await tapText('歌单');
      await settle(900);
    });
    await step('返回连接页', () async {
      for (var i = 0; i < 3; i++) {
        if (find.text('添加连接').evaluate().isNotEmpty ||
            find.text('云服务连接').evaluate().isNotEmpty) break;
        await goBack();
        await settle(600);
      }
    });

    // ignore: avoid_print
    print('\n========== 设置/分类巡检汇总 ==========');
    // ignore: avoid_print
    print('已执行: ${visited.length}，失败: ${failures.length}');
    for (final f in failures) {
      // ignore: avoid_print
      print('  ✗ $f');
    }

    expect(failures, isEmpty);
    // 测试跑完主动退出宿主进程，避免 flutter test 在 Dock 里留下 App 实例。
    Future<void>.delayed(const Duration(seconds: 3), () => exit(0));

  });
}
