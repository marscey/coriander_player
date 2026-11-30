import 'package:coriander_player/glass_theme/glass_controls.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/ui_perf_probe.dart';
import 'package:coriander_player/src/bass/bass_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'dart:async';
import 'dart:math' as math;

/// 播放指示器尺寸预设
enum PlayingIndicatorSize {
  /// 列表视图图标 (24px)
  small,

  /// 连接列表图标 (36px)
  medium,

  /// 网格视图图标 (48px)
  large,
}

/// 可复用的播放指示器组件。
///
/// 自动监听 PlaybackService 状态：
/// - 播放中：波形条跳动动画
/// - 暂停：动画冻结在当前位置
/// - 停止/非当前：隐藏
///
/// 同时监听 ChangeNotifier 和 playerStateStream，确保实时响应播放/暂停。
class PlayingIndicator extends StatefulWidget {
  final PlayingIndicatorSize size;
  final bool isActivelyPlaying;
  final Color? barColor;

  const PlayingIndicator({
    super.key,
    required this.size,
    required this.isActivelyPlaying,
    this.barColor,
  });

  @override
  State<PlayingIndicator> createState() => _PlayingIndicatorState();
}

class _PlayingIndicatorState extends State<PlayingIndicator> {
  StreamSubscription<PlayerState>? _playerStateSub;

  /// 波形条改成「定时步进」而不是每帧重绘：原来用 AnimationController.repeat()
  /// 会在播放期间一直以 60fps 触发整页重绘，玻璃主题下每次都要把整层玻璃重新
  /// 光栅化（实测空闲也稳在 61fps、raster 5.5ms），是手机发烫的主要来源之一。
  /// 改为 20fps 步进，肉眼几乎无差别，GPU 占用降到 1/3。
  // 20fps → 10fps：这个指示器在玻璃页面上每跳一次都会触发整页光栅化，
  // 实测单帧约 8.5ms，降一半频率等于直接省掉一半 GPU 时间，肉眼仍是连贯起伏。
  @override
  void initState() {
    super.initState();
    // 监听 ChangeNotifier（用于 nowPlaying 变化等）
    PlayService.instance.playbackService.addListener(_onPlaybackChanged);
    // 监听 playerStateStream（用于播放/暂停状态实时变化）
    _playerStateSub =
        PlayService.instance.playbackService.playerStateStream.listen((state) {
      _updateAnimation();
    });
    _updateAnimation();
  }

  @override
  void dispose() {
    _playerStateSub?.cancel();
    if (_clockHeld) WaveClock.release();
    PlayService.instance.playbackService.removeListener(_onPlaybackChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(PlayingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActivelyPlaying != widget.isActivelyPlaying) {
      _updateAnimation();
    }
  }

  void _onPlaybackChanged() => _updateAnimation();

  bool _clockHeld = false;

  void _updateAnimation() {
    // 只有「正在播这一首」的指示器才需要动；其余保持静止，避免多份定时器。
    final running = widget.isActivelyPlaying &&
        PlayService.instance.playbackService.playerState == PlayerState.playing;
    if (running && !_clockHeld) {
      WaveClock.acquire();
      _clockHeld = true;
    } else if (!running && _clockHeld) {
      WaveClock.release();
      _clockHeld = false;
    }
    if (mounted) setState(() {});
  }

  double get _iconSize {
    switch (widget.size) {
      case PlayingIndicatorSize.small:
        return 24;
      case PlayingIndicatorSize.medium:
        return 36;
      case PlayingIndicatorSize.large:
        return 48;
    }
  }

  double get _barWidth {
    switch (widget.size) {
      case PlayingIndicatorSize.small:
        return 2.5;
      case PlayingIndicatorSize.medium:
        return 3.0;
      case PlayingIndicatorSize.large:
        return 4.0;
    }
  }

  List<double> get _barHeights {
    switch (widget.size) {
      case PlayingIndicatorSize.small:
        return [5, 7, 10, 7];
      case PlayingIndicatorSize.medium:
        return [6, 9, 12, 9];
      case PlayingIndicatorSize.large:
        return [8, 12, 16, 12];
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isActivelyPlaying) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final color = widget.barColor ?? scheme.primary;

    return SizedBox(
      width: _iconSize,
      height: _iconSize,
      child: Center(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(7 * _barWidth, _barHeights.reduce(math.max) + 2),
            painter: _WaveBarsPainter(
              // 直接拿共享时钟做重绘驱动：相位变化只触发这一小块 paint，
              // 不重建 widget，也不产生额外 setState。
              phase: WaveClock.phase,
              color: color,
              barWidth: _barWidth,
              heights: _barHeights,
            ),
          ),
        ),
      ),
    );
  }
}

/// 波形指示器用的全局时钟。
///
/// 之前每个指示器各开一个 Timer + setState，页面上同时有 4 个在播的行时，
/// 一秒就是 40 次 setState；而 Impeller 每出一帧都要重画整屏玻璃（约 20ms），
/// 所以「帧数」才是发热的主因。现在改成：
/// - 全 App 只留一个定时器（引用计数，没人用就停）；
/// - 通过 ValueNotifier 驱动 CustomPaint 重绘，不走 widget rebuild；
/// - 频率 10fps，肉眼连贯，同时比之前 4×10Hz 少得多。
class WaveClock {
  static final ValueNotifier<double> phase = ValueNotifier<double>(0.0);
  static const Duration _interval = Duration(milliseconds: 100);
  static const double _cycleMs = 1200.0;

  /// 最后一次触摸屏幕的时间。静止 15 秒后波形自动降为 3fps：
  /// 视线不在动的时候没必要为装饰动画持续点亮 GPU（列表页单帧约 19ms）。
  static DateTime _lastTouch = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _idleAfter = Duration(seconds: 15);

  static int _refs = 0;
  static Timer? _timer;
  static bool _routing = false;
  static int _tick = 0;

  static void _onPointer(PointerEvent event) => _lastTouch = DateTime.now();

  static void acquire() {
    _refs++;
    _lastTouch = DateTime.now();
    if (!_routing) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
      _routing = true;
    }
    _timer ??= Timer.periodic(_interval, (_) {
      _tick++;
      final idle = DateTime.now().difference(_lastTouch) > _idleAfter;
      // 静止时每 3 个 tick 才推进一次（约 3fps），触摸后立刻恢复 10fps
      if (idle && _tick % 3 != 0) return;
      UiPerfProbe.note(idle ? 'waveIdle' : 'wave');
      phase.value = (phase.value + _interval.inMilliseconds / _cycleMs) % 1.0;
    });
  }

  static void release() {
    if (_refs > 0) _refs--;
    if (_refs == 0) {
      _timer?.cancel();
      _timer = null;
      if (_routing) {
        GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
        _routing = false;
      }
      phase.value = 0.0;
    }
  }
}

class _WaveBarsPainter extends CustomPainter {
  _WaveBarsPainter({
    required this.phase,
    required this.color,
    required this.barWidth,
    required this.heights,
  }) : super(repaint: phase);

  final ValueListenable<double> phase;
  final Color color;
  final double barWidth;
  final List<double> heights;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final gap = barWidth * 0.75;
    for (var i = 0; i < heights.length; i++) {
      final scaleY =
          0.5 + 0.5 * math.sin((phase.value + i * 0.125) * 2 * math.pi);
      final h = heights[i] * scaleY;
      final left = i * (barWidth + gap);
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, size.height - h, barWidth, h),
        const Radius.circular(2),
      );
      canvas.drawRRect(rrect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveBarsPainter old) =>
      old.color != color || old.barWidth != barWidth || old.phase != phase;
}

/// 播放指示器覆盖层。
///
/// 将原始图标变暗（通过 opacity），然后在上面叠加波形条指示器。
/// 背景完全透明，通过图标变暗与波形条形成对比。
///
/// 当 [isBuffering] 为 true 时，显示缓冲加载指示器而非波形条。
class PlayingIndicatorOverlay extends StatelessWidget {
  final PlayingIndicatorSize size;
  final bool isActivelyPlaying;
  final bool isBuffering;
  final Color? barColor;
  final Widget child;

  const PlayingIndicatorOverlay({
    super.key,
    required this.size,
    required this.isActivelyPlaying,
    this.isBuffering = false,
    this.barColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!isActivelyPlaying) return child;

    // 缓冲状态：显示加载指示器
    if (isBuffering) {
      final iconSize = switch (size) {
        PlayingIndicatorSize.small => 18.0,
        PlayingIndicatorSize.medium => 24.0,
        PlayingIndicatorSize.large => 30.0,
      };
      return Stack(
        children: [
          Opacity(
            opacity: 0.35,
            child: child,
          ),
          Positioned.fill(
            child: Center(
              child: AppSpinner(
                size: iconSize,
                strokeWidth: 2,
                color: barColor ?? Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      children: [
        Opacity(
          opacity: 0.35,
          child: child,
        ),
        Positioned.fill(
          child: Center(
            child: PlayingIndicator(
              size: size,
              isActivelyPlaying: isActivelyPlaying,
              barColor: barColor,
            ),
          ),
        ),
      ],
    );
  }
}

/// 播放定位按钮组件。
///
/// 条件显示的定位按钮，当有音频播放时显示，点击后执行定位回调。
/// 不同页面传入不同的 onLocate 回调即可。
class LocatePlayingButton extends StatelessWidget {
  /// 是否有音频正在播放（控制按钮可见性）
  final bool hasPlayingAudio;

  /// 点击定位按钮的回调
  final VoidCallback onLocate;

  const LocatePlayingButton({
    super.key,
    required this.hasPlayingAudio,
    required this.onLocate,
  });

  @override
  Widget build(BuildContext context) {
    if (!hasPlayingAudio) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(CupertinoIcons.scope,
          fill: 1, size: 20, color: scheme.onSecondaryContainer),
      tooltip: "定位播放文件",
      onPressed: onLocate,
      color: scheme.onSecondaryContainer,
    );
  }
}
