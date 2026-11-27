import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/widgets/library_state_builder.dart';
import 'package:echo_mpd/widgets/playlist_tile.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class TracksScreen extends StatefulWidget {
  const TracksScreen({super.key});

  @override
  State<TracksScreen> createState() => _TracksScreenState();
}

class _TracksScreenState extends State<TracksScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LibraryStateBuilder(
      title: 'Tracks',
      isEmpty: (s) => s.songs.isEmpty,
      emptyMessage: 'No tracks in the library',
      builder: (context, state) {
        final queue = context.read<QueueBloc>();
        return TabPage(
          title: 'Tracks',
          subtitle: '${state.songs.length} songs',
          onRefresh: () async => context.read<LibraryBloc>().add(
            const LibraryRequested(force: true),
          ),
          actions: [
            PillButton(
              icon: Icons.shuffle,
              onTap: () => queue.add(const LibraryShuffled()),
            ),
          ],
          slivers: [
            SliverList.builder(
              itemCount: state.songs.length,
              itemBuilder: (context, index) {
                final song = state.songs[index];
                return PlaylistTile(
                  song: song,
                  onTap: () => queue.add(SongPlayedNow(song)),
                );
              },
            ),
          ],
        );
      },
    );
  }
}
