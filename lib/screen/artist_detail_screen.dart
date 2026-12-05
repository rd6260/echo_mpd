import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/utils/time_format_utils.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/album_card.dart';
import 'package:echo_mpd/widgets/now_playing_card.dart';
import 'package:echo_mpd/widgets/playlist_tile.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:echo_mpd/widgets/download_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ArtistDetailScreen extends StatelessWidget {
  const ArtistDetailScreen({super.key, required this.artistName});

  final String artistName;

  @override
  Widget build(BuildContext context) {
    final artist = context.select<LibraryBloc, Artist?>(
      (b) => b.state.artistByName(artistName),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(),
      bottomNavigationBar: const NowPlayingBar(),
      body: artist == null
          ? const Center(
              child: Text(
                'Artist not found',
                style: TextStyle(color: Colors.white54),
              ),
            )
          : _ArtistBody(artist: artist),
    );
  }
}

class _ArtistBody extends StatelessWidget {
  const _ArtistBody({required this.artist});
  final Artist artist;

  @override
  Widget build(BuildContext context) {
    final queue = context.read<QueueBloc>();
    final songs = artist.songs;
    final total = songs.fold<Duration>(Duration.zero, (t, s) => t + s.length);

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(
              children: [
                SizedBox(
                  width: 110,
                  height: 110,
                  child: AlbumArt(
                    song: artist.albums.first.coverSong,
                    size: 110,
                    borderRadius: 55,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ARTIST',
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                      Text(
                        artist.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${artist.albums.length} albums  •  ${songs.length} songs'
                        '  •  ${secondsToTimeString(total.inSeconds)}',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          PillButton(
                            icon: Icons.play_arrow,
                            label: 'Play',
                            filled: true,
                            onTap: () => queue.add(QueueReplaced(songs)),
                          ),
                          PillButton(
                            icon: Icons.shuffle,
                            onTap: () =>
                                queue.add(QueueReplaced(songs, shuffle: true)),
                          ),
                          PillButton(
                            icon: Icons.queue_music,
                            onTap: () => queue.add(SongsEnqueued(songs)),
                          ),
                          DownloadButton(tracks: songs),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const _Header('ALBUMS'),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: artist.albums.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) => SizedBox(
                width: 140,
                child: AlbumCard(
                  album: artist.albums[index],
                  showArtist: false,
                ),
              ),
            ),
          ),
        ),
        const _Header('SONGS'),
        SliverList.builder(
          itemCount: songs.length,
          itemBuilder: (context, index) => PlaylistTile(
            song: songs[index],
            onTap: () => queue.add(QueueReplaced(songs, startIndex: index)),
          ),
        ),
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
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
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
