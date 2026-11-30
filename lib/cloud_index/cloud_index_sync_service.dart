/// 网盘索引同步编排（主 Isolate 侧）。
///
/// 职责：
/// - 为每个连接启动 / 暂停 / 恢复 / 取消一次爬取 Isolate；
/// - 把爬取 Isolate 发回来的「目录子项批」按顺序交给 [CloudIndexStore] 落库
///   （sqflite 只能在主 Isolate 用，但每批是一个事务，单批几百行，毫秒级）；
/// - 维护每个连接的 [SyncViewState] 并以节流方式 notify UI；
/// - 启动时对「超过 [staleAfter] 没同步过」的连接自动触发一次。
///
/// 注意：这里只爬目录名/大小/时间，**不读音频标签**。读标签的是
/// "扫描到音乐库"（`CloudAudioPlayer.addCloudFolderToLibrary`），两者独立。
library;

import 'dart:async';
import 'dart:isolate';

import 'package:coriander_player/cloud_index/cloud_index_crawler.dart';
import 'package:coriander_player/cloud_index/cloud_index_models.dart';
import 'package:coriander_player/cloud_index/cloud_index_store.dart';
import 'package:coriander_player/cloud_service/cloud_connection.dart';
import 'package:coriander_player/cloud_service/cloud_service_manager.dart';
import 'package:coriander_player/utils.dart';
import 'package:flutter/foundation.dart';

class _RunningSync {
  final String connectionId;
  final int runId;
  final ReceivePort port;
  final BatchCounts counts = BatchCounts();
  final List<String> failedDirs = <String>[];
  Isolate? isolate;
  SendPort? commands;
  Future<void> chain = Future<void>.value();
  Timer? watchdog;
  DateTime lastMessageAt = DateTime.now();
  bool finishing = false;
  int dirsScanned = 0;
  int filesFound = 0;
  int audioFound = 0;
  bool cancelRequested = false;

  _RunningSync({
    required this.connectionId,
    required this.runId,
    required this.port,
  });
}

class CloudIndexSyncService extends ChangeNotifier {
  static CloudIndexSyncService? _instance;
  static CloudIndexSyncService get instance =>
      _instance ??= CloudIndexSyncService._();
  CloudIndexSyncService._();

  /// 上次成功同步距今超过这个时间，启动时自动同步一次
  static const staleAfter = Duration(hours: 6);

  /// 完成态在界面上停留多久
  static const resultLinger = Duration(seconds: 12);

  /// 多久没收到爬取 Isolate 的任何消息视为卡死
  static const _stallTimeout = Duration(seconds: 90);

  static const _notifyInterval = Duration(milliseconds: 250);

  final CloudIndexStore store = CloudIndexStore.instance;
  final _states = <String, SyncViewState>{};
  final _tasks = <String, _RunningSync>{};
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  SyncViewState stateOf(String connectionId) =>
      _states[connectionId] ?? SyncViewState.idle;

  bool isSyncing(String connectionId) => stateOf(connectionId).isRunning;

  bool get anySyncing => _tasks.isNotEmpty;

  /// 正在同步的连接 id（按启动顺序）
  Iterable<String> get syncingConnectionIds => _tasks.keys;

  /// 应用启动后调用：初始化索引库，并对过期连接自动同步
  Future<void> start() async {
    await store.init();
    try {
      await autoSyncIfStale();
    } catch (e) {
      LOGGER.w('[CloudIndexSync] auto sync failed: $e');
    }
  }

  Future<void> autoSyncIfStale() async {
    await store.init();
    final manager = CloudServiceManager.instance;
    await manager.ready;
    for (final c in manager.connections) {
      if (!c.isActive || c.type != CloudServiceType.webdav) continue;
      if (_tasks.containsKey(c.id)) continue;
      final state = await store.getConnectionState(c.id);
      final last = state.lastSuccessAt;
      if (last == null ||
          DateTime.now().difference(last) > staleAfter ||
          state.audioCountInDb == 0) {
        unawaited(sync(c));
      }
    }
  }

  /// 手动触发（连接页菜单 / 设置页按钮）
  Future<void> syncNow(CloudConnection connection) => sync(connection);

  /// 新增或编辑连接后调用：配置变了就清掉旧索引，并立即同步一次
  void onConnectionUpserted(CloudConnection connection,
      {bool configChanged = false}) {
    if (connection.type != CloudServiceType.webdav) return;
    unawaited(() async {
      try {
        await store.init();
        if (configChanged) {
          await _cancelInternal(connection.id);
          await store.invalidateConnection(connection.id);
        }
        await sync(connection);
      } catch (e) {
        LOGGER.w('[CloudIndexSync] onConnectionUpserted failed: $e');
      }
    }());
  }

  /// 删除连接后调用：取消同步并清掉索引
  void onConnectionRemoved(String connectionId) {
    unawaited(() async {
      try {
        await _cancelInternal(connectionId);
        await store.init();
        await store.removeConnection(connectionId);
      } catch (e) {
        LOGGER.w('[CloudIndexSync] onConnectionRemoved failed: $e');
      }
    }());
  }

  // ───────────────────────── 控制 ─────────────────────────

  void pause(String connectionId) {
    final task = _tasks[connectionId];
    if (task == null) return;
    task.commands?.send(SyncCommand.pause);
    final s = _states[connectionId];
    if (s != null && s.isRunning) {
      _states[connectionId] = s.copyWith(phase: SyncPhase.paused);
      notifyListeners();
    }
  }

  void resume(String connectionId) {
    final task = _tasks[connectionId];
    if (task == null) return;
    task.commands?.send(SyncCommand.resume);
    final s = _states[connectionId];
    if (s != null && s.isRunning) {
      _states[connectionId] = s.copyWith(phase: SyncPhase.running);
      notifyListeners();
    }
  }

  /// 用户点 × 关闭完成态提示
  void dismissResult(String connectionId) {
    final s = _states[connectionId];
    if (s != null && !s.isRunning) {
      _states[connectionId] = SyncViewState.idle;
      notifyListeners();
    }
  }

  void cancel(String connectionId) {
    final task = _tasks[connectionId];
    if (task == null) return;
    task.cancelRequested = true;
    task.commands?.send(SyncCommand.cancel);
    // 给爬取 Isolate 最多 5 秒收尾，超时直接杀
    Future<void>.delayed(const Duration(seconds: 5), () {
      if (_tasks[connectionId] == task && !task.finishing) {
        task.isolate?.kill(priority: Isolate.immediate);
        _finalize(
            task,
            SyncFinished(
              dirsScanned: task.dirsScanned,
              filesFound: task.filesFound,
              audioFound: task.audioFound,
              failedDirs: const [],
              cancelled: true,
            ));
      }
    });
  }

  Future<void> _cancelInternal(String connectionId) async {
    final task = _tasks[connectionId];
    if (task == null) return;
    cancel(connectionId);
    final deadline = DateTime.now().add(const Duration(seconds: 6));
    while (_tasks[connectionId] != null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  // ───────────────────────── 一次同步 ─────────────────────────

  Future<void> sync(CloudConnection connection) async {
    if (connection.type != CloudServiceType.webdav) return;
    if (_tasks.containsKey(connection.id)) return;
    await store.init();

    final runId = await store.beginRun(connection.id);
    if (runId == null) {
      _states[connection.id] = SyncViewState(
        phase: SyncPhase.error,
        startedAt: DateTime.now(),
        finishedAt: DateTime.now(),
        message: '索引库不可用',
      );
      notifyListeners();
      return;
    }

    final port = ReceivePort();
    final task =
        _RunningSync(connectionId: connection.id, runId: runId, port: port);
    _tasks[connection.id] = task;
    _states[connection.id] = SyncViewState(
      phase: SyncPhase.running,
      startedAt: DateTime.now(),
    );
    notifyListeners();

    port.listen((msg) => _onMessage(task, msg),
        onError: (Object e) => _onFatal(task, '$e'));

    task.watchdog = Timer.periodic(const Duration(seconds: 10), (_) {
      if (task.finishing) return;
      if (DateTime.now().difference(task.lastMessageAt) > _stallTimeout) {
        LOGGER.e(
            '[CloudIndexSync] ${connection.id} 爬取 Isolate ${_stallTimeout.inSeconds}s 无响应，终止');
        task.isolate?.kill(priority: Isolate.immediate);
        _onFatal(task, '同步超时：${_stallTimeout.inSeconds} 秒无响应');
      }
    });

    try {
      final state = await store.getConnectionState(connection.id);
      task.isolate = await Isolate.spawn(
        crawlerEntry,
        SyncRequest(
          connectionId: connection.id,
          serverUrl: connection.serverUrl,
          username: connection.username,
          password: connection.password,
          messages: port.sendPort,
          tryDepthInfinity: state.depthInfinity != false,
        ),
        onError: port.sendPort,
        onExit: port.sendPort,
        errorsAreFatal: true,
      );
    } catch (e) {
      _onFatal(task, '无法启动同步 Isolate: $e');
    }
  }

  void _onMessage(_RunningSync task, Object? msg) {
    task.lastMessageAt = DateTime.now();
    final id = task.connectionId;

    if (msg is List) {
      // Isolate.onError: [error, stackTrace]
      _onFatal(task, '爬取 Isolate 异常: ${msg.isEmpty ? '' : msg.first}');
      return;
    }
    if (msg == null) {
      // Isolate.onExit：正常结束时我们已经处理过 SyncFinished；这里兜底
      if (!task.finishing) {
        _finalize(
            task,
            SyncFinished(
              dirsScanned: task.dirsScanned,
              filesFound: task.filesFound,
              audioFound: task.audioFound,
              failedDirs: task.failedDirs,
              cancelled: task.cancelRequested,
            ));
      }
      return;
    }

    switch (msg) {
      case SyncReady():
        task.commands = msg.commands;
        if (task.cancelRequested) msg.commands.send(SyncCommand.cancel);
        break;

      case SyncProgress():
        task.dirsScanned = msg.dirsScanned;
        task.filesFound = msg.filesFound;
        task.audioFound = msg.audioFound;
        final s = _states[id];
        if (s == null || !s.isRunning) break;
        _states[id] = s.copyWith(
          dirsScanned: msg.dirsScanned,
          dirsQueued: msg.dirsQueued,
          audioFound: msg.audioFound,
          currentPath: msg.currentPath,
        );
        _notifyThrottled();
        break;

      case SyncDirFailed():
        task.failedDirs.add(msg.path);
        LOGGER.w('[CloudIndexSync] 目录列举失败: ${msg.path} (${msg.error})');
        break;

      case SyncDirBatch():
        task.chain = task.chain.then((_) async {
          try {
            final c = await store.applyDirectoryBatch(
              runId: task.runId,
              connectionId: id,
              batch: msg,
            );
            task.counts.added += c.added;
            task.counts.changed += c.changed;
            task.counts.removed += c.removed;
          } catch (e) {
            LOGGER.e('[CloudIndexSync] 写入索引失败 (${msg.parentPath}): $e');
          }
        });
        break;

      case SyncFinished():
        _finalize(task, msg);
        break;

      default:
        break;
    }
  }

  void _onFatal(_RunningSync task, String error) {
    if (task.finishing) return;
    LOGGER.e('[CloudIndexSync] fatal: $error');
    task.isolate?.kill(priority: Isolate.immediate);
    _finalize(
      task,
      SyncFinished(
        dirsScanned: task.dirsScanned,
        filesFound: task.filesFound,
        audioFound: task.audioFound,
        failedDirs: task.failedDirs,
        error: error,
      ),
    );
  }

  Future<void> _finalize(_RunningSync task, SyncFinished result) async {
    if (task.finishing) return;
    task.finishing = true;
    final id = task.connectionId;
    task.watchdog?.cancel();

    // 等所有已收到的批次落库
    await task.chain;

    String status;
    String message;
    SyncPhase phase;
    try {
      if (result.cancelled) {
        status = 'cancelled';
        message = '已取消';
        phase = SyncPhase.done;
      } else if (result.error != null) {
        status = 'error';
        message = '同步失败：${result.error}';
        phase = SyncPhase.error;
      } else {
        status = result.failedDirs.isEmpty ? 'ok' : 'partial';
        final removed = await store.sweep(
          runId: task.runId,
          connectionId: id,
          excludeDirs: result.failedDirs,
        );
        task.counts.removed += removed;
        final parts = <String>[
          if (task.counts.added > 0) '新增 ${task.counts.added}',
          if (task.counts.removed > 0) '移除 ${task.counts.removed}',
          if (task.counts.changed > 0) '更新 ${task.counts.changed}',
        ];
        message = parts.isEmpty ? '索引已是最新' : parts.join(' · ');
        if (status == 'partial') {
          message += '（${result.failedDirs.length} 个目录未能读取）';
        }
        phase = SyncPhase.done;
      }
      await store.finishRun(
        runId: task.runId,
        connectionId: id,
        status: status,
        dirs: result.dirsScanned,
        files: result.filesFound,
        audios: result.audioFound,
        counts: task.counts,
        failedDirs: result.failedDirs.length,
        error: result.error,
      );
    } catch (e) {
      LOGGER.e('[CloudIndexSync] finalize failed: $e');
      status = 'error';
      message = '同步失败：$e';
      phase = SyncPhase.error;
    }

    // 成功后把连接的 lastSync 更新一下（连接列表上显示）
    if (status == 'ok' || status == 'partial') {
      try {
        final manager = CloudServiceManager.instance;
        final conn = manager.getConnection(id);
        if (conn != null) {
          await manager
              .updateConnection(conn.copyWith(lastSync: DateTime.now()));
        }
      } catch (_) {}
    }
    if (result.depthInfinityWorks != null && !result.cancelled) {
      try {
        await store.setDepthInfinity(id, result.depthInfinityWorks!);
      } catch (_) {}
    }

    task.port.close();
    task.isolate?.kill(priority: Isolate.immediate);
    _tasks.remove(id);
    final s = _states[id];
    _states[id] = SyncViewState(
      phase: phase,
      dirsScanned: result.dirsScanned,
      dirsQueued: 0,
      audioFound: result.audioFound,
      currentPath: '',
      startedAt: s?.startedAt,
      finishedAt: DateTime.now(),
      message: message,
    );
    notifyListeners();
    LOGGER.i('[CloudIndexSync] $id 同步结束: $status, dirs=${result.dirsScanned}, '
        'audios=${result.audioFound}, +${task.counts.added} -${task.counts.removed} '
        '~${task.counts.changed}');

    // 完成态在界面停留一会儿后回到 idle
    Future<void>.delayed(resultLinger, () {
      final cur = _states[id];
      if (cur != null && !cur.isRunning && cur.finishedAt != null) {
        _states[id] = SyncViewState.idle;
        notifyListeners();
      }
    });
  }

  void _notifyThrottled() {
    final now = DateTime.now();
    if (now.difference(_lastNotify) < _notifyInterval) return;
    _lastNotify = now;
    notifyListeners();
  }
}
