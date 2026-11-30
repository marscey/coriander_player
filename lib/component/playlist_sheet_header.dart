import 'package:coriander_player/component/playing_indicator.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/play_service/playback_service.dart';
import 'package:coriander_player/src/bass/bass_player.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 播放列表底部弹窗的表头：标题 + 曲目数副标题，右侧定位 / 播放暂停 / 播放模式按钮。
///
/// 普通模式迷你播放条（mini_now_playing）与玻璃壳迷你播放条（glass_app_shell）
/// 共用这一套表头，避免两处各写一份导致样式与行为不一致。
class PlaylistSheetHeader extends StatelessWidget {
  const PlaylistSheetHeader({super.key, required this.onLocate});

  /// 定位到当前正在播放的曲目
  final VoidCallback onLocate;

  @override
  Widget build(BuildContext context) {
    final playbackService = PlayService.instance.playbackService;

    return Row(
      children: [
        Expanded(
          child: ListenableBuilder(
            listenable: playbackService.playlist,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '播放列表',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${playbackService.playlist.value.length} 首',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const _SheetSkipButton(isNext: false),
        const _SheetPlayPauseButton(),
        const _SheetSkipButton(isNext: true),
        const _SheetPlayModeButton(),
        LocatePlayingButton(
          hasPlayingAudio: playbackService.nowPlaying != null,
          onLocate: onLocate,
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// 上一曲 / 下一曲按钮
class _SheetSkipButton extends StatelessWidget {
  const _SheetSkipButton({required this.isNext});

  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return IconButton(
      tooltip: isNext ? '下一曲' : '上一曲',
      onPressed: isNext ? playbackService.nextAudio : playbackService.lastAudio,
      icon: Icon(
        fill: 1,
        isNext
            ? CupertinoIcons.forward_end_fill
            : CupertinoIcons.backward_end_fill,
      ),
      color: scheme.onSecondaryContainer,
    );
  }
}

/// 播放 / 暂停切换按钮
class _SheetPlayPauseButton extends StatelessWidget {
  const _SheetPlayPauseButton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return ListenableBuilder(
      listenable: playbackService,
      builder: (context, _) {
        if (playbackService.isStartingFromRestored ||
            playbackService.isBuffering) {
          return IconButton(
            tooltip: '加载中',
            onPressed: null,
            icon: const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.0),
            ),
          );
        }

        final state = playbackService.playerState;
        final bool playing = state == PlayerState.playing;
        final VoidCallback onPressed = playing
            ? playbackService.pause
            : state == PlayerState.completed
                ? playbackService.playAgain
                : playbackService.start;

        return IconButton(
          tooltip: playing ? '暂停' : '播放',
          onPressed: onPressed,
          icon: Icon(
            fill: 1,
            playing
                ? CupertinoIcons.pause_fill
                : CupertinoIcons.play_arrow_solid,
          ),
          color: scheme.onSecondaryContainer,
        );
      },
    );
  }
}

/// 播放模式三态循环切换：顺序 → 单曲循环 → 随机 → 顺序
class _SheetPlayModeButton extends StatelessWidget {
  const _SheetPlayModeButton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return ListenableBuilder(
      listenable:
          Listenable.merge([playbackService.playMode, playbackService.shuffle]),
      builder: (context, _) {
        final shuffle = playbackService.shuffle.value;
        final mode = playbackService.playMode.value;

        final IconData icon;
        final String tooltip;
        final bool active;
        if (shuffle) {
          icon = CupertinoIcons.shuffle_thick;
          tooltip = '随机播放';
          active = true;
        } else if (mode == PlayMode.singleLoop) {
          icon = CupertinoIcons.repeat_1;
          tooltip = '单曲循环';
          active = true;
        } else if (mode == PlayMode.loop) {
          icon = CupertinoIcons.repeat;
          tooltip = '列表循环';
          active = true;
        } else {
          icon = CupertinoIcons.list_number;
          tooltip = '顺序播放';
          active = false;
        }

        return IconButton(
          tooltip: '播放模式；现在：$tooltip',
          color: active ? scheme.primary : scheme.onSecondaryContainer,
          onPressed: () {
            if (shuffle) {
              playbackService.useShuffle(false);
              playbackService.setPlayMode(PlayMode.forward);
            } else if (mode == PlayMode.forward) {
              playbackService.setPlayMode(PlayMode.singleLoop);
            } else if (mode == PlayMode.singleLoop) {
              playbackService.useShuffle(true);
            } else {
              playbackService.setPlayMode(PlayMode.singleLoop);
            }
          },
          icon: Icon(fill: 1, icon),
        );
      },
    );
  }
}
