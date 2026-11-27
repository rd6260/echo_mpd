import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/library_state_builder.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ArtistsScreen extends StatefulWidget {
  const ArtistsScreen({super.key});

  @override
  State<ArtistsScreen> createState() => _ArtistsScreenState();
}

class _ArtistsScreenState extends State<ArtistsScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LibraryStateBuilder(
      title: 'Artists',
      isEmpty: (s) => s.artists.isEmpty,
      emptyMessage: 'No artists in the library',
      builder: (context, state) => TabPage(
        title: 'Artists',
        subtitle: '${state.artists.length} artists',
        onRefresh: () async => context.read<LibraryBloc>().add(
          const LibraryRequested(force: true),
        ),
        slivers: [
          SliverList.builder(
            itemCount: state.artists.length,
            itemBuilder: (context, index) =>
                ArtistTile(artist: state.artists[index]),
          ),
        ],
      ),
    );
  }
}

class ArtistTile extends StatelessWidget {
  const ArtistTile({super.key, required this.artist});
  final Artist artist;

  @override
  Widget build(BuildContext context) {
    final albums = artist.albums.length;
    final songs = artist.songCount;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: SizedBox(
        width: 50,
        height: 50,
        child: AlbumArt(
          song: artist.albums.first.coverSong,
          size: 50,
          borderRadius: 25,
        ),
      ),
      title: Text(
        artist.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      subtitle: Text(
        '$albums ${albums == 1 ? 'album' : 'albums'}  •  '
        '$songs ${songs == 1 ? 'song' : 'songs'}',
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      ),
      onTap: () => AppNavigator.artist(context, artist.name),
    );
  }
}
