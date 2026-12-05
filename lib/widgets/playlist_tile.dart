import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/utils/time_format_utils.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/song_more_bottom_popup_sheet_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// How a tile decides whether it represents the song that is playing.
enum CurrentSongMatch {
  /// Same file (library, playlists).
  file,

  /// Same queue id (the queue may contain the same file twice).
  queueId,
}

/// A song row with album art (or track number), title, artist, duration and a
/// "more" button. Highlights itself when it is the current song.
class PlaylistTile extends StatelessWidget {
  const PlaylistTile({
    super.key,
    required this.song,
    required this.onTap,
    this.match = CurrentSongMatch.file,
    this.extraActions = const [],
    this.trackNumber,
    this.trailing,
  });

  final Track song;
  final VoidCallback onTap;
  final CurrentSongMatch match;
  final List<SongAction> extraActions;

  /// When set, shows this number instead of the album art (album view).
  final int? trackNumber;

  /// Extra widget after the "more" button (e.g. a drag handle).
  final Widget? trailing;

  bool _isCurrent(Track? current) {
    if (current == null) return false;
    return switch (match) {
      CurrentSongMatch.file => current.file == song.file,
      CurrentSongMatch.queueId =>
        current.id != null ? current.id == song.id : current.file == song.file,
    };
  }

  @override
  Widget build(BuildContext context) {
    return BlocSelector<PlayerBloc, PlayerState, bool>(
      selector: (state) => _isCurrent(state.song),
      builder: (context, isPlaying) {
        const primary = AppColors.primary;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              onLongPress: () =>
                  showSongActions(context, song, extraActions: extraActions),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: isPlaying
                      ? const Color(0xFF1A0F0F)
                      : Colors.transparent,
                  border: Border.all(
                    color: isPlaying
                        ? primary.withValues(alpha: 0.4)
                        : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    _buildLeading(isPlaying),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.displayTitle,
                            style: TextStyle(
                              color: isPlaying ? primary : Colors.white,
                              fontSize: 16,
                              fontWeight: isPlaying
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Row(
                            children: [
                              _DownloadedMark(song: song),
                              Expanded(
                                child: Text(
                                  song.displayArtist,
                                  style: TextStyle(
                                    color: isPlaying
                                        ? primary.withValues(alpha: 0.9)
                                        : Colors.white70,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (song.length > Duration.zero)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          secondsToTimeString(song.length.inSeconds),
                          style: TextStyle(
                            color: isPlaying
                                ? primary.withValues(alpha: 0.8)
                                : Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    IconButton(
                      icon: Icon(
                        Icons.more_vert,
                        color: isPlaying
                            ? primary.withValues(alpha: 0.8)
                            : Colors.white54,
                        size: 20,
                      ),
                      onPressed: () => showSongActions(
                        context,
                        song,
                        extraActions: extraActions,
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLeading(bool isPlaying) {
    if (trackNumber != null) {
      return SizedBox(
        width: 32,
        height: 50,
        child: Center(
          child: isPlaying
              ? const Icon(Icons.graphic_eq, color: AppColors.primary, size: 20)
              : Text(
                  trackNumber! > 0 ? '$trackNumber' : '–',
                  style: const TextStyle(color: Colors.white54, fontSize: 14),
                ),
        ),
      );
    }
    return SizedBox(
      width: 50,
      height: 50,
      child: Stack(
        children: [
          Positioned.fill(child: AlbumArt(song: song, size: 50)),
          if (isPlaying)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primary.withValues(alpha: 0.8),
                      AppColors.primary.withValues(alpha: 0.6),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Icon(
                  Icons.play_arrow,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small icon for songs available offline.
class _DownloadedMark extends StatelessWidget {
  const _DownloadedMark({required this.song});
  final Track song;

  @override
  Widget build(BuildContext context) {
    final downloaded = context.select<DownloadsCubit, bool>(
      (c) => c.state.isDownloaded(song),
    );
    if (!downloaded) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.only(right: 4),
      child: Icon(Icons.download_done, size: 12, color: AppColors.primary),
    );
  }
}
