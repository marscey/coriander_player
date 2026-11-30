// ignore_for_file: camel_case_types

import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/component/responsive_builder.dart';
import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';

class DestinationDesc {
  final IconData icon;
  final String label;
  final String desPath;
  DestinationDesc(this.icon, this.label, this.desPath);
}

/// 导航项与 StatefulShellRoute 分支的对应关系
/// 分支顺序必须与 entry.dart 中 StatefulShellRoute.indexedStack 的 branches 顺序一致
/// 设置已移至顶级路由（push 进入，不嵌套在 shell 内）
final destinations = <DestinationDesc>[
  DestinationDesc(
      CupertinoIcons.music_house_fill, "音乐库", app_paths.AUDIOS_PAGE),
  DestinationDesc(
      CupertinoIcons.music_note_list, "歌单", app_paths.PLAYLISTS_PAGE),
  DestinationDesc(
      CupertinoIcons.square_grid_2x2_fill, "类别", app_paths.CATEGORIES_PAGE),
  DestinationDesc(CupertinoIcons.folder_fill, "本地", app_paths.FOLDERS_PAGE),
  DestinationDesc(CupertinoIcons.cloud, "连接", app_paths.CLOUD_CONNECTIONS_PAGE),
  DestinationDesc(CupertinoIcons.search, "搜索", app_paths.SEARCH_PAGE),
];

class SideNav extends StatelessWidget {
  const SideNav({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final location = GoRouterState.of(context).uri.toString();
    int selected = _findSelectedIndex(location);

    void onDestinationSelected(int value) {
      if (value == selected) return;

      final targetDesc = destinations[value];
      final index = app_paths.START_PAGES.indexOf(targetDesc.desPath);
      if (index != -1) AppPreference.instance.startPage = index;

      // 使用 StatefulNavigationShell.goBranch 切换分支，保留各分支路由栈
      navigationShell.goBranch(
        value,
        initialLocation: value == navigationShell.currentIndex,
      );

      var scaffold = Scaffold.of(context);
      if (scaffold.hasDrawer) scaffold.closeDrawer();
    }

    return ResponsiveBuilder(
      builder: (context, screenType) {
        switch (screenType) {
          case ScreenType.small:
          case ScreenType.large:
            return _buildNavigationDrawer(
              scheme: scheme,
              selected: selected,
              onDestinationSelected: onDestinationSelected,
            );
          case ScreenType.medium:
            return _buildNavigationRail(
              scheme: scheme,
              selected: selected,
              onDestinationSelected: onDestinationSelected,
            );
        }
      },
    );
  }

  /// 根据当前路由路径找到对应的导航项索引
  /// 类别分支下的子路由（/categories/artists 等）都映射到"类别"导航项
  int _findSelectedIndex(String location) {
    for (int i = 0; i < destinations.length; i++) {
      if (location.startsWith(destinations[i].desPath)) {
        return i;
      }
    }
    // 如果路径以 /categories 开头但没匹配到上面（如 /categories/artists），
    // 也应该选中"类别"项
    if (location.startsWith('/categories')) {
      return 1; // "类别"在 destinations 中的索引
    }
    return 0;
  }

  Widget _buildNavigationDrawer({
    required ColorScheme scheme,
    required int selected,
    required void Function(int) onDestinationSelected,
  }) {
    return NavigationDrawer(
      backgroundColor: scheme.surfaceContainer,
      selectedIndex: selected,
      onDestinationSelected: onDestinationSelected,
      children: List.generate(
        destinations.length,
        (i) => NavigationDrawerDestination(
          icon: Icon(fill: 1, destinations[i].icon),
          label: Text(destinations[i].label),
        ),
      ),
    );
  }

  Widget _buildNavigationRail({
    required ColorScheme scheme,
    required int selected,
    required void Function(int) onDestinationSelected,
  }) {
    return NavigationRail(
      backgroundColor: scheme.surfaceContainer,
      selectedIndex: selected,
      onDestinationSelected: onDestinationSelected,
      destinations: List.generate(
        destinations.length,
        (i) => NavigationRailDestination(
          icon: Icon(fill: 1, destinations[i].icon),
          label: Text(destinations[i].label),
        ),
      ),
    );
  }
}

/// 移动端底部导航栏的导航项
/// key: 显示在底部导航栏中的项 index (0-3)
/// value: 对应 StatefulShellRoute 的分支 index
/// 设置已移至顶级路由（push 进入），不在底部导航栏
const _mobileNavBranchMapping = [0, 1, 2, 4];

/// 移动端底部导航栏显示的4个导航项
final _mobileDestinations = <DestinationDesc>[
  destinations[0], // 音乐库
  destinations[1], // 歌单
  destinations[2], // 类别
  destinations[4], // 连接
];

/// Maestro 自动化测试用的语义标识符
const _mobileTabIds = [
  'tab_library',
  'tab_playlist',
  'tab_category',
  'tab_cloud',
];

class MobileBottomNav extends StatelessWidget {
  const MobileBottomNav({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final location = GoRouterState.of(context).uri.toString();

    // 找到当前路由对应的 destinations index
    int selectedInDestinations = _findSelectedIndex(location);

    // 映射到底部导航栏的 index
    int selectedInMobile =
        _mobileNavBranchMapping.indexOf(selectedInDestinations);
    if (selectedInMobile == -1) selectedInMobile = 0;

    void onDestinationSelected(int mobileIndex) {
      if (mobileIndex == selectedInMobile) return;
      final branchIndex = _mobileNavBranchMapping[mobileIndex];
      navigationShell.goBranch(
        branchIndex,
        initialLocation: branchIndex == navigationShell.currentIndex,
      );
    }

    return NavigationBar(
      backgroundColor: scheme.surfaceContainer,
      selectedIndex: selectedInMobile,
      onDestinationSelected: onDestinationSelected,
      destinations: List.generate(
        _mobileDestinations.length,
        (i) => NavigationDestination(
          key: ValueKey('nav-tab-$i'),
          icon: Semantics(
            identifier: _mobileTabIds[i],
            child: Icon(fill: 1, _mobileDestinations[i].icon),
          ),
          label: _mobileDestinations[i].label,
        ),
      ),
    );
  }

  int _findSelectedIndex(String location) {
    for (int i = 0; i < destinations.length; i++) {
      if (location.startsWith(destinations[i].desPath)) {
        return i;
      }
    }
    if (location.startsWith('/categories')) {
      return 1;
    }
    return 0;
  }
}
