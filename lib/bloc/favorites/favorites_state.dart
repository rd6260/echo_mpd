part of 'favorites_bloc.dart';

class FavoritesState extends Equatable {
  const FavoritesState({
    this.songs = const [],
    this.loaded = false,
    this.message,
  });

  final List<Track> songs;
  final bool loaded;
  final UiMessage? message;

  bool contains(Track? song) =>
      song != null && songs.any((s) => s.file == song.file);

  FavoritesState copyWith({
    List<Track>? songs,
    bool? loaded,
    UiMessage? message,
  }) {
    return FavoritesState(
      songs: songs ?? this.songs,
      loaded: loaded ?? this.loaded,
      message: message,
    );
  }

  @override
  List<Object?> get props => [songs, loaded, message];
}
