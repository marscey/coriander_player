import 'dart:async';

import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/component/auto_scroll_text.dart';
import 'package:coriander_player/ui_page_tracker.dart';
import 'package:coriander_player/utils.dart';
import 'package:flutter/scheduler.dart';

class PerfMark {
  PerfMark(this.frames, this.rasterSum, this.rasterMax, this.at);
  final int frames;
  final double rasterSum;
  final double rasterMax;
  final DateTime at;
}

/// 帧耗时探针：每 5 秒把「这一段时间的帧数 / build 与 raster 的均值与峰值 /
/// 卡顿帧数 / 当前还在跑马灯的文本数量 / 玻璃主题是否开启」写进日志。
///
/// 用途是判断发烫属于哪一类：
/// - 帧数长期接近 60/120 且没人操作 → 有动画在后台一直重绘（跑马灯、进度条、指示器）
/// - 帧数不高但 raster 峰值很大（>30ms）→ 单个玻璃层太贵
/// - 两者都有 → 又贵又不停，最耗电发热
class UiPerfProbe {
  static final UiPerfProbe instance = UiPerfProbe._();
  UiPerfProbe._();

  static const Duration _window = Duration(seconds: 5);

  bool _started = false;
  Timer? _timer;

  // 累计计数（不清零），供页面埋点按「进入→离开」区间取差值
  int _totalFrames = 0;
  double _totalRasterSum = 0;
  double _totalRasterMax = 0;

  /// 按来源统计的「谁在要求重绘」计数，5 秒一行汇总，便于定位帧源。
  static final Map<String, int> _counters = <String, int>{};

  static void note(String tag) => _counters[tag] = (_counters[tag] ?? 0) + 1;

  int _frames = 0;
  int _jank = 0;
  double _buildSum = 0;
  double _rasterSum = 0;
  double _buildMax = 0;
  double _rasterMax = 0;

  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _timer = Timer.periodic(_window, (_) => _flush());
    LOGGER.i('[perf] probe started');
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      final buildMs = timing.buildDuration.inMicroseconds / 1000.0;
      final rasterMs = timing.rasterDuration.inMicroseconds / 1000.0;
      _frames++;
      _totalFrames++;
      _totalRasterSum += rasterMs;
      if (rasterMs > _totalRasterMax) _totalRasterMax = rasterMs;
      _buildSum += buildMs;
      _rasterSum += rasterMs;
      if (buildMs > _buildMax) _buildMax = buildMs;
      if (rasterMs > _rasterMax) _rasterMax = rasterMs;
      // 32ms 约等于 30fps，超过就算一次明显卡顿
      if (buildMs + rasterMs > 32) _jank++;
    }
  }

  /// 打一个时间点标记，配合 [summarySince] 统计某次页面停留的渲染开销。
  PerfMark mark() =>
      PerfMark(_totalFrames, _totalRasterSum, _totalRasterMax, DateTime.now());

  /// 返回 m 之后到现在的统计串
  String summarySince(PerfMark m) {
    final frames = _totalFrames - m.frames;
    final rasterSum = _totalRasterSum - m.rasterSum;
    if (frames == 0) return 'frames=0 (页面期间无渲染)';
    final avgRaster = rasterSum / frames;
    final secs = DateTime.now().difference(m.at).inMilliseconds / 1000.0;
    final fps = secs > 0 ? frames / secs : 0.0;
    return 'frames=$frames avgFps=${fps.toStringAsFixed(1)}'
        ' raster=${avgRaster.toStringAsFixed(1)}/${_totalRasterMax.toStringAsFixed(1)}ms';
  }

  void _flush() {
    final glass = AppPreference.instance.glassActive;
    final marquee = AutoScrollText.activeTickers;
    // 活跃 ticker 数：>0 说明有动画（而非用户操作）在持续驱动帧。
    // 排查"静止却稳定 60fps"时，这一项是最直接的判据。
    final tickers = SchedulerBinding.instance.transientCallbackCount;
    final page = PageVisitTracker.current;

    if (_frames == 0) {
      LOGGER.i('[perf] 5s idle: frames=0 marquee=$marquee tickers=$tickers '
          'page=$page glass=$glass');
      return;
    }

    final fps = _frames / _window.inSeconds;
    final buildAvg = _buildSum / _frames;
    final rasterAvg = _rasterSum / _frames;

    final src = _counters.isEmpty
        ? '-'
        : (List<String>.from(_counters.keys.toList()..sort())
            .map((k) => '$k:${_counters[k]}')
            .join(','));
    LOGGER.i(
      '[perf] 5s: fps=${fps.toStringAsFixed(1)} frames=$_frames jank=$_jank src=$src '
      'build=${buildAvg.toStringAsFixed(1)}/${_buildMax.toStringAsFixed(1)}ms '
      'raster=${rasterAvg.toStringAsFixed(1)}/${_rasterMax.toStringAsFixed(1)}ms '
      'marquee=$marquee tickers=$tickers page=$page glass=$glass',
    );

    _counters.clear();
    _frames = 0;
    _jank = 0;
    _buildSum = 0;
    _rasterSum = 0;
    _buildMax = 0;
    _rasterMax = 0;
  }
}
