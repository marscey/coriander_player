import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/glass_theme/glass_controls.dart';
import 'package:coriander_player/glass_theme/app_dialog.dart';
import 'package:coriander_player/library/playlist.dart';
import 'package:coriander_player/metadata/metadata_service.dart';
import 'package:coriander_player/page/uni_page.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

class ShufflePlay<T> extends StatelessWidget {
  final List<T> contentList;
  const ShufflePlay({super.key, required this.contentList});

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: "随机播放",
      onPressed: () => PlayService.instance.playbackService.shuffleAndPlay(
        contentList as List<Audio>,
      ),
      icon: const Icon(CupertinoIcons.shuffle_thick, fill: 1),
    );
  }
}

class SequentialPlay<T> extends StatelessWidget {
  final List<T> contentList;
  const SequentialPlay({super.key, required this.contentList});

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: "顺序播放",
      onPressed: () => PlayService.instance.playbackService.play(
        0,
        contentList as List<Audio>,
      ),
      icon: const Icon(CupertinoIcons.play_arrow_solid, fill: 1),
    );
  }
}

class RemoveFromLibrary extends StatelessWidget {
  const RemoveFromLibrary({super.key, required this.multiSelectController});

  final MultiSelectController<Audio> multiSelectController;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: multiSelectController,
      builder: (context, _) {
        final selected = multiSelectController.selected;
        return FilledButton.tonalIcon(
          onPressed: selected.isEmpty
              ? null
              : () {
                  showDialog(
                    context: context,
                    builder: (ctx) => AdaptiveDialog(
                      title: const Text('确认移除'),
                      content: Text('确定将 ${selected.length} 首音频从音乐库中移除吗？'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('取消'),
                        ),
                        TextButton(
                          onPressed: () async {
                            for (final audio in selected) {
                              await AudioLibrary.instance.removeAudio(audio);
                            }
                            multiSelectController.clear();
                            multiSelectController.useMultiSelectView(false);
                            Navigator.pop(ctx);
                            showTextOnSnackBar(
                              '已从音乐库移除 ${selected.length} 首音频',
                            );
                          },
                          child: Text(
                            '移除',
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                      ],
                    ),
                  );
                },
          icon: Icon(CupertinoIcons.trash_fill, fill: 1,
              color: selected.isEmpty ? null : scheme.error),
          label: Text(
            '移除 (${selected.length})',
            style: TextStyle(color: selected.isEmpty ? null : scheme.error),
          ),
          style: const ButtonStyle(
            fixedSize: WidgetStatePropertyAll(Size.fromHeight(40)),
          ),
        );
      },
    );
  }
}

class SortMethodComboBox<T> extends StatelessWidget {
  final List<T> contentList;
  final List<SortMethodDesc<T>> sortMethods;
  final SortMethodDesc<T> currSortMethod;
  final void Function(SortMethodDesc<T> sortMethod) setSortMethod;
  const SortMethodComboBox({
    super.key,
    required this.sortMethods,
    required this.contentList,
    required this.currSortMethod,
    required this.setSortMethod,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return MenuAnchor(
      style: MenuStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
      ),
      menuChildren: List.generate(
        sortMethods.length,
        (i) => MenuItemButton(
          style: const ButtonStyle(
            padding: WidgetStatePropertyAll(EdgeInsets.all(12)),
          ),
          leadingIcon: Icon(fill: 1, sortMethods[i].icon),
          child: Text(sortMethods[i].name),
          onPressed: () => setSortMethod(sortMethods[i]),
        ),
      ),
      builder: (context, menuController, _) {
        final borderRadius = BorderRadius.circular(20.0);

        return SizedBox(
          height: 40.0,
          child: Material(
            borderRadius: borderRadius,
            color: scheme.secondaryContainer,
            child: InkWell(
              hoverColor: scheme.onSecondaryContainer.withOpacity(0.08),
              borderRadius: borderRadius,
              onTap: () {
                if (menuController.isOpen) {
                  menuController.close();
                } else {
                  menuController.open();
                }
              },
              child: Padding(
                padding: const EdgeInsets.only(left: 16.0, right: 12.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(fill: 1, 
                      CupertinoIcons.sort_up_circle_fill,
                      size: 24,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 4.0),
                    Text(
                      currSortMethod.name,
                      style: TextStyle(color: scheme.onSecondaryContainer),
                    ),
                    const SizedBox(width: 4.0),
                    Icon(fill: 1, 
                      CupertinoIcons.chevron_down,
                      size: 24,
                      color: scheme.onSecondaryContainer,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class SortOrderSwitch<T> extends StatelessWidget {
  final SortOrder sortOrder;
  final void Function(SortOrder order) setSortOrder;
  const SortOrderSwitch(
      {super.key, required this.sortOrder, required this.setSortOrder});

  @override
  Widget build(BuildContext context) {
    var isAscending = sortOrder == SortOrder.ascending;
    return IconButton.filledTonal(
      tooltip: "切换排序顺序；现在：${isAscending ? "升序" : "降序"}",
      onPressed: () => setSortOrder(
        isAscending ? SortOrder.decending : SortOrder.ascending,
      ),
      icon: Icon(fill: 1, isAscending ? CupertinoIcons.arrow_up_circle_fill : CupertinoIcons.arrow_down_circle_fill),
    );
  }
}

class ContentViewSwitch<T> extends StatelessWidget {
  final ContentView contentView;
  final void Function(ContentView contentView) setContentView;
  const ContentViewSwitch(
      {super.key, required this.contentView, required this.setContentView});

  @override
  Widget build(BuildContext context) {
    var isListView = contentView == ContentView.list;
    return IconButton.filledTonal(
      tooltip: "切换页面视图；现在：${isListView ? "列表" : "表格"}",
      onPressed: () => setContentView(
        isListView ? ContentView.table : ContentView.list,
      ),
      icon: Icon(fill: 1, isListView ? CupertinoIcons.square_list_fill : CupertinoIcons.square_grid_2x2_fill),
    );
  }
}

class AddAllToPlaylist extends StatelessWidget {
  const AddAllToPlaylist({super.key, required this.multiSelectController});

  final MultiSelectController<Audio> multiSelectController;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlaylistManager.instance,
      builder: (context, _) => MenuAnchor(
        style: MenuStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
        ),
        menuChildren: List.generate(
          PlaylistManager.instance.allPlaylists.length,
          (i) => MenuItemButton(
            style: const ButtonStyle(
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 20),
              ),
            ),
            onPressed: () {
              final target = PlaylistManager.instance.allPlaylists[i];
              PlaylistManager.instance.addAudiosToPlaylist(
                target,
                multiSelectController.selected,
              );
              showTextOnSnackBar(
                "成功将${multiSelectController.selected.length}首添加到歌单「${target.name}」",
              );
            },
            child: Text(PlaylistManager.instance.allPlaylists[i].name),
          ),
        ),
        builder: (context, controller, _) => FilledButton.icon(
          onPressed: () {
            if (controller.isOpen) {
              controller.close();
            } else {
              controller.open();
            }
          },
          icon: const Icon(CupertinoIcons.plus, fill: 1),
          label: const Text("添加到歌单"),
          style: const ButtonStyle(
            fixedSize: WidgetStatePropertyAll(Size.fromHeight(40)),
          ),
        ),
      ),
    );
  }
}

class MultiSelectSelectOrClearAll<T> extends StatelessWidget {
  final MultiSelectController<T> multiSelectController;
  final List<T> contentList;

  const MultiSelectSelectOrClearAll(
      {super.key,
      required this.multiSelectController,
      required this.contentList});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: multiSelectController,
      builder: (context, _) => IconButton.filledTonal(
        tooltip: multiSelectController.selected.isEmpty ? "全选" : "取消全选",
        onPressed: () {
          if (multiSelectController.selected.isEmpty) {
            multiSelectController.selectAll(contentList);
          } else {
            multiSelectController.clear();
          }
        },
        icon: Icon(fill: 1, 
          multiSelectController.selected.isEmpty
              ? CupertinoIcons.checkmark_square_fill
              : CupertinoIcons.xmark_square_fill,
        ),
      ),
    );
  }
}

class MultiSelectExit<T> extends StatelessWidget {
  const MultiSelectExit({super.key, required this.multiSelectController});

  final MultiSelectController<T> multiSelectController;

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: "退出多选视图",
      onPressed: () {
        multiSelectController.useMultiSelectView(false);
        multiSelectController.clear();
      },
      icon: const Icon(CupertinoIcons.xmark, fill: 1),
    );
  }
}

class BatchScrapeMetadata extends StatelessWidget {
  const BatchScrapeMetadata({super.key, required this.multiSelectController});

  final MultiSelectController<Audio> multiSelectController;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: multiSelectController,
      builder: (context, _) {
        final selected = multiSelectController.selected;
        return FilledButton.tonalIcon(
          onPressed: selected.isEmpty
              ? null
              : () => _startBatchScrape(context, selected),
          icon: const Icon(CupertinoIcons.search, fill: 1),
          label: Text('刮削 (${selected.length})'),
          style: const ButtonStyle(
            fixedSize: WidgetStatePropertyAll(Size.fromHeight(40)),
          ),
        );
      },
    );
  }

  void _startBatchScrape(BuildContext context, Set<Audio> audios) {
    final scheme = Theme.of(context).colorScheme;
    int completed = 0;
    final total = audios.length;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AdaptiveDialog(
            title: const Text("批量刮削元数据"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppProgressBar(value: total > 0 ? completed / total : 0),
                const SizedBox(height: 12),
                Text("已完成 $completed / $total"),
              ],
            ),
            actions: [
              if (completed >= total)
                TextButton(
                  onPressed: () {
                    AudioLibrary.instance.notifyUpdated();
                    PlayService.instance.playbackService.refreshNowPlaying();
                    Navigator.pop(ctx);
                  },
                  child: const Text("完成"),
                ),
            ],
          );
        },
      ),
    );

    for (final audio in audios) {
      MetadataService.instance.scrapeAndApply(audio: audio).then((_) {
        completed++;
        audio.clearCoverCache();
        if (completed >= total) {
          showTextOnSnackBar("批量刮削完成：$total 首音频");
        }
      }).catchError((_) {
        completed++;
      });
    }
  }
}
