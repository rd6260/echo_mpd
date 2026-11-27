import 'package:echo_mpd/bloc/playlists/playlist_detail_bloc.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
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
          PlaylistDetailBloc(mpd: context.read<MpdRepository>(), name: name),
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
              onSelected: (value) =>
                  value == 'rename' ? _rename(context) : _delete(context),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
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
                      child: const Icon(
                        Icons.queue_music,
                        color: Colors.white54,
                        size: 48,
                      ),
                    )
                  : AlbumArt(song: songs.first, size: 130),
              tracks: songs,
              type: 'PLAYLIST',
              name: name,
              emptyMessage: 'This playlist is empty',
              onTrackTap: (index) =>
                  queue.add(QueueReplaced(songs, startIndex: index)),
              onPlay: () => playlists.add(PlaylistPlayed(name)),
              onShuffle: () =>
                  playlists.add(PlaylistPlayed(name, shuffle: true)),
              onEnqueue: () => playlists.add(PlaylistEnqueued(name)),
              onReorder: (oldIndex, newIndex) => context
                  .read<PlaylistDetailBloc>()
                  .add(PlaylistSongReordered(oldIndex, newIndex)),
              extraActionsBuilder: (index, song) => [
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
