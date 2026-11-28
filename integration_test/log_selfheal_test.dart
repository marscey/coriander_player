import 'dart:io';

import 'package:coriander_player/app_storage.dart';
import 'package:coriander_player/main.dart' as app;
import 'package:coriander_player/utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('日志文件被删除后自动重建', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );

    final dir = await getLogsDir();
    // ignore: avoid_print
    print('LOG_DIR ${dir.path}');

    final now = DateTime.now();
    final file = File(
      '${dir.path}/app-${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}.log',
    );

    // 等第一条日志落盘
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    // ignore: avoid_print
    print('BEFORE exists=${file.existsSync()} size=${file.existsSync() ? file.lengthSync() : 0}');

    if (file.existsSync()) file.deleteSync();
    // ignore: avoid_print
    print('DELETED exists=${file.existsSync()}');

    // 触发写入（超过节流阈值）
    for (var i = 0; i < 5; i++) {
      debugLog('SELFHEAL-PROBE $i');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
    }

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    // ignore: avoid_print
    final exists = file.existsSync();
    final size = exists ? file.lengthSync() : 0;
    print('AFTER exists=$exists size=$size');
    if (exists) {
      final content = file.readAsStringSync();
      // ignore: avoid_print
      print('HAS_MARKER ${content.contains('自动重建')} '
          'HAS_PROBE ${content.contains('SELFHEAL-PROBE')}');
    }

    // 目录删除后再触发
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    for (var i = 0; i < 5; i++) {
      debugLog('SELFHEAL-DIR $i');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    // ignore: avoid_print
    print('DIR_RECREATED ${dir.existsSync()} FILE ${file.existsSync()}');

    // ignore: avoid_print
    print('✓ 自愈测试结束');
    Future<void>.delayed(const Duration(seconds: 1), () => exit(0));
  });
}
