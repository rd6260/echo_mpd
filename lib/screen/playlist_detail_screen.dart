import 'package:echo_mpd/bloc/playlists/playlist_detail_bloc.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:echo_mpd/widgets/now_playing_card.dart';
import 'package:echo_mpd/widgets/song_more_bottom_popup_sheet_widget.dart';
import 'package:echo_mpd/widgets/track_group_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PlaylistDetailScreen extends StatelessWidget {
  const PlaylistDetailScreen({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) =>
          PlaylistDetailBloc(backend: context.read<MusicBackend>(), name: name),
      child: _PlaylistDetailView(name: name),
    );
  }
}

class _PlaylistDetailView extends StatelessWidget {
  const _PlaylistDetailView({required this.name});
  final String name;

  Future<void> _rename(BuildContext context) async {
    final newName = await showTextInputDialog(
      context,
      title: 'Rename playlist',
      initialValue: name,
      confirmLabel: 'Rename',
    );
    if (newName == null || newName == name || !context.mounted) return;
    context.read<PlaylistsBloc>().add(PlaylistRenamed(name, newName));
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailScreen(name: newName),
      ),
    );
  }

  /// Edits the rules; a renamed playlist reopens under its new name.
  Future<void> _editRules(BuildContext context, PlaylistInfo info) async {
    final saved = await AppNavigator.rulePlaylist(context, playlist: info);
    if (saved == null || !context.mounted) return;
    if (saved.name != name) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PlaylistDetailScreen(name: saved.name),
        ),
      );
    } else {
      context.read<PlaylistDetailBloc>().add(const PlaylistDetailRequested());
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete playlist',
      message: 'Delete "$name"? This can\'t be undone.',
    );
    if (!ok || !context.mounted) return;
    context.read<PlaylistsBloc>().add(PlaylistDeleted(name));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final queue = context.read<QueueBloc>();
    final playlists = context.read<PlaylistsBloc>();
    final info = context.select<PlaylistsBloc, PlaylistInfo?>(
      (b) => b.state.playlists.where((p) => p.name == name).firstOrNull,
    );
    final rules = info?.rules;

    return BlocListener<PlaylistDetailBloc, PlaylistDetailState>(
      listenWhen: (a, b) => b.message != null && a.message != b.message,
      listener: (context, state) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(state.message!.text),
          backgroundColor: AppColors.primary,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          actions: [
            PopupMenuButton<String>(
              color: AppColors.surfaceHigh,
              onSelected: (value) => switch (value) {
                'rules' => _editRules(context, info!),
                'rename' => _rename(context),
                _ => _delete(context),
              },
              itemBuilder: (_) => [
                if (rules != null)
                  const PopupMenuItem(
                    value: 'rules',
                    child: Text('Edit rules'),
                  ),
                const PopupMenuItem(value: 'rename', child: Text('Rename')),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
        bottomNavigationBar: const NowPlayingBar(),
        body: BlocBuilder<PlaylistDetailBloc, PlaylistDetailState>(
          builder: (context, state) {
            if (state.status == PlaylistDetailStatus.loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.status == PlaylistDetailStatus.failure) {
              return Center(
                child: TextButton(
                  onPressed: () => context.read<PlaylistDetailBloc>().add(
                    const PlaylistDetailRequested(),
                  ),
                  child: const Text(
                    'Failed to load playlist. Retry',
                    style: TextStyle(color: AppColors.primary),
                  ),
                ),
              );
            }
            final songs = state.songs;
            return TrackGroupView(
              artWork: songs.isEmpty
                  ? Container(
                      color: AppColors.surfaceHigh,
                      child: Icon(
                        rules != null
                            ? Icons.auto_awesome_rounded
                            : Icons.queue_music,
                        color: Colors.white54,
                        size: 48,
                      ),
                    )
                  : AlbumArt(song: songs.first, size: 130),
              tracks: songs,
              type: rules != null ? 'RULE-BASED PLAYLIST' : 'PLAYLIST',
              name: name,
              // The rules, in place of an artist; tap to change them.
              artist: rules?.summary,
              onArtistTap: rules == null
                  ? null
                  : () => _editRules(context, info!),
              emptyMessage: rules != null
                  ? 'No tracks match the rules yet'
                  : 'This playlist is empty',
              onTrackTap: (index) =>
                  queue.add(QueueReplaced(songs, startIndex: index)),
              onPlay: () => playlists.add(PlaylistPlayed(name)),
              onShuffle: () =>
                  playlists.add(PlaylistPlayed(name, shuffle: true)),
              onEnqueue: () => playlists.add(PlaylistEnqueued(name)),
              // The rules decide what is in a rule-based playlist, and in
              // which order.
              onReorder: rules != null
                  ? null
                  : (oldIndex, newIndex) => context
                        .read<PlaylistDetailBloc>()
                        .add(PlaylistSongReordered(oldIndex, newIndex)),
              extraActionsBuilder: rules != null
                  ? null
                  : (index, song) => [
                      SongAction(
                        icon: Icons.playlist_remove,
                        label: 'Remove from Playlist',
                        onTap: () => context.read<PlaylistDetailBloc>().add(
                          PlaylistSongRemoved(index),
                        ),
                      ),
                    ],
            );
          },
        ),
      ),
    );
  }
}
