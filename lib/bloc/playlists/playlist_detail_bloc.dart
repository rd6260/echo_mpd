import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

sealed class PlaylistDetailEvent extends Equatable {
  const PlaylistDetailEvent();

  @override
  List<Object?> get props => [];
}

final class PlaylistDetailRequested extends PlaylistDetailEvent {
  const PlaylistDetailRequested();
}

final class PlaylistSongRemoved extends PlaylistDetailEvent {
  const PlaylistSongRemoved(this.index);
  final int index;

  @override
  List<Object?> get props => [index];
}

final class PlaylistSongReordered extends PlaylistDetailEvent {
  const PlaylistSongReordered(this.oldIndex, this.newIndex);
  final int oldIndex;
  final int newIndex;

  @override
  List<Object?> get props => [oldIndex, newIndex];
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

enum PlaylistDetailStatus { loading, loaded, failure }

class PlaylistDetailState extends Equatable {
  const PlaylistDetailState({
    required this.name,
    this.status = PlaylistDetailStatus.loading,
    this.songs = const [],
    this.message,
  });

  final String name;
  final PlaylistDetailStatus status;
  final List<Track> songs;
  final UiMessage? message;

  PlaylistDetailState copyWith({
    PlaylistDetailStatus? status,
    List<Track>? songs,
    UiMessage? message,
  }) {
    return PlaylistDetailState(
      name: name,
      status: status ?? this.status,
      songs: songs ?? this.songs,
      message: message,
    );
  }

  @override
  List<Object?> get props => [name, status, songs, message];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// Contents of a single stored playlist, kept in sync with the server.
class PlaylistDetailBloc
    extends Bloc<PlaylistDetailEvent, PlaylistDetailState> {
  PlaylistDetailBloc({required MusicBackend backend, required String name})
    : _backend = backend,
      super(PlaylistDetailState(name: name)) {
    on<PlaylistDetailRequested>(_onRequested, transformer: restartable());
    on<PlaylistSongRemoved>(_onRemoved, transformer: sequential());
    on<PlaylistSongReordered>(_onReordered, transformer: sequential());

    _sub = _backend.changes.listen((changed) {
      if (changed.contains(BackendChange.playlists)) {
        add(const PlaylistDetailRequested());
      }
    });
    add(const PlaylistDetailRequested());
  }

  final MusicBackend _backend;
  late final StreamSubscription<Set<BackendChange>> _sub;

  Future<void> _onRequested(
    PlaylistDetailRequested event,
    Emitter<PlaylistDetailState> emit,
  ) async {
    try {
      final songs = await _backend.playlistSongs(state.name);
      emit(state.copyWith(status: PlaylistDetailStatus.loaded, songs: songs));
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          status: state.songs.isEmpty
              ? PlaylistDetailStatus.failure
              : state.status,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  Future<void> _onRemoved(
    PlaylistSongRemoved event,
    Emitter<PlaylistDetailState> emit,
  ) async {
    if (event.index < 0 || event.index >= state.songs.length) return;
    final previous = state.songs;
    emit(state.copyWith(songs: [...previous]..removeAt(event.index)));
    try {
      await _backend.removeFromPlaylist(state.name, event.index);
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          songs: previous,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  Future<void> _onReordered(
    PlaylistSongReordered event,
    Emitter<PlaylistDetailState> emit,
  ) async {
    final songs = [...state.songs];
    if (event.oldIndex < 0 || event.oldIndex >= songs.length) return;
    var newIndex = event.newIndex;
    if (newIndex > event.oldIndex) newIndex -= 1;
    newIndex = newIndex.clamp(0, songs.length - 1);
    if (newIndex == event.oldIndex) return;

    final previous = state.songs;
    songs.insert(newIndex, songs.removeAt(event.oldIndex));
    emit(state.copyWith(songs: songs));
    try {
      await _backend.moveInPlaylist(state.name, event.oldIndex, newIndex);
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          songs: previous,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
