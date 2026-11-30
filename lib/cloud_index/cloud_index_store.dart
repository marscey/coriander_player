/// 网盘索引的本地存储（SQLite）。
///
/// 三张表：
/// - `entries`          索引本体：每个连接下所有目录 + 音频文件，主键 (connection_id, path)
/// - `sync_runs`        每次同步一条记录（"索引版本 / 快照"），保留最近 N 次
/// - `connection_state` 每个连接的汇总：上次成功同步时间、文件/目录数
///
/// 增量策略是 mark-and-sweep：同步开始时分配 runId，本次爬到的行都写上
/// `seen_run = runId`；同步成功结束后，`seen_run < runId` 的行就是在网盘上
/// 已被删除 / 改名的，统一清掉。中途取消不清理，留给下一次。
///
/// 另外维护一份「全部音频条目」的内存镜像，搜索直接扫内存，不碰数据库。
library;

import 'dart:async';
import 'dart:io';

import 'package:coriander_player/app_storage.dart';
import 'package:coriander_player/cloud_index/cloud_index_models.dart';
import 'package:coriander_player/utils.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class BatchCounts {
  int added = 0;
  int changed = 0;
  int removed = 0;
}

class SyncRunRecord {
  final int id;
  final String connectionId;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final String status; // running | ok | partial | cancelled | error
  final int dirs;
  final int files;
  final int audios;
  final int added;
  final int removed;
  final int changed;
  final int failedDirs;
  final String? error;

  const SyncRunRecord({
    required this.id,
    required this.connectionId,
    required this.startedAt,
    this.finishedAt,
    required this.status,
    required this.dirs,
    required this.files,
    required this.audios,
    required this.added,
    required this.removed,
    required this.changed,
    required this.failedDirs,
    this.error,
  });

  Duration? get duration => finishedAt?.difference(startedAt);

  factory SyncRunRecord.fromRow(Map<String, Object?> r) => SyncRunRecord(
        id: r['id'] as int,
        connectionId: r['connection_id'] as String,
        startedAt: DateTime.fromMillisecondsSinceEpoch(r['started_at'] as int),
        finishedAt: r['finished_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r['finished_at'] as int),
        status: r['status'] as String,
        dirs: r['dirs'] as int? ?? 0,
        files: r['files'] as int? ?? 0,
        audios: r['audios'] as int? ?? 0,
        added: r['added'] as int? ?? 0,
        removed: r['removed'] as int? ?? 0,
        changed: r['changed'] as int? ?? 0,
        failedDirs: r['failed_dirs'] as int? ?? 0,
        error: r['error'] as String?,
      );
}

class ConnectionIndexState {
  final String connectionId;
  final DateTime? lastSuccessAt;
  final DateTime? lastAttemptAt;
  final int dirs;
  final int files;
  final int audios;
  final int audioCountInDb;

  /// null = 未知；true = 服务端支持 `Depth: infinity`；false = 不支持，下次直接跳过探测
  final bool? depthInfinity;

  const ConnectionIndexState({
    required this.connectionId,
    this.lastSuccessAt,
    this.lastAttemptAt,
    this.dirs = 0,
    this.files = 0,
    this.audios = 0,
    this.audioCountInDb = 0,
    this.depthInfinity,
  });

  bool get hasIndex => audioCountInDb > 0 || dirs > 0;
}

class CloudIndexStore {
  static const _dbName = 'cloud_index.db';
  static const _dbVersion = 3;
  static const keepRunsPerConnection = 10;

  static CloudIndexStore? _instance;
  static CloudIndexStore get instance => _instance ??= CloudIndexStore._();
  CloudIndexStore._();

  Database? _db;
  Future<void>? _initing;

  /// 全部音频条目的内存镜像（所有连接），搜索用
  List<IndexEntry> _audioEntries = const [];
  List<IndexEntry> get audioEntries => _audioEntries;

  Future<void> init() {
    return _initing ??= _init();
  }

  Future<void> _init() async {
    try {
      final dir = await getAppDataDir();
      final path = p.join(dir.path, _dbName);
      // 注意：不要在 onConfigure 里执行会返回结果行的 PRAGMA（如 journal_mode=WAL），
      // sqflite 的 iOS 实现会抛 "not an error" 导致整库打不开。
      // 重试：上一次进程被系统强杀时，WAL/SHM 侧文件可能留着脏锁，
      // sqflite 在 iOS 上会以 "not an error" 直接失败，导致本次启动索引整个停用，
      // 表现为每次进目录都要重新拉 WebDAV。清侧文件再开通常就好了。
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          _db = await openDatabase(
            path,
            version: _dbVersion,
            onUpgrade: _onUpgrade,
            onCreate: _onCreate,
          );
          break;
        } catch (e) {
          if (attempt == 2) rethrow;
          LOGGER
              .w('[CloudIndexStore] open failed (attempt ${attempt + 1}): $e');
          await _clearWalSidecars(path);
          await Future.delayed(const Duration(milliseconds: 250));
        }
      }
      LOGGER.i('[CloudIndexStore] opened $path');
      await reloadAudioEntries();
    } catch (e, st) {
      LOGGER.e('[CloudIndexStore] 打开索引库失败，索引功能停用: $e', stackTrace: st);
      _db = null;
      _initing = null;
    }
  }

  /// 清掉 SQLite 的 WAL 附属文件。索引本身是可重建的缓存，
  /// 丢掉未落盘的最近写入远比"整库打不开"划算。
  Future<void> _clearWalSidecars(String path) async {
    for (final suffix in ['-wal', '-shm']) {
      try {
        final f = File('$path$suffix');
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
          'ALTER TABLE connection_state ADD COLUMN depth_infinity INTEGER');
    }
    if (oldVersion < 3) {
      // 标签层：播放过的歌曲把读到的标题/艺术家/专辑/时长写回，搜索直接显示
      await db.execute('ALTER TABLE entries ADD COLUMN title TEXT');
      await db.execute('ALTER TABLE entries ADD COLUMN artist TEXT');
      await db.execute('ALTER TABLE entries ADD COLUMN album TEXT');
      await db.execute(
          'ALTER TABLE entries ADD COLUMN duration INTEGER NOT NULL DEFAULT 0');
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
CREATE TABLE entries (
  connection_id TEXT NOT NULL,
  path TEXT NOT NULL,
  parent_path TEXT NOT NULL,
  name TEXT NOT NULL,
  is_dir INTEGER NOT NULL,
  is_audio INTEGER NOT NULL,
  size INTEGER NOT NULL DEFAULT 0,
  mtime INTEGER NOT NULL DEFAULT 0,
  etag TEXT,
  seen_run INTEGER NOT NULL DEFAULT 0,
  title TEXT,
  artist TEXT,
  album TEXT,
  duration INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (connection_id, path)
)''');
    await db.execute(
        'CREATE INDEX idx_entries_parent ON entries(connection_id, parent_path)');
    await db.execute(
        'CREATE INDEX idx_entries_audio ON entries(connection_id, is_audio)');
    await db.execute('''
CREATE TABLE sync_runs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  connection_id TEXT NOT NULL,
  started_at INTEGER NOT NULL,
  finished_at INTEGER,
  status TEXT NOT NULL,
  dirs INTEGER NOT NULL DEFAULT 0,
  files INTEGER NOT NULL DEFAULT 0,
  audios INTEGER NOT NULL DEFAULT 0,
  added INTEGER NOT NULL DEFAULT 0,
  removed INTEGER NOT NULL DEFAULT 0,
  changed INTEGER NOT NULL DEFAULT 0,
  failed_dirs INTEGER NOT NULL DEFAULT 0,
  error TEXT
)''');
    await db.execute(
        'CREATE INDEX idx_runs_conn ON sync_runs(connection_id, id DESC)');
    await db.execute('''
CREATE TABLE connection_state (
  connection_id TEXT PRIMARY KEY,
  last_success_at INTEGER,
  last_attempt_at INTEGER,
  dirs INTEGER NOT NULL DEFAULT 0,
  files INTEGER NOT NULL DEFAULT 0,
  audios INTEGER NOT NULL DEFAULT 0,
  depth_infinity INTEGER
)''');
  }

  Database? get _database => _db;

  // ───────────────────────── 查询 ─────────────────────────

  /// 内存镜像里搜索音频：文件名优先，其次路径，最后标签（播放过补全的）。
  List<IndexEntry> searchAudio(String query, {int limit = 150}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final byName = <IndexEntry>[];
    final byPath = <IndexEntry>[];
    final byTag = <IndexEntry>[];
    for (final e in _audioEntries) {
      if (e.name.toLowerCase().contains(q)) {
        byName.add(e);
      } else if (e.path.toLowerCase().contains(q)) {
        byPath.add(e);
      } else if (e.hasTag &&
          (e.title.toLowerCase().contains(q) ||
              e.artist.toLowerCase().contains(q) ||
              e.album.toLowerCase().contains(q))) {
        byTag.add(e);
      }
    }
    int cmp(IndexEntry a, IndexEntry b) => a.path.compareTo(b.path);
    byName.sort(cmp);
    byPath.sort(cmp);
    byTag.sort(cmp);
    final out = <IndexEntry>[...byName, ...byPath, ...byTag];
    if (out.length > limit) out.removeRange(limit, out.length);
    return out;
  }

  /// 把播放时读到的标签写回索引（文件指纹没变时，后续同步不会覆盖这几列）。
  Future<void> updateAudioTags(
    String connectionId,
    String path, {
    required String title,
    required String artist,
    required String album,
    required int durationMs,
  }) async {
    final db = _database;
    if (db == null) return;
    try {
      await db.update(
        'entries',
        {
          'title': title,
          'artist': artist,
          'album': album,
          'duration': durationMs,
        },
        where: 'connection_id = ? AND path = ? AND is_audio = 1',
        whereArgs: [connectionId, path],
      );
    } catch (e) {
      LOGGER.w('[CloudIndexStore] updateAudioTags failed: $e');
    }
    // 同步内存镜像，搜索立刻能看到
    final idx = _audioEntries
        .indexWhere((e) => e.connectionId == connectionId && e.path == path);
    if (idx >= 0) {
      final list = List<IndexEntry>.of(_audioEntries);
      list[idx] = list[idx].copyWithTags(
          title: title, artist: artist, album: album, durationMs: durationMs);
      _audioEntries = list;
    }
  }

  Future<void> reloadAudioEntries() async {
    final db = _database;
    if (db == null) return;
    try {
      final rows = await db.query(
        'entries',
        where: 'is_audio = 1',
        orderBy: 'connection_id, path',
      );
      _audioEntries = rows.map(IndexEntry.fromRow).toList(growable: false);
      LOGGER.i(
          '[CloudIndexStore] audio entries in memory: ${_audioEntries.length}');
    } catch (e) {
      LOGGER.e('[CloudIndexStore] reloadAudioEntries failed: $e');
    }
  }

  Future<ConnectionIndexState> getConnectionState(String connectionId) async {
    final db = _db;
    if (db == null) return ConnectionIndexState(connectionId: connectionId);
    final rows = await db.query(
      'connection_state',
      where: 'connection_id = ?',
      whereArgs: [connectionId],
      limit: 1,
    );
    final audioCount = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM entries WHERE connection_id = ? AND is_audio = 1',
      [connectionId],
    ));
    if (rows.isEmpty) {
      return ConnectionIndexState(
        connectionId: connectionId,
        audioCountInDb: audioCount ?? 0,
      );
    }
    final r = rows.first;
    final di = r['depth_infinity'];
    return ConnectionIndexState(
      connectionId: connectionId,
      lastSuccessAt: r['last_success_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(r['last_success_at'] as int),
      lastAttemptAt: r['last_attempt_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(r['last_attempt_at'] as int),
      dirs: r['dirs'] as int? ?? 0,
      files: r['files'] as int? ?? 0,
      audios: r['audios'] as int? ?? 0,
      audioCountInDb: audioCount ?? 0,
      depthInfinity: di == null ? null : di == 1,
    );
  }

  /// 记录该连接是否支持 `Depth: infinity`
  Future<void> setDepthInfinity(String connectionId, bool supported) async {
    final db = _database;
    if (db == null) return;
    await db.rawInsert(
      'INSERT INTO connection_state(connection_id, depth_infinity) VALUES(?, ?) '
      'ON CONFLICT(connection_id) DO UPDATE SET depth_infinity = excluded.depth_infinity',
      [connectionId, supported ? 1 : 0],
    );
  }

  Future<List<SyncRunRecord>> getRuns(String connectionId,
      {int limit = 10}) async {
    final db = _database;
    if (db == null) return const [];
    final rows = await db.query(
      'sync_runs',
      where: 'connection_id = ?',
      whereArgs: [connectionId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(SyncRunRecord.fromRow).toList(growable: false);
  }

  /// 所有连接的音频条目总数（设置页摘要用）
  int get totalAudioCount => _audioEntries.length;

  // ───────────────────────── 写入（一次同步） ─────────────────────────

  Future<int?> beginRun(String connectionId) async {
    final db = _database;
    if (db == null) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await db.insert('sync_runs', {
      'connection_id': connectionId,
      'started_at': now,
      'status': 'running',
    });
    await db.rawInsert(
      'INSERT INTO connection_state(connection_id, last_attempt_at) VALUES(?, ?) '
      'ON CONFLICT(connection_id) DO UPDATE SET last_attempt_at = excluded.last_attempt_at',
      [connectionId, now],
    );
    return id;
  }

  /// 应用一个目录的完整子项列表：该目录下不在新列表里的旧条目删除，
  /// 新条目插入，指纹变化的更新，没变的只刷 seen_run。
  Future<BatchCounts> applyDirectoryBatch({
    required int runId,
    required String connectionId,
    required SyncDirBatch batch,
  }) async {
    final counts = BatchCounts();
    final db = _database;
    if (db == null) return counts;

    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'entries',
        columns: ['path', 'is_dir', 'is_audio', 'size', 'mtime', 'etag'],
        where: 'connection_id = ? AND parent_path = ?',
        whereArgs: [connectionId, batch.parentPath],
      );
      final existing = <String, Map<String, Object?>>{
        for (final r in existingRows) r['path'] as String: r,
      };
      final fresh = {for (final e in batch.entries) e.path};

      final sqlBatch = txn.batch();
      for (final oldPath in existing.keys) {
        if (!fresh.contains(oldPath)) {
          sqlBatch.delete(
            'entries',
            where: 'connection_id = ? AND path = ?',
            whereArgs: [connectionId, oldPath],
          );
          counts.removed++;
        }
      }
      for (final e in batch.entries) {
        final old = existing[e.path];
        if (old == null) {
          counts.added++;
          sqlBatch.insert(
            'entries',
            e.toMap(connectionId, runId),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } else {
          final changed = (old['is_dir'] as int? ?? 0) != (e.isDir ? 1 : 0) ||
              (old['is_audio'] as int? ?? 0) != (e.isAudio ? 1 : 0) ||
              (old['size'] as int? ?? 0) != e.size ||
              (old['mtime'] as int? ?? 0) != e.mtimeMs ||
              (old['etag'] as String?) != e.etag;
          if (changed) {
            counts.changed++;
            sqlBatch.insert(
              'entries',
              e.toMap(connectionId, runId),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          } else {
            sqlBatch.update(
              'entries',
              {'seen_run': runId},
              where: 'connection_id = ? AND path = ?',
              whereArgs: [connectionId, e.path],
            );
          }
        }
      }
      await sqlBatch.commit(noResult: true);
    });
    return counts;
  }

  /// 清掉本次没再看到的条目。[excludeDirs] 下的子树跳过（那些目录列举失败，
  /// 不能判定为已删除）。返回清理条数。
  Future<int> sweep({
    required int runId,
    required String connectionId,
    List<String> excludeDirs = const [],
  }) async {
    final db = _database;
    if (db == null) return 0;
    final where = StringBuffer('connection_id = ? AND seen_run < ?');
    final args = <Object?>[connectionId, runId];
    for (final dir in excludeDirs.take(60)) {
      final esc = _escapeLike(dir);
      where.write(' AND path != ? AND path NOT LIKE ? ESCAPE \'\\\'');
      args
        ..add(dir)
        ..add('$esc/%');
    }
    return db.delete('entries', where: where.toString(), whereArgs: args);
  }

  Future<void> finishRun({
    required int runId,
    required String connectionId,
    required String status,
    required int dirs,
    required int files,
    required int audios,
    required BatchCounts counts,
    int failedDirs = 0,
    String? error,
  }) async {
    final db = _database;
    if (db == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'sync_runs',
      {
        'finished_at': now,
        'status': status,
        'dirs': dirs,
        'files': files,
        'audios': audios,
        'added': counts.added,
        'removed': counts.removed,
        'changed': counts.changed,
        'failed_dirs': failedDirs,
        'error': error,
      },
      where: 'id = ?',
      whereArgs: [runId],
    );
    if (status == 'ok' || status == 'partial') {
      await db.rawInsert(
        'INSERT INTO connection_state(connection_id, last_success_at, last_attempt_at, dirs, files, audios) '
        'VALUES(?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(connection_id) DO UPDATE SET last_success_at = excluded.last_success_at, '
        'last_attempt_at = excluded.last_attempt_at, dirs = excluded.dirs, '
        'files = excluded.files, audios = excluded.audios',
        [connectionId, now, now, dirs, files, audios],
      );
    }
    // 只保留最近 N 条"版本"，更早的清掉
    await db.rawDelete(
      'DELETE FROM sync_runs WHERE connection_id = ? AND id NOT IN '
      '(SELECT id FROM sync_runs WHERE connection_id = ? ORDER BY id DESC LIMIT ?)',
      [connectionId, connectionId, keepRunsPerConnection],
    );
    await reloadAudioEntries();
  }

  Future<void> removeConnection(String connectionId) async {
    final db = _database;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.delete('entries',
          where: 'connection_id = ?', whereArgs: [connectionId]);
      await txn.delete('sync_runs',
          where: 'connection_id = ?', whereArgs: [connectionId]);
      await txn.delete('connection_state',
          where: 'connection_id = ?', whereArgs: [connectionId]);
    });
    await reloadAudioEntries();
  }

  /// 连接配置（地址/账号）变了，旧索引的 path 口径可能不同，整体清掉重头来
  Future<void> invalidateConnection(String connectionId) =>
      removeConnection(connectionId);

  static String _escapeLike(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
}

/// 供 UI 使用的只读视图模型：一次同步的进度 / 结果。
enum SyncPhase { idle, running, paused, done, error }

class SyncViewState {
  final SyncPhase phase;
  final int dirsScanned;
  final int dirsQueued;
  final int audioFound;
  final String currentPath;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? message;

  const SyncViewState({
    this.phase = SyncPhase.idle,
    this.dirsScanned = 0,
    this.dirsQueued = 0,
    this.audioFound = 0,
    this.currentPath = '',
    this.startedAt,
    this.finishedAt,
    this.message,
  });

  bool get isRunning => phase == SyncPhase.running || phase == SyncPhase.paused;

  static const idle = SyncViewState(startedAt: null);

  SyncViewState copyWith({
    SyncPhase? phase,
    int? dirsScanned,
    int? dirsQueued,
    int? audioFound,
    String? currentPath,
    DateTime? finishedAt,
    String? message,
  }) =>
      SyncViewState(
        phase: phase ?? this.phase,
        dirsScanned: dirsScanned ?? this.dirsScanned,
        dirsQueued: dirsQueued ?? this.dirsQueued,
        audioFound: audioFound ?? this.audioFound,
        currentPath: currentPath ?? this.currentPath,
        startedAt: startedAt,
        finishedAt: finishedAt ?? this.finishedAt,
        message: message ?? this.message,
      );
}
