import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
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

  Future<void> _new(BuildContext context) async {
    final backend = context.read<BackendRouter>();
    final rules = backend.capabilities.rulePlaylists;
    final offline = backend.isOffline;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF0D0D0D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                'New playlist',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (rules)
              _NewOption(
                icon: Icons.auto_awesome_rounded,
                title: 'Rule-based',
                subtitle: offline
                    ? 'Needs the server, which is offline'
                    : 'Fills itself from rules on title, artist, genre, '
                          'date… and keeps up with the library',
                enabled: !offline,
                onTap: () => Navigator.of(context).pop('rules'),
              ),
            _NewOption(
              icon: Icons.playlist_add_rounded,
              title: 'From the queue',
              subtitle: 'Saves the songs in the queue now',
              onTap: () => Navigator.of(context).pop('queue'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'rules':
        final saved = await AppNavigator.rulePlaylist(context);
        if (saved != null && context.mounted) {
          AppNavigator.playlist(context, saved.name);
        }
      case 'queue':
        await _saveQueue(context);
    }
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
              icon: Icons.add_rounded,
              label: 'New',
              onTap: () => _new(context),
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
                    'No playlists yet.\nTap New, or add songs to a new playlist.',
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
  final PlaylistInfo playlist;

  Future<void> _onAction(BuildContext context, String action) async {
    final bloc = context.read<PlaylistsBloc>();
    final name = playlist.name;
    switch (action) {
      case 'play':
        bloc.add(PlaylistPlayed(name));
      case 'shuffle':
        bloc.add(PlaylistPlayed(name, shuffle: true));
      case 'enqueue':
        bloc.add(PlaylistEnqueued(name));
      case 'rules':
        await AppNavigator.rulePlaylist(context, playlist: playlist);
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
    final rules = playlist.rules;
    final count = playlist.trackCount;
    final subtitle = rules != null
        ? [
            if (count != null) '$count ${count == 1 ? 'song' : 'songs'}',
            rules.summary,
          ].join(' · ')
        : modified == null
        ? null
        : 'Modified ${modified.toLocal().toString().substring(0, 10)}';
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 20, right: 8),
      leading: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: rules != null
              ? AppColors.primary.withValues(alpha: 0.18)
              : AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          rules != null ? Icons.auto_awesome_rounded : Icons.queue_music,
          color: rules != null ? AppColors.primary : Colors.white70,
        ),
      ),
      title: Text(
        playlist.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
      onTap: () => AppNavigator.playlist(context, playlist.name),
      trailing: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: Colors.white54),
        color: AppColors.surfaceHigh,
        onSelected: (a) => _onAction(context, a),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'play', child: Text('Play')),
          const PopupMenuItem(value: 'shuffle', child: Text('Shuffle')),
          const PopupMenuItem(value: 'enqueue', child: Text('Add to queue')),
          if (rules != null)
            const PopupMenuItem(value: 'rules', child: Text('Edit rules')),
          const PopupMenuItem(value: 'rename', child: Text('Rename')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}

class _NewOption extends StatelessWidget {
  const _NewOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: ListTile(
        enabled: enabled,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: AppColors.primary),
        ),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        onTap: onTap,
      ),
    );
  }
}
