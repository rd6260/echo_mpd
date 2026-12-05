import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'favorites_event.dart';
part 'favorites_state.dart';

/// Favourite songs, shared across clients: an MPD playlist named "favorites",
/// or the Echo server's favourites.
class FavoritesBloc extends Bloc<FavoritesEvent, FavoritesState> {
  FavoritesBloc({required MusicBackend backend})
    : _backend = backend,
      super(const FavoritesState()) {
    on<FavoritesRefreshed>(_onRefreshed, transformer: restartable());
    on<FavoriteToggled>(_onToggled, transformer: sequential());
    on<_FavoritesCleared>((e, emit) => emit(const FavoritesState()));

    _changesSub = _backend.changes.listen((changed) {
      if (changed.contains(BackendChange.playlists) ||
          changed.contains(BackendChange.favorites)) {
        add(const FavoritesRefreshed());
      }
    });
    _connectionSub = _backend.connectionStatusStream.listen((status) {
      if (status == BackendConnectionStatus.disconnected) {
        add(const _FavoritesCleared());
      } else if (status == BackendConnectionStatus.offline) {
        add(const FavoritesRefreshed());
      }
    });
    if (_backend.isConnected) add(const FavoritesRefreshed());
  }

  final MusicBackend _backend;
  late final StreamSubscription<Set<BackendChange>> _changesSub;
  late final StreamSubscription<BackendConnectionStatus> _connectionSub;

  Future<void> _onRefreshed(
    FavoritesRefreshed event,
    Emitter<FavoritesState> emit,
  ) async {
    try {
      final songs = await _backend.favorites();
      emit(state.copyWith(songs: songs, loaded: true));
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          loaded: true,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  Future<void> _onToggled(
    FavoriteToggled event,
    Emitter<FavoritesState> emit,
  ) async {
    final song = event.song.withoutQueueInfo;
    final index = state.songs.indexWhere((s) => s.file == song.file);
    final previous = state.songs;
    try {
      if (index == -1) {
        emit(state.copyWith(songs: [...previous, song]));
        await _backend.setFavorite(song, true);
      } else {
        emit(state.copyWith(songs: [...previous]..removeAt(index)));
        await _backend.setFavorite(song, false);
      }
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          songs: previous,
          message: UiMessage(
            'Failed to update favourites: ${e.message}',
            isError: true,
          ),
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _changesSub.cancel();
    _connectionSub.cancel();
    return super.close();
  }
}
