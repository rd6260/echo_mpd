import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/utils/time_format_utils.dart';
import 'package:echo_mpd/widgets/download_button.dart';
import 'package:echo_mpd/widgets/playlist_tile.dart';
import 'package:echo_mpd/widgets/song_more_bottom_popup_sheet_widget.dart';
import 'package:flutter/material.dart';

/// Header (art, name, stats, play controls) followed by a list of tracks.
/// Used for albums, playlists and favourites.
class TrackGroupView extends StatelessWidget {
  const TrackGroupView({
    super.key,
    required this.artWork,
    required this.tracks,
    required this.type,
    required this.name,
    this.artist,
    this.onArtistTap,
    this.year,
    required this.onTrackTap,
    required this.onPlay,
    required this.onShuffle,
    required this.onEnqueue,
    this.extraActionsBuilder,
    this.showTrackNumbers = false,
    this.onReorder,
    this.emptyMessage = 'No tracks',
    this.headerActions = const [],
  });

  final Widget artWork;
  final List<Track> tracks;
  final String type;
  final String name;
  final String? artist;
  final VoidCallback? onArtistTap;
  final String? year;
  final void Function(int index) onTrackTap;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onEnqueue;
  final List<SongAction> Function(int index, Track song)? extraActionsBuilder;
  final bool showTrackNumbers;

  /// Enables drag-to-reorder when set.
  final void Function(int oldIndex, int newIndex)? onReorder;
  final String emptyMessage;
  final List<Widget> headerActions;

  String _totalTime() {
    final seconds = tracks.fold<int>(0, (t, s) => t + s.length.inSeconds);
    return secondsToTimeString(seconds);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _buildHeader(),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Container(height: 1, color: AppColors.divider),
        ),
        Expanded(child: _buildList()),
      ],
    );
  }

  Widget _buildHeader() {
    const grey = TextStyle(color: Colors.grey, fontSize: 12);
    return SizedBox(
      height: 130,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(height: 130, width: 130, child: artWork),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(type, style: grey),
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (artist != null)
                          GestureDetector(
                            onTap: onArtistTap,
                            child: Text(
                              artist!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.primary),
                            ),
                          ),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                [
                                  ?year,
                                  '${tracks.length} '
                                      '${tracks.length == 1 ? 'Track' : 'Tracks'}',
                                ].join('  •  '),
                                style: grey,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Text('  •  ', style: grey),
                            const Icon(
                              Icons.access_time_rounded,
                              color: Colors.grey,
                              size: 12,
                            ),
                            Text(' ${_totalTime()}', style: grey),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      ...headerActions,
                      DownloadButton(tracks: tracks),
                      IconButton(
                        tooltip: 'Add to queue',
                        onPressed: tracks.isEmpty ? null : onEnqueue,
                        icon: const Icon(
                          Icons.queue_music,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Shuffle',
                        onPressed: tracks.isEmpty ? null : onShuffle,
                        icon: const Icon(Icons.shuffle, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: tracks.isEmpty ? null : onPlay,
                          borderRadius: BorderRadius.circular(12),
                          child: const SizedBox(
                            height: 50,
                            width: 50,
                            child: Icon(
                              Icons.play_arrow,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, int index) {
    final song = tracks[index];
    return PlaylistTile(
      key: ValueKey('${song.file}#$index'),
      song: song,
      onTap: () => onTrackTap(index),
      trackNumber: showTrackNumbers ? song.trackNumber : null,
      extraActions: extraActionsBuilder?.call(index, song) ?? const [],
      trailing: onReorder == null
          ? null
          : ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.drag_handle, color: Colors.white38),
              ),
            ),
    );
  }

  Widget _buildList() {
    if (tracks.isEmpty) {
      return Center(
        child: Text(
          emptyMessage,
          style: const TextStyle(color: Colors.white54, fontSize: 16),
        ),
      );
    }
    const padding = EdgeInsets.only(top: 16, bottom: 24);
    if (onReorder != null) {
      return ReorderableListView.builder(
        padding: padding,
        buildDefaultDragHandles: false,
        itemCount: tracks.length,
        onReorder: onReorder!,
        itemBuilder: _tile,
      );
    }
    return ListView.builder(
      padding: padding,
      itemCount: tracks.length,
      itemBuilder: _tile,
    );
  }
}
