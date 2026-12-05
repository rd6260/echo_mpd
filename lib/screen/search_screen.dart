import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/bloc/search/search_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/screen/artists_screen.dart';
import 'package:echo_mpd/widgets/album_card.dart';
import 'package:echo_mpd/widgets/now_playing_card.dart';
import 'package:echo_mpd/widgets/playlist_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => SearchBloc(backend: context.read<MusicBackend>()),
      child: const _SearchView(),
    );
  }
}

class _SearchView extends StatefulWidget {
  const _SearchView();

  @override
  State<_SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<_SearchView> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: const TextStyle(color: Colors.white, fontSize: 18),
          cursorColor: AppColors.primary,
          decoration: const InputDecoration(
            hintText: 'Songs, albums, artists…',
          ),
          onChanged: (q) {
            context.read<SearchBloc>().add(SearchQueryChanged(q));
            setState(() {});
          },
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                _controller.clear();
                context.read<SearchBloc>().add(const SearchQueryChanged(''));
                setState(() {});
              },
            ),
        ],
      ),
      bottomNavigationBar: const NowPlayingBar(),
      body: BlocBuilder<SearchBloc, SearchState>(
        builder: (context, state) {
          if (state.query.length < 2) {
            return const _Hint(
              icon: Icons.search,
              text: 'Type at least two characters to search',
            );
          }
          final library = context.watch<LibraryBloc>().state;
          final q = state.query.toLowerCase();
          final artists = library.artists
              .where((a) => a.name.toLowerCase().contains(q))
              .take(10)
              .toList();
          final albums = library.albums
              .where((a) => a.name.toLowerCase().contains(q))
              .take(20)
              .toList();

          if (state.status == SearchStatus.failure) {
            return _Hint(
              icon: Icons.error_outline,
              text: state.error ?? 'Search failed',
            );
          }
          if (state.status == SearchStatus.success &&
              state.songs.isEmpty &&
              artists.isEmpty &&
              albums.isEmpty) {
            return _Hint(
              icon: Icons.search_off,
              text: 'No results for "${state.query}"',
            );
          }
          return _Results(state: state, artists: artists, albums: albums);
        },
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({
    required this.state,
    required this.artists,
    required this.albums,
  });

  final SearchState state;
  final List<Artist> artists;
  final List<Album> albums;

  @override
  Widget build(BuildContext context) {
    final queue = context.read<QueueBloc>();
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (state.status == SearchStatus.loading)
          const SliverToBoxAdapter(
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (artists.isNotEmpty) ...[
          const _Header('ARTISTS'),
          SliverList.builder(
            itemCount: artists.length,
            itemBuilder: (_, i) => ArtistTile(artist: artists[i]),
          ),
        ],
        if (albums.isNotEmpty) ...[
          const _Header('ALBUMS'),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 190,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: albums.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) =>
                    SizedBox(width: 140, child: AlbumCard(album: albums[i])),
              ),
            ),
          ),
        ],
        if (state.songs.isNotEmpty) ...[
          _Header('SONGS (${state.songs.length})'),
          SliverList.builder(
            itemCount: state.songs.length,
            itemBuilder: (_, i) => PlaylistTile(
              song: state.songs[i],
              onTap: () => queue.add(SongPlayedNow(state.songs[i])),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Text(
          text,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Colors.white24),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54),
          ),
        ],
      ),
    );
  }
}
