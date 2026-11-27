part of 'library_bloc.dart';

enum LibraryStatus { initial, loading, loaded, failure }

class LibraryState extends Equatable {
  const LibraryState({
    this.status = LibraryStatus.initial,
    this.songs = const [],
    this.albums = const [],
    this.artists = const [],
    this.refreshing = false,
    this.error,
  });

  final LibraryStatus status;

  /// All songs, sorted by title.
  final List<MpdSong> songs;

  /// Albums sorted by name.
  final List<Album> albums;

  /// Artists sorted by name.
  final List<Artist> artists;

  final bool refreshing;
  final String? error;

  Album? albumById(String id) => albums.where((a) => a.id == id).firstOrNull;

  Album? albumForSong(MpdSong song) =>
      albumById('${song.displayAlbumArtist}\u0000${song.displayAlbum}');

  Artist? artistByName(String name) =>
      artists.where((a) => a.name == name).firstOrNull;

  /// Albums ordered by the most recently modified song.
  List<Album> recentlyAdded({int limit = 20}) {
    final withDates = albums.where((a) => a.lastModified != null).toList()
      ..sort((a, b) => b.lastModified!.compareTo(a.lastModified!));
    return withDates.take(limit).toList();
  }

  LibraryState copyWith({
    LibraryStatus? status,
    bool? refreshing,
    String? error,
  }) {
    return LibraryState(
      status: status ?? this.status,
      songs: songs,
      albums: albums,
      artists: artists,
      refreshing: refreshing ?? this.refreshing,
      error: error ?? this.error,
    );
  }

  @override
  List<Object?> get props => [
    status,
    songs.length,
    albums.length,
    artists.length,
    identityHashCode(songs),
    refreshing,
    error,
  ];
}
