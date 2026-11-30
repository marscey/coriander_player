import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/cloud_index/cloud_index_store.dart';
import 'package:coriander_player/cloud_index/cloud_index_sync_service.dart';
import 'package:coriander_player/glass_theme/app_dialog.dart';
import 'package:coriander_player/glass_theme/glass_presets.dart';
import 'package:coriander_player/component/nav_search_button.dart';
import 'package:coriander_player/component/page_search_field.dart';
import 'package:coriander_player/component/unified_list_tile.dart';
import 'package:coriander_player/cloud_service/cloud_service_manager.dart';
import 'package:coriander_player/page/cloud_service/cloud_index_sync_banner.dart';
import 'package:coriander_player/page/page_scaffold.dart';
import 'package:coriander_player/page/glass_page_scaffold.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    hide GlassDialog;
import 'package:provider/provider.dart';
import '../../app_paths.dart' as app_paths;
import '../../cloud_service/cloud_connection.dart';
import 'cloud_connection_form.dart';
import 'glass_cloud_connection_form.dart';
import 'cloud_file_browser.dart';

class CloudConnectionsPage extends StatefulWidget {
  const CloudConnectionsPage({super.key});

  @override
  State<CloudConnectionsPage> createState() => _CloudConnectionsPageState();
}

class _CloudConnectionsPageState extends State<CloudConnectionsPage> {
  bool _hasPlayingCloudAudio = false;

  // 页内搜索：按连接名称 / 服务器地址过滤
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  /// 每个连接的索引汇总（上次同步时间、音频数），用于 tile 副标题
  final Map<String, ConnectionIndexState> _indexStates = {};

  @override
  void initState() {
    super.initState();
    _refreshPlayingStatus();
    PlayService.instance.playbackService.addListener(_refreshPlayingStatus);
    CloudIndexSyncService.instance.addListener(_onSyncChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _loadIndexStates();
  }

  @override
  void dispose() {
    PlayService.instance.playbackService.removeListener(_refreshPlayingStatus);
    CloudIndexSyncService.instance.removeListener(_onSyncChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onSearchFocusChanged() {
    if (!_searchFocusNode.hasFocus &&
        _searchController.text.isEmpty &&
        _isSearching) {
      setState(() => _isSearching = false);
    }
  }

  void _startSearch() {
    setState(() => _isSearching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFocusNode.requestFocus();
    });
  }

  void _exitSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _isSearching = false;
    });
  }

  /// 同步状态变化：正在跑 → 只刷新进度；刚结束 → 重新读一次汇总再刷新
  void _onSyncChanged() {
    if (!CloudIndexSyncService.instance.anySyncing) {
      _loadIndexStates();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadIndexStates() async {
    final manager = CloudServiceManager.instance;
    final results = <String, ConnectionIndexState>{};
    for (final c in manager.connections) {
      try {
        results[c.id] = await CloudIndexStore.instance.getConnectionState(c.id);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _indexStates
        ..clear()
        ..addAll(results);
    });
  }

  Future<void> _syncIndex(CloudConnection connection) async {
    await CloudIndexSyncService.instance.syncNow(connection);
  }

  void _refreshPlayingStatus() {
    final nowPlaying = PlayService.instance.playbackService.nowPlaying;
    if (!mounted) return;
    setState(() {
      _hasPlayingCloudAudio = nowPlaying?.isCloudAudio ?? false;
    });
  }

  void _locatePlayingConnection() {
    final nowPlaying = PlayService.instance.playbackService.nowPlaying;
    if (nowPlaying == null || !nowPlaying.isCloudAudio) return;
    final connectionId = nowPlaying.connectionId;
    if (connectionId == null) return;

    final dirPath = nowPlaying.path.contains('/')
        ? nowPlaying.path.substring(0, nowPlaying.path.lastIndexOf('/'))
        : '';

    context.push(
      '${app_paths.CLOUD_BROWSER_PAGE}/$connectionId',
      extra: CloudBrowserArgs(dirPath, nowPlaying.path),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<CloudServiceManager>(
      builder: (context, manager, child) {
        final connections = manager.connections;

        final query = _searchQuery.trim().toLowerCase();
        final searching = _isSearching && query.isNotEmpty;
        bool matches(CloudConnection c) =>
            "${c.displayName ?? c.name} ${c.name} ${c.serverUrl}"
                .toLowerCase()
                .contains(query);
        final filtered =
            searching ? connections.where(matches).toList() : connections;

        final subtitle = searching
            ? "匹配 ${filtered.length} 个连接"
            : (connections.isEmpty ? null : "${connections.length} 个连接");

        final useGlass = AppPreference.instance.glassActive;

        final tileList =
            filtered.map((c) => _buildConnectionTile(c)).toList();

        final searchField = _isSearching
            ? PageSearchField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                hintText: '搜索连接...',
                onChanged: (v) => setState(() => _searchQuery = v),
                onClear: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                  _searchFocusNode.requestFocus();
                },
                onExit: _exitSearch,
              )
            : null;

        final navSearchAction = NavSearchButton(
          isActive: _isSearching,
          onTap: _isSearching ? _exitSearch : _startSearch,
        );

        if (useGlass) {
          // Glass 模式菜单项
          final glassMenuItems = <Widget>[
            if (_hasPlayingCloudAudio)
              GlassMenuItem(
                title: '定位播放文件',
                icon: const Icon(CupertinoIcons.scope, fill: 1, size: 20),
                onTap: _locatePlayingConnection,
              ),
            GlassMenuItem(
              title: '添加连接',
              icon: const Icon(CupertinoIcons.plus, fill: 1, size: 20),
              onTap: () => _showAddConnectionDialog(context),
            ),
          ];

          if (connections.isEmpty) {
            return GlassPageScaffold(
              title: "云服务连接",
              subtitle: subtitle,
              menuItems: glassMenuItems,
              showBackButton: false,
              showSettingsButton: true,
              body: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: GlassPageHeader(
                      title: "云服务连接",
                      subtitle: subtitle,
                      trailing: navSearchAction,
                      searchField: searchField,
                    ),
                  ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding:
                          const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 140.0),
                      child: _buildEmptyState(),
                    ),
                  ),
                ],
              ),
            );
          }

          return GlassPageScaffold(
            title: "云服务连接",
            subtitle: subtitle,
            menuItems: glassMenuItems,
            showBackButton: false,
            showSettingsButton: true,
            body: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: GlassPageHeader(
                    title: "云服务连接",
                    subtitle: subtitle,
                    trailing: navSearchAction,
                    searchField: searchField,
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12.0, 0.0, 12.0, 10.0),
                    child: const CloudIndexSyncBanner(),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12.0, 0.0, 6.0, 140.0),
                  sliver: SliverList.separated(
                    itemCount: tileList.length,
                    itemBuilder: (context, i) => tileList[i],
                    separatorBuilder: (context, i) =>
                        const SizedBox(height: 8.0),
                  ),
                ),
              ],
            ),
          );
        }

        // 普通模式
        final actions = <Widget>[
          if (_hasPlayingCloudAudio)
            IconButton(
              tooltip: "定位播放文件",
              onPressed: _locatePlayingConnection,
              icon: const Icon(CupertinoIcons.scope, fill: 1),
            ),
          IconButton(
            tooltip: "添加连接",
            onPressed: () => _showAddConnectionDialog(context),
            icon: const Icon(CupertinoIcons.plus, fill: 1),
          ),
        ];

        return PageScaffold(
          title: "云服务连接",
          subtitle: subtitle,
          actions: actions,
          showBackButton: false,
          body: connections.isEmpty
              ? _buildEmptyState()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12.0, 0.0, 6.0, 96.0),
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8.0),
                      child: CloudIndexSyncBanner(),
                    ),
                    ...tileList,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildConnectionTile(CloudConnection connection) {
    final typeName = _getServiceTypeName(connection.type);
    final isPlaying = _isConnectionPlaying(connection);

    // 副标题：有索引就显示索引规模与上次同步时间；没有就显示服务器地址
    final index = _indexStates[connection.id];
    final sync = CloudIndexSyncService.instance.stateOf(connection.id);
    final String sub;
    if (sync.isRunning) {
      sub = "$typeName · 正在同步索引（已发现 ${sync.audioFound} 首）";
    } else if (index != null && index.hasIndex) {
      sub =
          "$typeName · 索引 ${index.audioCountInDb} 首 · ${formatRelativeTime(index.lastSuccessAt)}同步";
    } else {
      sub = "$typeName · ${connection.serverUrl}";
    }

    return UnifiedListTile(
      icon: CupertinoIcons.cloud,
      title: connection.displayName ?? connection.name,
      subtitle: sub,
      isPlaying: isPlaying,
      onTap: () {
        context.push('${app_paths.CLOUD_BROWSER_PAGE}/${connection.id}');
      },
      iconBackgroundColor:
          isPlaying ? Theme.of(context).colorScheme.primaryContainer : null,
      iconColor:
          isPlaying ? Theme.of(context).colorScheme.onPrimaryContainer : null,
      trailing: SizedBox(
        width: 30,
        height: 36,
        child: GlassMenu(
          menuWidth: 230,
          quality: navButtonQuality,
          // 触发件保持普通图标样式，只把弹出的菜单做成玻璃。
          triggerBuilder: (context, toggleMenu) => GestureDetector(
            onTap: toggleMenu,
            behavior: HitTestBehavior.opaque,
            child: const Center(
              child: Icon(CupertinoIcons.ellipsis_vertical, fill: 1, size: 18),
            ),
          ),
          items: [
            GlassMenuItem(
              title: '同步索引（后台）',
              enabled: !sync.isRunning,
              icon: const Icon(CupertinoIcons.arrow_2_circlepath_circle_fill,
                  fill: 1, size: 20),
              onTap: () => _handleConnectionAction(connection, 'sync'),
            ),
            GlassMenuItem(
              title: '编辑连接',
              icon: const Icon(CupertinoIcons.pencil_circle_fill,
                  fill: 1, size: 20),
              onTap: () => _handleConnectionAction(connection, 'edit'),
            ),
            GlassMenuItem(
              title: '测试连接',
              icon: const Icon(CupertinoIcons.checkmark_circle_fill,
                  fill: 1, size: 20),
              onTap: () => _handleConnectionAction(connection, 'test'),
            ),
            GlassMenuItem(
              title: '复制连接',
              icon:
                  const Icon(CupertinoIcons.doc_on_doc_fill, fill: 1, size: 20),
              onTap: () => _handleConnectionAction(connection, 'copy'),
            ),
            GlassMenuItem(
              title: '删除连接',
              isDestructive: true,
              icon: const Icon(CupertinoIcons.trash_fill, fill: 1, size: 20),
              onTap: () => _handleConnectionAction(connection, 'delete'),
            ),
          ],
        ),
      ),
    );
  }

  bool _isConnectionPlaying(CloudConnection connection) {
    final nowPlaying = PlayService.instance.playbackService.nowPlaying;
    return nowPlaying?.isCloudAudio ?? false
        ? nowPlaying!.connectionId == connection.id
        : false;
  }

  String _getServiceTypeName(CloudServiceType type) {
    switch (type) {
      case CloudServiceType.webdav:
        return "WebDAV";
    }
  }

  void _handleConnectionAction(
      CloudConnection connection, String action) async {
    switch (action) {
      case 'sync':
        await _syncIndex(connection);
        break;
      case 'edit':
        _showEditConnectionDialog(connection);
        break;
      case 'test':
        await _testConnection(connection);
        break;
      case 'copy':
        await _copyConnection(connection);
        break;
      case 'delete':
        await _deleteConnection(connection);
        break;
    }
  }

  Future<void> _copyConnection(CloudConnection connection) async {
    final originalName = connection.displayName ?? connection.name;
    final newName = '${connection.name}_副本';
    final newDisplayName =
        connection.displayName != null ? '${originalName}_副本' : null;
    final newConnection = connection.copyWith(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: newName,
      displayName: newDisplayName,
      lastSync: DateTime.now(),
    );
    await context.read<CloudServiceManager>().addConnection(newConnection);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制连接「$originalName」为新连接')),
    );
  }

  Widget _buildEmptyState() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            fill: 1,
            CupertinoIcons.cloud,
            size: 64,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            "暂无云服务连接",
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "点击 ⋯ 菜单添加连接",
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  void _showAddConnectionDialog(BuildContext context) {
    final useGlass = AppPreference.instance.glassActive;
    showGlassAwareDialog(
      context: context,
      builder: (context) => useGlass
          ? const GlassCloudConnectionForm()
          : const CloudConnectionForm(),
    );
  }

  void _showEditConnectionDialog(CloudConnection connection) {
    final useGlass = AppPreference.instance.glassActive;
    showGlassAwareDialog(
      context: context,
      builder: (context) => useGlass
          ? GlassCloudConnectionForm(connection: connection)
          : CloudConnectionForm(connection: connection),
    );
  }

  Future<void> _testConnection(CloudConnection connection) async {
    final service =
        context.read<CloudServiceManager>().getService(connection.id);
    if (service == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('连接测试失败：服务不可用')),
      );
      return;
    }
    try {
      final isConnected = await service.testConnection();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isConnected ? '连接成功' : '连接失败'),
          backgroundColor: isConnected ? Colors.green : Colors.red,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('连接测试失败：$e')),
      );
    }
  }

  Future<void> _deleteConnection(CloudConnection connection) async {
    final message = '确定要删除连接 "${connection.displayName ?? connection.name}" 吗？';
    final confirmed = await showGlassAwareDialog<bool>(
      context: context,
      builder: (context) => AdaptiveConfirmDialog(
        title: '确认删除',
        message: message,
        confirmLabel: '删除',
        destructive: true,
      ),
    );

    if (confirmed == true) {
      if (!context.mounted) return;
      await context.read<CloudServiceManager>().removeConnection(connection.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('连接已删除')),
      );
    }
  }
}
