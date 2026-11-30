import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/cloud_index/cloud_index_store.dart';
import 'package:coriander_player/cloud_index/cloud_index_sync_service.dart';
import 'package:coriander_player/cloud_service/cloud_connection.dart';
import 'package:coriander_player/cloud_service/cloud_service_manager.dart';
import 'package:coriander_player/component/settings_tile.dart';
import 'package:coriander_player/glass_theme/glass_controls.dart';
import 'package:coriander_player/glass_theme/glass_dialog.dart';
import 'package:coriander_player/page/cloud_service/cloud_index_sync_banner.dart'
    show formatRelativeTime, formatDurationShort;
import 'package:flutter/material.dart';
import 'package:coriander_player/glass_theme/app_dialog.dart';
import 'package:flutter/cupertino.dart';

/// 设置 → 网盘索引：每个连接的索引版本（上次同步时间 / 规模），
/// 可手动触发同步，并保留最近几次同步记录（快照）。
class CloudIndexSettings extends StatelessWidget {
  const CloudIndexSettings({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      description: "网盘索引",
      subtitle: "后台同步网盘目录，用于全局搜索",
      action: FilledButton.icon(
        icon:
            const Icon(CupertinoIcons.arrow_2_circlepath_circle_fill, fill: 1),
        label: const Text("同步管理"),
        onPressed: () => showGlassAwareDialog(
          context: context,
          builder: (_) => const _CloudIndexDialog(),
        ),
      ),
    );
  }
}

class _CloudIndexDialog extends StatefulWidget {
  const _CloudIndexDialog();

  @override
  State<_CloudIndexDialog> createState() => _CloudIndexDialogState();
}

class _CloudIndexDialogState extends State<_CloudIndexDialog> {
  final _svc = CloudIndexSyncService.instance;
  final _store = CloudIndexStore.instance;

  Map<String, ConnectionIndexState> _states = {};
  Map<String, List<SyncRunRecord>> _runs = {};
  bool _loading = true;
  bool _wasSyncing = false;

  @override
  void initState() {
    super.initState();
    _svc.addListener(_onSyncChanged);
    _load();
  }

  @override
  void dispose() {
    _svc.removeListener(_onSyncChanged);
    super.dispose();
  }

  void _onSyncChanged() {
    final syncing = _svc.anySyncing;
    if (syncing != _wasSyncing) {
      _wasSyncing = syncing;
      if (!syncing) _load();
    }
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      await _store.init();
      final manager = CloudServiceManager.instance;
      final states = <String, ConnectionIndexState>{};
      final runs = <String, List<SyncRunRecord>>{};
      for (final c in manager.connections) {
        states[c.id] = await _store.getConnectionState(c.id);
        runs[c.id] = await _store.getRuns(c.id, limit: 5);
      }
      if (!mounted) return;
      setState(() {
        _states = states;
        _runs = runs;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final useGlass = AppPreference.instance.glassActive;
    final manager = CloudServiceManager.instance;
    final connections = manager.connections;

    final header = Row(
      children: [
        Icon(CupertinoIcons.arrow_2_circlepath_circle_fill,
            fill: 1, color: scheme.primary),
        const SizedBox(width: 8.0),
        Text(
          "网盘索引",
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 18.0,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );

    Widget body;
    if (_loading) {
      body = const Center(child: AppSpinner());
    } else if (connections.isEmpty) {
      body = Center(
        child: Text(
          "还没有云服务连接",
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
        ),
      );
    } else {
      body = ListView.separated(
        shrinkWrap: true,
        itemCount: connections.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14.0),
        itemBuilder: (context, i) => _buildConnection(
          context,
          connections[i],
          _states[connections[i].id],
          _runs[connections[i].id] ?? const [],
        ),
      );
    }

    if (useGlass) {
      return GlassDialog(
        titleWidget: header,
        width: 560.0,
        height: 520.0,
        actions: [
          GlassDialogButton(
            label: "全部同步",
            icon: CupertinoIcons.arrow_2_circlepath_circle_fill,
            onTap: () {
              for (final c in connections) {
                if (!_svc.isSyncing(c.id)) _svc.syncNow(c);
              }
            },
          ),
          GlassDialogButton(
            label: "关闭",
            onTap: () => Navigator.pop(context),
          ),
        ],
        child: body,
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(24.0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
      child: SizedBox(
        width: 560.0,
        height: 520.0,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const SizedBox(height: 12.0),
              Expanded(child: body),
              const SizedBox(height: 8.0),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: _svc.anySyncing
                        ? null
                        : () {
                            for (final c in connections) {
                              if (!_svc.isSyncing(c.id)) _svc.syncNow(c);
                            }
                          },
                    icon: const Icon(
                        CupertinoIcons.arrow_2_circlepath_circle_fill,
                        fill: 1,
                        size: 18),
                    label: const Text("全部同步"),
                  ),
                  const SizedBox(width: 8.0),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("关闭"),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnection(
    BuildContext context,
    CloudConnection connection,
    ConnectionIndexState? state,
    List<SyncRunRecord> runs,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final sync = _svc.stateOf(connection.id);
    final name = connection.displayName ?? connection.name;

    final String summary;
    if (sync.isRunning) {
      summary = sync.phase == SyncPhase.paused
          ? '已暂停 · 已扫描 ${sync.dirsScanned} 个目录 · 发现 ${sync.audioFound} 首'
          : '正在同步 · 已扫描 ${sync.dirsScanned} 个目录 · 发现 ${sync.audioFound} 首';
    } else if (state != null && state.hasIndex) {
      summary = '索引 ${state.audioCountInDb} 首音频 · ${state.dirs} 个目录 · '
          '${formatRelativeTime(state.lastSuccessAt)}同步';
    } else if (state != null && state.lastAttemptAt != null) {
      summary = '尚无索引 · 上次尝试 ${formatRelativeTime(state.lastAttemptAt)}';
    } else {
      summary = '尚未建立索引';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3.0),
                  Text(
                    summary,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            _buildSyncButton(context, connection, sync),
          ],
        ),
        if (sync.isRunning) ...[
          const SizedBox(height: 8.0),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              minHeight: 4,
              value: (sync.dirsScanned + sync.dirsQueued) == 0
                  ? null
                  : (sync.dirsScanned / (sync.dirsScanned + sync.dirsQueued))
                      .clamp(0.0, 1.0),
              backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
            ),
          ),
        ] else if (sync.finishedAt != null && sync.message != null) ...[
          const SizedBox(height: 6.0),
          Text(
            sync.message!,
            style: TextStyle(
              color:
                  sync.phase == SyncPhase.error ? scheme.error : scheme.primary,
              fontSize: 12.5,
            ),
          ),
        ],
        const SizedBox(height: 10.0),
        Text(
          '同步记录（保留最近 ${CloudIndexStore.keepRunsPerConnection} 次）',
          style: TextStyle(
            color: scheme.outline,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4.0),
        if (runs.isEmpty)
          Text(
            '暂无记录',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
          ),
        for (final r in runs) _buildRunRow(context, r),
      ],
    );
  }

  Widget _buildSyncButton(
      BuildContext context, CloudConnection connection, SyncViewState sync) {
    if (sync.isRunning) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: sync.phase == SyncPhase.paused ? '继续' : '暂停',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              sync.phase == SyncPhase.paused
                  ? _svc.resume(connection.id)
                  : _svc.pause(connection.id);
            },
            icon: Icon(
              fill: 1,
              sync.phase == SyncPhase.paused
                  ? CupertinoIcons.play_arrow_solid
                  : CupertinoIcons.pause_fill,
              size: 20,
            ),
          ),
          IconButton(
            tooltip: '取消',
            visualDensity: VisualDensity.compact,
            onPressed: () => _svc.cancel(connection.id),
            icon: const Icon(CupertinoIcons.xmark, fill: 1, size: 20),
          ),
        ],
      );
    }
    return FilledButton.tonalIcon(
      onPressed: () => _svc.syncNow(connection),
      icon: const Icon(CupertinoIcons.arrow_2_circlepath_circle_fill,
          fill: 1, size: 18),
      label: const Text('立即同步'),
    );
  }

  Widget _buildRunRow(BuildContext context, SyncRunRecord r) {
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (r.status) {
      'ok' => ('完成', scheme.primary),
      'partial' => ('部分完成', Colors.orange),
      'cancelled' => ('已取消', scheme.outline),
      'error' => ('失败', scheme.error),
      'running' => ('进行中', scheme.primary),
      _ => (r.status, scheme.outline),
    };
    final started =
        '${r.startedAt.month.toString().padLeft(2, '0')}-${r.startedAt.day.toString().padLeft(2, '0')} '
        '${r.startedAt.hour.toString().padLeft(2, '0')}:${r.startedAt.minute.toString().padLeft(2, '0')}';
    final delta = <String>[
      if (r.added > 0) '+${r.added}',
      if (r.removed > 0) '−${r.removed}',
      if (r.changed > 0) '~${r.changed}',
    ];
    final duration =
        r.duration == null ? '' : ' · ${formatDurationShort(r.duration!)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(started,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
          ),
          SizedBox(
            width: 64,
            child: Text(label,
                style: TextStyle(
                    color: color, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(
              '${r.audios} 首$duration',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          ),
          Text(
            delta.isEmpty ? '无变化' : delta.join(' '),
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
