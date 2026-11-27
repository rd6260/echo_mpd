import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/screen/lyrics_screen.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/player_controls.dart';
import 'package:echo_mpd/widgets/song_more_bottom_popup_sheet_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  void _openLyrics(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const LyricsScreen()));
  }

  void _openQueue(BuildContext context) {
    context.read<TabCubit>().select(MainTab.queue);
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final hasSong = context.select<PlayerBloc, bool>(
      (b) => b.state.song != null,
    );

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down, size: 32),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            tooltip: 'Lyrics',
            icon: const Icon(Icons.lyrics_outlined),
            onPressed: hasSong ? () => _openLyrics(context) : null,
          ),
          IconButton(
            tooltip: 'Queue',
            icon: const Icon(Icons.queue_music),
            onPressed: () => _openQueue(context),
          ),
        ],
      ),
      body: SafeArea(
        child: GestureDetector(
          // Swipe down to close.
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) > 600) Navigator.of(context).pop();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: BlocBuilder<PlayerBloc, PlayerState>(
              buildWhen: (a, b) => a.song != b.song,
              builder: (context, state) {
                final current = state.song;
                return Column(
                  children: [
                    const SizedBox(height: 24),
                    Expanded(
                      flex: 3,
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: GestureDetector(
                            onTap: current == null
                                ? null
                                : () => _openLyrics(context),
                            // Horizontal swipe on the cover skips tracks.
                            onHorizontalDragEnd: (d) {
                              final v = d.primaryVelocity ?? 0;
                              final player = context.read<PlayerBloc>();
                              if (v < -400) {
                                player.add(const NextRequested());
                              } else if (v > 400) {
                                player.add(const PreviousRequested());
                              }
                            },
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.15,
                                    ),
                                    blurRadius: 40,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: AlbumArt(
                                song: current,
                                borderRadius: 12,
                                showPlaceholderLabel: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                current?.displayTitle ?? 'Not Available',
                                overflow: TextOverflow.fade,
                                softWrap: false,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              GestureDetector(
                                onTap: current == null
                                    ? null
                                    : () => AppNavigator.artistOfSong(
                                        context,
                                        current,
                                      ),
                                child: Text(
                                  current?.displayArtist ?? 'Not Available',
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    color: AppColors.primary,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: current == null
                                    ? null
                                    : () => AppNavigator.albumOfSong(
                                        context,
                                        current,
                                      ),
                                child: Text(
                                  current?.album?.firstOrNull ?? '',
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        BlocBuilder<FavoritesBloc, FavoritesState>(
                          buildWhen: (a, b) =>
                              a.contains(current) != b.contains(current),
                          builder: (context, favorites) {
                            final isFav = favorites.contains(current);
                            return IconButton(
                              onPressed: current == null
                                  ? null
                                  : () => context.read<FavoritesBloc>().add(
                                      FavoriteToggled(current),
                                    ),
                              icon: Icon(
                                isFav ? Icons.favorite : Icons.favorite_border,
                                color: isFav ? AppColors.primary : Colors.white,
                                size: 28,
                              ),
                            );
                          },
                        ),
                        IconButton(
                          onPressed: current == null
                              ? null
                              : () => showSongActions(context, current),
                          icon: const Icon(
                            Icons.more_vert,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const PlayerProgress(),
                    const SizedBox(height: 20),
                    const ControlButtonsWidget(),
                    const SizedBox(height: 12),
                    const VolumeControl(),
                    const SizedBox(height: 24),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
