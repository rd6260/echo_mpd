import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// A playlist's picture: the covers of its first four albums in a 2×2 grid,
/// one cover when it has fewer albums, or an icon when it is empty.
class PlaylistCover extends StatefulWidget {
  const PlaylistCover({super.key, required this.playlist, this.size = 50});

  final PlaylistInfo playlist;
  final double size;

  @override
  State<PlaylistCover> createState() => _PlaylistCoverState();
}

class _PlaylistCoverState extends State<PlaylistCover> {
  /// Picked songs per playlist version, shared by all tiles so scrolling and
  /// rebuilding the list don't fetch the songs again.
  static final _cache = <String, Future<List<Track>>>{};

  late Future<List<Track>> _songs;

  String get _key {
    final p = widget.playlist;
    return '${p.name}|${p.lastModified?.millisecondsSinceEpoch}|${p.trackCount}';
  }

  @override
  void initState() {
    super.initState();
    _songs = _load();
  }

  @override
  void didUpdateWidget(PlaylistCover old) {
    super.didUpdateWidget(old);
    if (old.playlist != widget.playlist) _songs = _load();
  }

  Future<List<Track>> _load() {
    final backend = context.read<MusicBackend>();
    final name = widget.playlist.name;
    if (_cache.length > 200) _cache.clear();
    return _cache.putIfAbsent(_key, () async {
      try {
        return await backend.playlistSongs(name);
      } catch (_) {
        _cache.remove(_key);
        return const [];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final ruleBased = widget.playlist.isRuleBased;
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<List<Track>>(
              future: _songs,
              builder: (context, snap) => PlaylistArtGrid(
                songs: snap.data ?? const [],
                size: size,
                ruleBased: ruleBased,
              ),
            ),
            if (ruleBased)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    color: Colors.black87,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    size: 11,
                    color: AppColors.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The covers of the first four albums among [songs] in a 2×2 grid, one cover
/// when there are fewer albums, or an icon when there are no songs. Fills its
/// parent, which clips it.
class PlaylistArtGrid extends StatelessWidget {
  const PlaylistArtGrid({
    super.key,
    required this.songs,
    required this.size,
    this.ruleBased = false,
    this.iconSize,
  });

  final List<Track> songs;
  final double size;
  final bool ruleBased;
  final double? iconSize;

  /// One song from each of the first four albums.
  static List<Track> distinctAlbums(List<Track> songs) {
    final seen = <String>{};
    final out = <Track>[];
    for (final s in songs) {
      final album = (s.album ?? '').trim().toLowerCase();
      final artist = (s.albumArtist ?? s.artist ?? '').trim().toLowerCase();
      final key = album.isEmpty ? 'file:${s.file}' : '$artist\u0000$album';
      if (seen.add(key)) out.add(s);
      if (out.length == 4) break;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final picked = distinctAlbums(songs);
    if (picked.isEmpty) {
      return ColoredBox(
        color: ruleBased
            ? AppColors.primary.withValues(alpha: 0.18)
            : AppColors.surfaceHigh,
        child: Icon(
          ruleBased ? Icons.auto_awesome_rounded : Icons.queue_music,
          color: ruleBased ? AppColors.primary : Colors.white70,
          size: iconSize,
        ),
      );
    }
    if (picked.length < 4) {
      return AlbumArt(song: picked.first, size: size, borderRadius: 0);
    }
    return GridView.count(
      crossAxisCount: 2,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (final s in picked)
          AlbumArt(song: s, size: size / 2, borderRadius: 0),
      ],
    );
  }
}
