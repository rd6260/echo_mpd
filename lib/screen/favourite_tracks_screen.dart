import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/widgets/now_playing_card.dart';
import 'package:echo_mpd/widgets/song_more_bottom_popup_sheet_widget.dart';
import 'package:echo_mpd/widgets/track_group_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class FavouriteTracksScreen extends StatelessWidget {
  const FavouriteTracksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final queue = context.read<QueueBloc>();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(),
      bottomNavigationBar: const NowPlayingBar(),
      body: BlocBuilder<FavoritesBloc, FavoritesState>(
        builder: (context, state) {
          if (!state.loaded) {
            return const Center(child: CircularProgressIndicator());
          }
          final songs = state.songs;
          return TrackGroupView(
            artWork: _buildArtWork(),
            tracks: songs,
            type: 'PLAYLIST',
            name: 'FAVORITE TRACKS',
            emptyMessage: 'Tap ♡ on a song to add it here',
            onTrackTap: (index) =>
                queue.add(QueueReplaced(songs, startIndex: index)),
            onPlay: () => queue.add(QueueReplaced(songs)),
            onShuffle: () => queue.add(QueueReplaced(songs, shuffle: true)),
            onEnqueue: () => queue.add(SongsEnqueued(songs)),
            extraActionsBuilder: (index, song) => [
              SongAction(
                icon: Icons.heart_broken_outlined,
                label: 'Remove from Favorites',
                onTap: () =>
                    context.read<FavoritesBloc>().add(FavoriteToggled(song)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildArtWork() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.primary.withValues(alpha: 0.8)],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        Icons.favorite_rounded,
        color: Colors.white.withValues(alpha: 0.9),
        size: 48,
      ),
    );
  }
}
