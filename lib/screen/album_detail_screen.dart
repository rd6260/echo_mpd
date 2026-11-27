import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:echo_mpd/widgets/now_playing_card.dart';
import 'package:echo_mpd/widgets/track_group_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AlbumDetailScreen extends StatelessWidget {
  const AlbumDetailScreen({super.key, required this.albumId});

  final String albumId;

  @override
  Widget build(BuildContext context) {
    final album = context.select<LibraryBloc, Album?>(
      (b) => b.state.albumById(albumId),
    );
    final queue = context.read<QueueBloc>();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        actions: [
          if (album != null)
            IconButton(
              tooltip: 'Add to playlist',
              icon: const Icon(Icons.playlist_add),
              onPressed: () => showAddToPlaylistSheet(context, album.songs),
            ),
        ],
      ),
      bottomNavigationBar: const NowPlayingBar(),
      body: album == null
          ? const Center(
              child: Text(
                'Album not found',
                style: TextStyle(color: Colors.white54),
              ),
            )
          : TrackGroupView(
              artWork: AlbumArt(song: album.coverSong, size: 130),
              tracks: album.songs,
              type: 'ALBUM',
              name: album.name,
              artist: album.artist,
              onArtistTap: () => AppNavigator.artist(context, album.artist),
              year: album.year,
              showTrackNumbers: true,
              onTrackTap: (index) =>
                  queue.add(QueueReplaced(album.songs, startIndex: index)),
              onPlay: () => queue.add(QueueReplaced(album.songs)),
              onShuffle: () =>
                  queue.add(QueueReplaced(album.songs, shuffle: true)),
              onEnqueue: () => queue.add(SongsEnqueued(album.songs)),
            ),
    );
  }
}
