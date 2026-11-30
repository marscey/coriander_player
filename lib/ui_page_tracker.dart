import 'package:coriander_player/ui_perf_probe.dart';
import 'package:coriander_player/utils.dart';
import 'package:flutter/material.dart';

/// 页面停留埋点：进入记一条、离开记一条，带上停留时长与该页面的渲染统计。
///
/// 日志格式：
///   [page] enter 音乐库
///   [page] exit  音乐库 dwell=123.4s frames=2100 raster=8.6/24.1ms
///
/// 用区间差值统计，不会和全局的 [perf] 采样互相干扰。
class PageVisitTracker extends StatefulWidget {
  const PageVisitTracker({super.key, required this.name, required this.child});

  /// 当前栈顶页面名，性能日志用它标注"这 5 秒是谁在花 GPU"。
  static String current = 'unknown';

  final String name;
  final Widget child;

  @override
  State<PageVisitTracker> createState() => _PageVisitTrackerState();
}

class _PageVisitTrackerState extends State<PageVisitTracker> {
  late final DateTime _enteredAt;
  late final PerfMark _mark;

  @override
  void initState() {
    super.initState();
    _enteredAt = DateTime.now();
    _mark = UiPerfProbe.instance.mark();
    PageVisitTracker.current = widget.name;
    LOGGER.i('[page] enter ${widget.name}');
  }

  @override
  void dispose() {
    final dwell = DateTime.now().difference(_enteredAt).inMilliseconds / 1000.0;
    LOGGER.i('[page] exit  ${widget.name} '
        'dwell=${dwell.toStringAsFixed(1)}s '
        '${UiPerfProbe.instance.summarySince(_mark)}');
    if (PageVisitTracker.current == widget.name) {
      PageVisitTracker.current = 'unknown';
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
