import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'playlists_event.dart';
part 'playlists_state.dart';

/// Stored playlists (excluding the favourites playlist) and their management.
class PlaylistsBloc extends Bloc<PlaylistsEvent, PlaylistsState> {
  PlaylistsBloc({required MusicBackend backend})
    : _backend = backend,
      super(const PlaylistsState()) {
    on<PlaylistsRefreshed>(_onRefreshed, transformer: restartable());
    on<SongsAddedToPlaylist>(_onSongsAdded, transformer: sequential());
    on<PlaylistRenamed>(_onRenamed);
    on<PlaylistDeleted>(_onDeleted);
    on<PlaylistPlayed>(_onPlayed);
    on<PlaylistEnqueued>(_onEnqueued);
    on<_PlaylistsCleared>((e, emit) => emit(const PlaylistsState()));

    _changesSub = _backend.changes.listen((changed) {
      if (changed.contains(BackendChange.playlists)) {
        add(const PlaylistsRefreshed());
      }
    });
    _connectionSub = _backend.connectionStatusStream.listen((status) {
      if (status == BackendConnectionStatus.disconnected) {
        add(const _PlaylistsCleared());
      } else if (status == BackendConnectionStatus.offline) {
        add(const PlaylistsRefreshed());
      }
    });
    if (_backend.isConnected) add(const PlaylistsRefreshed());
  }

  final MusicBackend _backend;
  late final StreamSubscription<Set<BackendChange>> _changesSub;
  late final StreamSubscription<BackendConnectionStatus> _connectionSub;

  Future<void> _onRefreshed(
    PlaylistsRefreshed event,
    Emitter<PlaylistsState> emit,
  ) async {
    try {
      final playlists = await _backend.listPlaylists()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      emit(state.copyWith(playlists: playlists, loaded: true));
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          loaded: true,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  Future<void> _onSongsAdded(
    SongsAddedToPlaylist event,
    Emitter<PlaylistsState> emit,
  ) async {
    final name = event.playlist.trim();
    if (name.isEmpty || event.songs.isEmpty) return;
    final count = event.songs.length;
    await _run(
      emit,
      () => _backend.addToPlaylist(name, event.songs),
      success: 'Added ${count == 1 ? '1 song' : '$count songs'} to "$name"',
    );
  }

  Future<void> _onRenamed(
    PlaylistRenamed event,
    Emitter<PlaylistsState> emit,
  ) async {
    final newName = event.newName.trim();
    if (newName.isEmpty || newName == event.name) return;
    await _run(
      emit,
      () => _backend.renamePlaylist(event.name, newName),
      success: 'Renamed to "$newName"',
    );
  }

  Future<void> _onDeleted(
    PlaylistDeleted event,
    Emitter<PlaylistsState> emit,
  ) async {
    emit(
      state.copyWith(
        playlists: state.playlists.where((p) => p.name != event.name).toList(),
      ),
    );
    await _run(
      emit,
      () => _backend.deletePlaylist(event.name),
      success: 'Deleted "${event.name}"',
    );
  }

  Future<void> _onPlayed(
    PlaylistPlayed event,
    Emitter<PlaylistsState> emit,
  ) async {
    await _run(emit, () async {
      final songs = await _backend.playlistSongs(event.name);
      await _backend.replaceQueue(songs, shuffle: event.shuffle);
    });
  }

  Future<void> _onEnqueued(
    PlaylistEnqueued event,
    Emitter<PlaylistsState> emit,
  ) async {
    await _run(
      emit,
      () => _backend.loadPlaylist(event.name),
      success: 'Added "${event.name}" to queue',
    );
  }

  Future<void> _run(
    Emitter<PlaylistsState> emit,
    Future<void> Function() action, {
    String? success,
  }) async {
    try {
      await action();
      if (success != null) emit(state.copyWith(message: UiMessage(success)));
    } on BackendException catch (e) {
      emit(state.copyWith(message: UiMessage(e.message, isError: true)));
    }
  }

  @override
  Future<void> close() {
    _changesSub.cancel();
    _connectionSub.cancel();
    return super.close();
  }
}
