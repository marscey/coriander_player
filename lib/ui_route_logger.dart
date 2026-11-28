import 'package:flutter/material.dart';

import 'utils.dart';

/// 统一的界面操作日志：巡检/复现问题时按 [ui] 前缀过滤即可还原点击路径。
class UiActionLog {
  static void log(String action, [Object? detail]) {
    LOGGER.i('[ui] $action${detail == null ? '' : ' | $detail'}');
  }
}

/// 记录所有页面 push/pop，便于把截图与操作顺序对齐。
class UiRouteLogger extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    UiActionLog.log(
      'push ${_name(route)}',
      'from ${previousRoute == null ? 'root' : _name(previousRoute)}',
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    UiActionLog.log(
      'pop ${_name(route)}',
      'back to ${previousRoute == null ? 'root' : _name(previousRoute)}',
    );
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    UiActionLog.log(
      'replace ${oldRoute == null ? '-' : _name(oldRoute)} -> '
      '${newRoute == null ? '-' : _name(newRoute)}',
    );
  }

  String _name(Route<dynamic> route) {
    final settings = route.settings;
    return settings.name ??
        settings.arguments?.toString() ??
        route.runtimeType.toString();
  }
}
