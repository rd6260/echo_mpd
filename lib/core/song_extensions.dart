import 'package:dart_mpd/dart_mpd.dart';

/// Convenience accessors for the multi-valued tags MPD returns.
extension MpdSongX on MpdSong {
  String get displayTitle {
    final t = title?.join(' / ');
    if (t != null && t.isNotEmpty) return t;
    // Fall back to the file name without its extension.
    final name = file.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  String get displayArtist {
    final a = artist?.join(' / ');
    if (a != null && a.isNotEmpty) return a;
    return displayAlbumArtist;
  }

  /// The artist an album is grouped under: AlbumArtist, else the first Artist.
  String get displayAlbumArtist {
    final aa = albumArtist?.firstOrNull;
    if (aa != null && aa.isNotEmpty) return aa;
    final a = artist?.firstOrNull;
    if (a != null && a.isNotEmpty) return a;
    return 'Unknown Artist';
  }

  String get displayAlbum {
    final a = album?.firstOrNull;
    if (a != null && a.isNotEmpty) return a;
    return 'Unknown Album';
  }

  bool get hasAlbum => album?.firstOrNull?.isNotEmpty ?? false;

  /// Four digit year parsed from the Date tag, if any.
  String? get year {
    final d = date?.firstOrNull ?? originalDate?.firstOrNull;
    if (d == null || d.length < 4) return null;
    return d.substring(0, 4);
  }

  int get trackNumber => _leadingInt(track?.firstOrNull) ?? 0;
  int get discNumber => _leadingInt(disc?.firstOrNull) ?? 0;

  Duration get length =>
      duration ?? (time != null ? Duration(seconds: time!) : Duration.zero);
}

int? _leadingInt(String? value) {
  if (value == null) return null;
  // Track tags are often "3/12".
  return int.tryParse(value.split('/').first.trim());
}
