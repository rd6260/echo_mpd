import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/widgets/album_card.dart';
import 'package:echo_mpd/widgets/offline_chip.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TabPage(
      title: 'Home',
      actions: const [
        Padding(padding: EdgeInsets.only(bottom: 6), child: OfflineChip()),
      ],
      onRefresh: () async {
        context.read<LibraryBloc>().add(const LibraryRequested(force: true));
        context.read<FavoritesBloc>().add(const FavoritesRefreshed());
        context.read<PlaylistsBloc>().add(const PlaylistsRefreshed());
      },
      slivers: [
        const _SectionTitle('FAVORITES'),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid.count(
            crossAxisCount: 2,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            children: [
              BlocSelector<FavoritesBloc, FavoritesState, int>(
                selector: (s) => s.songs.length,
                builder: (context, count) => _StatCard(
                  count: count,
                  label: count == 1 ? 'Track' : 'Tracks',
                  icon: Icons.favorite_rounded,
                  filled: true,
                  onTap: () => AppNavigator.favorites(context),
                ),
              ),
              BlocSelector<PlaylistsBloc, PlaylistsState, int>(
                selector: (s) => s.playlists.length,
                builder: (context, count) => _StatCard(
                  count: count,
                  label: count == 1 ? 'Playlist' : 'Playlists',
                  icon: Icons.queue_music_rounded,
                  onTap: () =>
                      context.read<TabCubit>().select(MainTab.playlists),
                ),
              ),
            ],
          ),
        ),
        const _SectionTitle('RECENTLY ADDED'),
        const SliverToBoxAdapter(child: _RecentlyAdded()),
        const _SectionTitle('LIBRARY'),
        const SliverToBoxAdapter(child: _LibrarySummary()),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.grey,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.count,
    required this.label,
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  final int count;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? AppColors.primary : AppColors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            Positioned(
              right: 12,
              top: 12,
              child: Icon(
                icon,
                color: Colors.white.withValues(alpha: filled ? 0.5 : 0.25),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 48,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentlyAdded extends StatelessWidget {
  const _RecentlyAdded();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LibraryBloc, LibraryState>(
      builder: (context, state) {
        if (state.status == LibraryStatus.loading ||
            state.status == LibraryStatus.initial) {
          return const SizedBox(
            height: 190,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final albums = state.recentlyAdded();
        if (albums.isEmpty) {
          return const SizedBox(
            height: 60,
            child: Center(
              child: Text(
                'Nothing here yet',
                style: TextStyle(color: Colors.white54),
              ),
            ),
          );
        }
        return SizedBox(
          height: 190,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: albums.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) =>
                SizedBox(width: 140, child: AlbumCard(album: albums[index])),
          ),
        );
      },
    );
  }
}

class _LibrarySummary extends StatelessWidget {
  const _LibrarySummary();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LibraryBloc, LibraryState>(
      builder: (context, state) {
        Widget stat(String value, String label, MainTab tab) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.read<TabCubit>().select(tab),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        );

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    stat('${state.songs.length}', 'Tracks', MainTab.tracks),
                    stat('${state.albums.length}', 'Albums', MainTab.albums),
                    stat('${state.artists.length}', 'Artists', MainTab.artists),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: state.songs.isEmpty
                        ? null
                        : () => context.read<QueueBloc>().add(
                            const LibraryShuffled(),
                          ),
                    icon: const Icon(Icons.shuffle, color: AppColors.primary),
                    label: const Text(
                      'Shuffle entire library',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
