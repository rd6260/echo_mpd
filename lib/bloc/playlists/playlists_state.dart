part of 'playlists_bloc.dart';

class PlaylistsState extends Equatable {
  const PlaylistsState({
    this.playlists = const [],
    this.loaded = false,
    this.message,
  });

  final List<PlaylistModified> playlists;
  final bool loaded;
  final UiMessage? message;

  PlaylistsState copyWith({
    List<PlaylistModified>? playlists,
    bool? loaded,
    UiMessage? message,
  }) {
    return PlaylistsState(
      playlists: playlists ?? this.playlists,
      loaded: loaded ?? this.loaded,
      message: message,
    );
  }

  @override
  List<Object?> get props => [playlists, loaded, message];
}
