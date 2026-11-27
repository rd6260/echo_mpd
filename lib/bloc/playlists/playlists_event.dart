part of 'playlists_bloc.dart';

sealed class PlaylistsEvent extends Equatable {
  const PlaylistsEvent();

  @override
  List<Object?> get props => [];
}

final class PlaylistsRefreshed extends PlaylistsEvent {
  const PlaylistsRefreshed();
}

/// Adds songs to [playlist], creating it if it doesn't exist.
final class SongsAddedToPlaylist extends PlaylistsEvent {
  const SongsAddedToPlaylist(this.playlist, this.songs);
  final String playlist;
  final List<MpdSong> songs;

  @override
  List<Object?> get props => [playlist, songs];
}

final class PlaylistRenamed extends PlaylistsEvent {
  const PlaylistRenamed(this.name, this.newName);
  final String name;
  final String newName;

  @override
  List<Object?> get props => [name, newName];
}

final class PlaylistDeleted extends PlaylistsEvent {
  const PlaylistDeleted(this.name);
  final String name;

  @override
  List<Object?> get props => [name];
}

/// Replace the queue with the playlist and start playing.
final class PlaylistPlayed extends PlaylistsEvent {
  const PlaylistPlayed(this.name, {this.shuffle = false});
  final String name;
  final bool shuffle;

  @override
  List<Object?> get props => [name, shuffle];
}

final class PlaylistEnqueued extends PlaylistsEvent {
  const PlaylistEnqueued(this.name);
  final String name;

  @override
  List<Object?> get props => [name];
}

final class _PlaylistsCleared extends PlaylistsEvent {
  const _PlaylistsCleared();
}
