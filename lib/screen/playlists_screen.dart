import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  Future<void> _saveQueue(BuildContext context) async {
    final queue = context.read<QueueBloc>();
    if (queue.state.songs.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('The queue is empty')));
      return;
    }
    final name = await showTextInputDialog(
      context,
      title: 'Save queue as playlist',
      hint: 'Playlist name',
    );
    if (name != null) queue.add(QueueSavedAsPlaylist(name));
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlaylistsBloc, PlaylistsState>(
      builder: (context, state) {
        return TabPage(
          title: 'Playlists',
          onRefresh: () async =>
              context.read<PlaylistsBloc>().add(const PlaylistsRefreshed()),
          actions: [
            PillButton(
              icon: Icons.playlist_add,
              label: 'Save queue',
              onTap: () => _saveQueue(context),
            ),
          ],
          slivers: [
            const SliverToBoxAdapter(child: _FavoritesTile()),
            const SliverToBoxAdapter(
              child: Divider(
                color: AppColors.divider,
                indent: 20,
                endIndent: 20,
              ),
            ),
            if (!state.loaded)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (state.playlists.isEmpty)
              const SliverMessage(
                icon: Icons.queue_music,
                message:
                    'No playlists yet.\nSave the queue or add songs to a new playlist.',
              )
            else
              SliverList.builder(
                itemCount: state.playlists.length,
                itemBuilder: (context, index) =>
                    _PlaylistTile(playlist: state.playlists[index]),
              ),
          ],
        );
      },
    );
  }
}

class _FavoritesTile extends StatelessWidget {
  const _FavoritesTile();

  @override
  Widget build(BuildContext context) {
    final count = context.select<FavoritesBloc, int>(
      (b) => b.state.songs.length,
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.favorite_rounded, color: Colors.white),
      ),
      title: const Text(
        'Favorite Tracks',
        style: TextStyle(color: Colors.white, fontSize: 16),
      ),
      subtitle: Text(
        '$count ${count == 1 ? 'song' : 'songs'}',
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      ),
      onTap: () => AppNavigator.favorites(context),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({required this.playlist});
  final PlaylistModified playlist;

  Future<void> _onAction(BuildContext context, String action) async {
    final bloc = context.read<PlaylistsBloc>();
    final name = playlist.playlist;
    switch (action) {
      case 'play':
        bloc.add(PlaylistPlayed(name));
      case 'shuffle':
        bloc.add(PlaylistPlayed(name, shuffle: true));
      case 'enqueue':
        bloc.add(PlaylistEnqueued(name));
      case 'rename':
        final newName = await showTextInputDialog(
          context,
          title: 'Rename playlist',
          initialValue: name,
          confirmLabel: 'Rename',
        );
        if (newName != null) bloc.add(PlaylistRenamed(name, newName));
      case 'delete':
        if (await showConfirmDialog(
          context,
          title: 'Delete playlist',
          message: 'Delete "$name"? This can\'t be undone.',
        )) {
          bloc.add(PlaylistDeleted(name));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final modified = playlist.lastModified;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 20, right: 8),
      leading: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.queue_music, color: Colors.white70),
      ),
      title: Text(
        playlist.playlist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      subtitle: modified == null
          ? null
          : Text(
              'Modified ${modified.toLocal().toString().substring(0, 10)}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
      onTap: () => AppNavigator.playlist(context, playlist.playlist),
      trailing: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: Colors.white54),
        color: AppColors.surfaceHigh,
        onSelected: (a) => _onAction(context, a),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'play', child: Text('Play')),
          PopupMenuItem(value: 'shuffle', child: Text('Shuffle')),
          PopupMenuItem(value: 'enqueue', child: Text('Add to queue')),
          PopupMenuItem(value: 'rename', child: Text('Rename')),
          PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}
