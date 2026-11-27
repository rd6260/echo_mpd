import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/utils/time_format_utils.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:echo_mpd/widgets/playlist_tile.dart';
import 'package:echo_mpd/widgets/song_more_bottom_popup_sheet_widget.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollOffset = ValueNotifier(0.0);

  static const double _headerHeight = 170;
  static const double _tileExtent = 58;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(
      () => _scrollOffset.value = _scrollController.offset,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  void _scrollToCurrent(List<MpdSong> queue) {
    final current = context.read<PlayerBloc>().state.song;
    final index = queue.indexWhere((s) => s.id == current?.id);
    if (index == -1 || !_scrollController.hasClients) return;
    final target = _headerHeight + 40 + index * _tileExtent - 200;
    _scrollController.animateTo(
      target.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _onMenuSelected(String value) async {
    final queue = context.read<QueueBloc>();
    switch (value) {
      case 'save':
        final name = await showTextInputDialog(
          context,
          title: 'Save queue as playlist',
          hint: 'Playlist name',
        );
        if (name != null) queue.add(QueueSavedAsPlaylist(name));
      case 'clear':
        final ok = await showConfirmDialog(
          context,
          title: 'Clear queue',
          message: 'Remove all songs from the queue?',
          confirmLabel: 'Clear',
        );
        if (ok) queue.add(const QueueCleared());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: BlocBuilder<QueueBloc, QueueState>(
        buildWhen: (a, b) => a.songs != b.songs,
        builder: (context, state) => _buildQueue(state.songs),
      ),
    );
  }

  Widget _buildQueue(List<MpdSong> queue) {
    final total = queue.fold<int>(0, (t, s) => t + s.length.inSeconds);
    return Stack(
      children: [
        CustomScrollView(
          controller: _scrollController,
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                height: _headerHeight,
                alignment: Alignment.topLeft,
                padding: const EdgeInsets.only(top: 80, left: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Queue',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (queue.isNotEmpty)
                      Text(
                        '${queue.length} songs  •  ${secondsToTimeString(total)}',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 13,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
            if (queue.isEmpty)
              const SliverMessage(
                icon: Icons.queue_music,
                message: 'The queue is empty.\nAdd songs from your library.',
              )
            else
              SliverReorderableList(
                itemCount: queue.length,
                onReorder: (oldIndex, newIndex) => context
                    .read<QueueBloc>()
                    .add(QueueReordered(oldIndex, newIndex)),
                itemBuilder: (context, index) => _buildTile(queue, index),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: kIslandClearance)),
          ],
        ),
        ValueListenableBuilder<double>(
          valueListenable: _scrollOffset,
          builder: (context, offset, child) {
            final top = (148 - offset).clamp(
              MediaQuery.paddingOf(context).top + 8,
              148.0,
            );
            return Positioned(top: top, left: 16, right: 16, child: child!);
          },
          child: _ControlBar(
            onMenuSelected: _onMenuSelected,
            onLocate: () => _scrollToCurrent(queue),
            enabled: queue.isNotEmpty,
          ),
        ),
      ],
    );
  }

  Widget _buildTile(List<MpdSong> queue, int index) {
    final song = queue[index];
    final bloc = context.read<QueueBloc>();
    return Dismissible(
      key: ValueKey('queue-${song.id ?? song.file}-$index'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 32),
        color: AppColors.primary.withValues(alpha: 0.8),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => bloc.add(QueueSongRemoved(song)),
      child: ReorderableDelayedDragStartListener(
        index: index,
        child: PlaylistTile(
          song: song,
          match: CurrentSongMatch.queueId,
          onTap: () => bloc.add(QueueSongTapped(song)),
          extraActions: [
            SongAction(
              icon: Icons.remove_circle_outline,
              label: 'Remove from Queue',
              onTap: () => bloc.add(QueueSongRemoved(song)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ControlBar extends StatelessWidget {
  const _ControlBar({
    required this.onMenuSelected,
    required this.onLocate,
    required this.enabled,
  });

  final ValueChanged<String> onMenuSelected;
  final VoidCallback onLocate;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: Colors.grey[900]?.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          PopupMenuButton<String>(
            enabled: enabled,
            icon: const Icon(Icons.menu, color: Colors.white, size: 20),
            color: AppColors.surfaceHigh,
            onSelected: onMenuSelected,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'save', child: Text('Save as playlist')),
              PopupMenuItem(value: 'clear', child: Text('Clear queue')),
            ],
          ),
          IconButton(
            tooltip: 'Show current song',
            onPressed: enabled ? onLocate : null,
            icon: const Icon(Icons.my_location, color: Colors.white, size: 20),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Shuffle queue',
            icon: const Icon(Icons.shuffle, color: AppColors.primary, size: 20),
            onPressed: enabled
                ? () => context.read<QueueBloc>().add(const QueueShuffled())
                : null,
          ),
          AspectRatio(
            aspectRatio: 1,
            child: BlocSelector<PlayerBloc, PlayerState, bool>(
              selector: (s) => s.isPlaying,
              builder: (context, isPlaying) => Material(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: enabled
                      ? () => context.read<PlayerBloc>().add(
                          const PlayPauseToggled(),
                        )
                      : null,
                  child: Icon(
                    isPlaying ? Icons.pause : Icons.play_arrow,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
