import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/utils/time_format_utils.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// An additional, context specific action in the song sheet
/// (e.g. "Remove from queue").
class SongAction {
  const SongAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Shows details and actions for [song].
///
/// Actions run with the caller's [context] after the sheet has closed, so
/// they can safely navigate or show dialogs.
Future<void> showSongActions(
  BuildContext context,
  Track song, {
  List<SongAction> extraActions = const [],
}) async {
  final queue = context.read<QueueBloc>();
  final downloads = context.read<DownloadsCubit>();
  final downloaded = downloads.state.isDownloaded(song);
  final actions = <SongAction>[
    SongAction(
      icon: Icons.play_circle_outline,
      label: 'Play Next',
      onTap: () => queue.add(SongsEnqueued([song], next: true)),
    ),
    SongAction(
      icon: Icons.queue_music,
      label: 'Add to Queue',
      onTap: () => queue.add(SongsEnqueued([song])),
    ),
    SongAction(
      icon: Icons.playlist_add,
      label: 'Add to Playlist',
      onTap: () => showAddToPlaylistSheet(context, [song]),
    ),
    ...extraActions,
    if (downloaded)
      SongAction(
        icon: Icons.download_done,
        label: 'Remove Download',
        onTap: () => downloads.remove([song]),
      )
    else if (downloads.canDownload && !downloads.state.isPending(song))
      SongAction(
        icon: Icons.download_outlined,
        label: 'Download',
        onTap: () => downloads.download([song]),
      ),
    SongAction(
      icon: Icons.person_outline,
      label: 'Artist',
      onTap: () => AppNavigator.artistOfSong(context, song),
    ),
    SongAction(
      icon: Icons.album_outlined,
      label: 'Album',
      onTap: () => AppNavigator.albumOfSong(context, song),
    ),
  ];

  final chosen = await showModalBottomSheet<SongAction>(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        SongMoreBottomPopupSheetWidget(song: song, actions: actions),
  );
  if (chosen != null && context.mounted) chosen.onTap();
}

class SongMoreBottomPopupSheetWidget extends StatelessWidget {
  const SongMoreBottomPopupSheetWidget({
    super.key,
    required this.song,
    required this.actions,
  });

  final Track song;
  final List<SongAction> actions;

  String _formatDate(DateTime? date) {
    if (date == null) return 'N/A';
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF0D0D0D),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHandle(),
            _buildHeader(context),
            _buildDetails(),
            const SizedBox(height: 16),
            _buildActions(context),
            SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: 90,
            height: 90,
            child: Stack(
              children: [
                Positioned.fill(
                  child: AlbumArt(song: song, size: 90, borderRadius: 8),
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: BlocBuilder<FavoritesBloc, FavoritesState>(
                    buildWhen: (a, b) => a.contains(song) != b.contains(song),
                    builder: (context, state) {
                      final isFav = state.contains(song);
                      return GestureDetector(
                        onTap: () => context.read<FavoritesBloc>().add(
                          FavoriteToggled(song),
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(
                              0xFF0D0D0D,
                            ).withValues(alpha: 0.85),
                          ),
                          child: Icon(
                            isFav ? Icons.favorite : Icons.favorite_border,
                            color: isFav ? AppColors.primary : Colors.white,
                            size: 18,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.displayArtist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF888888),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  song.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  song.displayAlbum,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF888888),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.audiotrack,
                      color: Color(0xFF888888),
                      size: 12,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      [
                        secondsToTimeString(song.length.inSeconds),
                        ?song.codec?.toUpperCase(),
                        if (song.bitrate != null) '${song.bitrate} kbps',
                        if (song.sampleRate != null)
                          '${(song.sampleRate! / 1000).toStringAsFixed(1)} kHz',
                      ].join('  •  '),
                      style: const TextStyle(
                        color: Color(0xFF888888),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetails() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: 1, color: AppColors.divider),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoItem('GENRE', song.genre ?? 'N/A'),
                    const SizedBox(height: 12),
                    _InfoItem(
                      'TRACK',
                      song.trackNumber == 0
                          ? 'N/A'
                          : song.discNumber > 0
                          ? '${song.discNumber}-${song.trackNumber}'
                          : '${song.trackNumber}',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoItem('DATE', song.date ?? 'N/A'),
                    const SizedBox(height: 12),
                    _InfoItem('ADDED', _formatDate(song.added)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _InfoItem('FILE PATH', song.file, maxLines: 2),
          const SizedBox(height: 16),
          Container(height: 1, color: AppColors.divider),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < actions.length; i += 2) {
      final pair = actions.skip(i).take(2).toList();
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Expanded(child: _ActionButton(action: pair[0])),
              const SizedBox(width: 12),
              Expanded(
                child: pair.length > 1
                    ? _ActionButton(action: pair[1])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: rows),
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem(this.label, this.value, {this.maxLines = 1});

  final String label;
  final String value;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 10,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 12),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action});
  final SongAction action;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceHigh,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => Navigator.of(context).pop(action),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(action.icon, color: Colors.white, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  action.label,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
