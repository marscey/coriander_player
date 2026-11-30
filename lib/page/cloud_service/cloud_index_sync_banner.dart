import 'package:coriander_player/cloud_index/cloud_index_store.dart';
import 'package:coriander_player/cloud_index/cloud_index_sync_service.dart';
import 'package:coriander_player/cloud_service/cloud_connection.dart';
import 'package:coriander_player/cloud_service/cloud_service_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

/// 把时间格式化成「x 分钟前 / x 小时前 / 昨天 14:02 / MM-dd HH:mm」
String formatRelativeTime(DateTime? t, {DateTime? now}) {
  if (t == null) return '从未';
  now ??= DateTime.now();
  final diff = now.difference(t);
  if (diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24 && now.day == t.day) return '${diff.inHours} 小时前';
  final hhmm =
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (diff.inDays < 7)
    return '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} $hhmm';
  return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
}

String formatDurationShort(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds}s';
  if (d.inMinutes < 60) return '${d.inMinutes}m ${d.inSeconds.remainder(60)}s';
  return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
}

/// 连接页顶部的索引同步横幅（仿爆米花：后台同步时显示进度，可暂停 / 取消）。
///
/// 没有正在同步、且最近没有刚完成的任务时，不占任何高度。
class CloudIndexSyncBanner extends StatelessWidget {
  const CloudIndexSyncBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CloudIndexSyncService.instance,
      builder: (context, _) {
        final svc = CloudIndexSyncService.instance;
        final manager = CloudServiceManager.instance;

        // 优先显示正在进行的；否则显示刚结束（12s 内）的结果
        String? runningId;
        for (final id in svc.syncingConnectionIds) {
          runningId ??= id;
        }
        final String? id;
        final SyncViewState state;
        if (runningId != null) {
          id = runningId;
          state = svc.stateOf(id);
        } else {
          SyncViewState? latest;
          for (final c in manager.connections) {
            final s = svc.stateOf(c.id);
            if (!s.isRunning &&
                s.finishedAt != null &&
                DateTime.now().difference(s.finishedAt!) <
                    CloudIndexSyncService.resultLinger) {
              if (latest == null || s.finishedAt!.isAfter(latest.finishedAt!)) {
                latest = s;
              }
            }
          }
          if (latest == null) return const SizedBox.shrink();
          id = null;
          state = latest;
        }

        final connection = id == null ? null : manager.getConnection(id);
        final name = connection?.displayName ?? connection?.name ?? '网盘';
        return _buildCard(context, state, name, connection);
      },
    );
  }

  Widget _buildCard(
    BuildContext context,
    SyncViewState state,
    String name,
    CloudConnection? connection,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isRunning = state.isRunning;
    final isError = state.phase == SyncPhase.error;
    final total = state.dirsScanned + state.dirsQueued;
    final progress =
        total == 0 ? null : (state.dirsScanned / total).clamp(0.0, 1.0);

    final icon = isError
        ? CupertinoIcons.exclamationmark_triangle_fill
        : isRunning
            ? CupertinoIcons.arrow_2_circlepath_circle_fill
            : CupertinoIcons.checkmark_circle_fill;
    final iconColor = isError
        ? scheme.error
        : isRunning
            ? scheme.primary
            : scheme.primary;

    final title = isError
        ? '「$name」索引同步失败'
        : isRunning
            ? (state.phase == SyncPhase.paused
                ? '「$name」索引同步已暂停'
                : '正在同步「$name」的索引')
            : '「$name」索引已更新';

    final detail = isError
        ? (state.message ?? '')
        : isRunning
            ? '已扫描 ${state.dirsScanned} 个目录 · 发现 ${state.audioFound} 首音频'
            : (state.message ?? '');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(fill: 1, icon, size: 22, color: iconColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isError ? scheme.error : scheme.onSurfaceVariant,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (connection != null)
                ..._buildControls(context, connection, state),
            ],
          ),
          if (isRunning) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
              ),
            ),
            if (state.currentPath.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                state.currentPath,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.outline,
                  fontSize: 11.5,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  List<Widget> _buildControls(
      BuildContext context, CloudConnection connection, SyncViewState state) {
    final svc = CloudIndexSyncService.instance;
    final scheme = Theme.of(context).colorScheme;
    if (!state.isRunning) {
      return [
        IconButton(
          tooltip: '关闭',
          visualDensity: VisualDensity.compact,
          onPressed: () => svc.dismissResult(connection.id),
          icon: const Icon(CupertinoIcons.xmark, fill: 1, size: 20),
        ),
      ];
    }
    return [
      IconButton(
        tooltip: state.phase == SyncPhase.paused ? '继续' : '暂停',
        visualDensity: VisualDensity.compact,
        onPressed: () {
          if (state.phase == SyncPhase.paused) {
            svc.resume(connection.id);
          } else {
            svc.pause(connection.id);
          }
        },
        icon: Icon(
          fill: 1,
          state.phase == SyncPhase.paused
              ? CupertinoIcons.play_arrow_solid
              : CupertinoIcons.pause_fill,
          size: 22,
          color: scheme.primary,
        ),
      ),
      IconButton(
        tooltip: '取消同步',
        visualDensity: VisualDensity.compact,
        onPressed: () => svc.cancel(connection.id),
        icon: const Icon(CupertinoIcons.xmark, fill: 1, size: 20),
      ),
    ];
  }
}
