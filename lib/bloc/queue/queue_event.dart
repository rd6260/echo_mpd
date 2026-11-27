part of 'queue_bloc.dart';

sealed class QueueEvent extends Equatable {
  const QueueEvent();

  @override
  List<Object?> get props => [];
}

/// Play a song that is already in the queue.
final class QueueSongTapped extends QueueEvent {
  const QueueSongTapped(this.song);
  final MpdSong song;

  @override
  List<Object?> get props => [song];
}

final class QueueSongRemoved extends QueueEvent {
  const QueueSongRemoved(this.song);
  final MpdSong song;

  @override
  List<Object?> get props => [song];
}

final class QueueReordered extends QueueEvent {
  const QueueReordered(this.oldIndex, this.newIndex);
  final int oldIndex;
  final int newIndex;

  @override
  List<Object?> get props => [oldIndex, newIndex];
}

final class QueueCleared extends QueueEvent {
  const QueueCleared();
}

final class QueueShuffled extends QueueEvent {
  const QueueShuffled();
}

final class QueueSavedAsPlaylist extends QueueEvent {
  const QueueSavedAsPlaylist(this.name);
  final String name;

  @override
  List<Object?> get props => [name];
}

/// Append songs to the queue, or insert them after the current song.
final class SongsEnqueued extends QueueEvent {
  const SongsEnqueued(this.songs, {this.next = false});
  final List<MpdSong> songs;
  final bool next;

  @override
  List<Object?> get props => [songs, next];
}

/// Play a song right away, adding it to the queue if needed.
final class SongPlayedNow extends QueueEvent {
  const SongPlayedNow(this.song);
  final MpdSong song;

  @override
  List<Object?> get props => [song];
}

/// Replace the whole queue and start playing.
final class QueueReplaced extends QueueEvent {
  const QueueReplaced(this.songs, {this.startIndex = 0, this.shuffle = false});
  final List<MpdSong> songs;
  final int startIndex;
  final bool shuffle;

  @override
  List<Object?> get props => [songs, startIndex, shuffle];
}

/// Replace the queue with the entire library, shuffled.
final class LibraryShuffled extends QueueEvent {
  const LibraryShuffled();
}

final class _QueueUpdated extends QueueEvent {
  const _QueueUpdated(this.songs);
  final List<MpdSong> songs;

  @override
  List<Object?> get props => [songs];
}
