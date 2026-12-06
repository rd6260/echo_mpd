import 'package:echo_mpd/data/backend/models.dart';
import 'package:equatable/equatable.dart';

/// An album derived from the songs in the MPD database.
class Album extends Equatable {
  const Album({required this.name, required this.artist, required this.songs});

  final String name;
  final String artist;

  /// Songs sorted by disc and track number.
  final List<Track> songs;

  String get id => '$artist\u0000$name';
  Track get coverSong => songs.first;

  String? get year {
    for (final s in songs) {
      final y = s.year;
      if (y != null) return y;
    }
    return null;
  }

  Duration get totalDuration =>
      songs.fold(Duration.zero, (sum, s) => sum + s.length);

  /// When the album's newest song was added to the library (the
  /// modification date where the server doesn't record that, as with MPD).
  DateTime? get added {
    DateTime? latest;
    for (final s in songs) {
      final a = s.added;
      if (a != null && (latest == null || a.isAfter(latest))) latest = a;
    }
    return latest;
  }

  DateTime? get lastModified {
    DateTime? latest;
    for (final s in songs) {
      final m = s.lastModified;
      if (m != null && (latest == null || m.isAfter(latest))) latest = m;
    }
    return latest;
  }

  @override
  List<Object?> get props => [name, artist, songs.length];
}

class Artist extends Equatable {
  const Artist({required this.name, required this.albums});

  final String name;
  final List<Album> albums;

  int get songCount => albums.fold(0, (sum, a) => sum + a.songs.length);
  List<Track> get songs => [for (final a in albums) ...a.songs];

  @override
  List<Object?> get props => [name, albums.length, songCount];
}

/// A one-off message for the UI (snackbar). Every instance is distinct so the
/// same text can be shown twice in a row.
class UiMessage {
  UiMessage(this.text, {this.isError = false});
  final String text;
  final bool isError;
}
