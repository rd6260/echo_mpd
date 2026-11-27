import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Square cover with album name and artist. Tap opens the album; long press
/// plays it.
class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, this.showArtist = true});

  final Album album;
  final bool showArtist;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => AppNavigator.album(context, album),
      onLongPress: () =>
          context.read<QueueBloc>().add(QueueReplaced(album.songs)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: AlbumArt(song: album.coverSong, size: 180, borderRadius: 8),
          ),
          const SizedBox(height: 6),
          Text(
            album.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (showArtist)
            Text(
              album.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            )
          else if (album.year != null)
            Text(
              album.year!,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
        ],
      ),
    );
  }
}
