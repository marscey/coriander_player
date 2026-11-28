import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coriander_player/platform_helper.dart';
import 'package:coriander_player/utils.dart';

/// 桌面端单实例守卫。
///
/// 实现方式：第一个实例在回环地址上监听一个固定端口，后续实例连接该端口
/// 发送 `show` 后立即退出，前一个实例收到消息即把窗口显示并聚焦。
///
/// 背景：应用「关闭窗口即最小化到托盘」（`AppSettings.closeToTray`）时进程仍在，
/// 用户再点一次图标 / 再跑一次 `flutter run`，就会多出一个进程（多份托盘图标、
/// 两条播放队列互相打架）。移动端没有该问题，直接放行。
///
/// 测试进程使用独立端口命名空间（45124），既不打扰用户正在使用的正式实例，
/// 又保证同一时间最多只有一个 integration_test 宿主进程存活。
class SingleInstance {
  SingleInstance._();

  /// 正式实例端口：Coriander Player 专用（非系统保留端口）
  static const int port = 45123;

  /// 测试实例端口：与正式实例隔离，测试进程之间仍互斥
  static const int testPort = 45124;

  static ServerSocket? _server;

  /// 是否是第一个实例。返回 false 时应立即退出进程。
  ///
  /// [onActivate] 在收到其它实例的激活请求时于主实例中回调（用于显示窗口）。
  /// [testMode] 为 true 时使用测试端口，并且不会去激活正式实例。
  static Future<bool> acquire({
    void Function()? onActivate,
    bool testMode = false,
  }) async {
    if (!PlatformHelper.isDesktop) return true;

    final listenPort = testMode ? testPort : port;

    if (await _tryBind(listenPort, onActivate)) return true;

    // 端口被占用：确认占用者是不是本应用的另一个实例（握手返回 `show`）
    final isRealInstance = await _probeExistingInstance(
      listenPort,
      notify: !testMode,
    );
    if (isRealInstance) {
      if (!testMode) return false;
      // 测试命名空间里若还挂着上一次 flutter test 的宿主进程，直接回收，
      // 避免每次测试都残留一个应用，也避免下次测试被自己的上一次挡住。
      await _reclaimStaleTestHost(listenPort);
      if (await _tryBind(listenPort, onActivate)) return true;
      LOGGER.w('[single-instance] 回收旧测试实例后仍无法绑定端口，降级放行');
      return true;
    }

    // 端口被无关进程占用：不要因此阻断启动，稍等重试一次，仍失败则降级放行
    LOGGER.w('[single-instance] 端口 $listenPort 被占用但握手失败，降级放行');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (await _tryBind(listenPort, onActivate)) return true;
    LOGGER.w('[single-instance] 端口 $listenPort 仍不可用，跳过单实例检查');
    return true;
  }

  static Future<bool> _tryBind(
    int listenPort,
    void Function()? onActivate,
  ) async {
    try {
      _server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        listenPort,
        shared: false,
      ).timeout(const Duration(seconds: 1));
    } on SocketException {
      return false;
    } catch (e) {
      LOGGER.w('[single-instance] bind 失败: $e');
      return false;
    }

    _server!.listen(
      (socket) {
        try {
          socket.add(utf8.encode('show'));
          socket.destroy();
        } catch (_) {}
        LOGGER.i('[single-instance] 收到其它实例的激活请求，显示主窗口');
        onActivate?.call();
      },
      onError: (e) => LOGGER.w('[single-instance] listener error: $e'),
    );

    LOGGER.i('[single-instance] 已取得单实例监听（端口 $listenPort）');
    return true;
  }

  /// 仅回收测试命名空间里的旧宿主进程；会校验进程可执行文件确实是本应用，
  /// 绝不误杀占用同一端口的其它程序。
  static Future<void> _reclaimStaleTestHost(int listenPort) async {
    try {
      final lsof = await Process.run(
        'lsof',
        ['-nP', '-iTCP:$listenPort', '-sTCP:LISTEN', '-t'],
      );
      final pids = (lsof.stdout as String)
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      for (final pid in pids) {
        final ps = await Process.run('ps', ['-p', pid, '-o', 'command=']);
        final cmd = (ps.stdout as String).trim();
        final isOurApp = cmd.contains('Coriander Player.app/Contents/MacOS/');
        if (!isOurApp) {
          LOGGER.w('[single-instance] 端口 $listenPort 被其它程序占用（pid=$pid），不回收');
          continue;
        }
        LOGGER.i('[single-instance] 回收残留测试实例 pid=$pid');
        await Process.run('kill', ['-9', pid]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
    } catch (e) {
      LOGGER.w('[single-instance] 回收旧测试实例失败: $e');
    }
  }

  /// 连接端口并等待对方回 `show`，用于区分「本应用实例」与「无关进程占端口」。
  static Future<bool> _probeExistingInstance(
    int listenPort, {
    required bool notify,
  }) async {
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        listenPort,
        timeout: const Duration(milliseconds: 800),
      );
      if (notify) socket.write('show');

      final reply = await socket
          .cast<List<int>>()
          .first
          .timeout(
            const Duration(milliseconds: 500),
            onTimeout: () => const <int>[],
          );
      socket.destroy();

      final ok = utf8.decode(reply, allowMalformed: true).trim() == 'show';
      if (ok && notify) {
        LOGGER.i('[single-instance] 已有实例在运行，已请求其显示窗口，本次退出');
      } else if (ok) {
        LOGGER.i('[single-instance] 检测到测试实例占用端口，准备回收旧宿主');
      }
      return ok;
    } catch (e) {
      LOGGER.w('[single-instance] 握手失败: $e');
      return false;
    }
  }
}
