import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/service/settings.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'favorites_event.dart';
part 'favorites_state.dart';

/// Favourite songs, stored in MPD as the playlist
/// [Settings.defaultFavoritePlaylistName] so they are shared across clients.
class FavoritesBloc extends Bloc<FavoritesEvent, FavoritesState> {
  FavoritesBloc({
    required MpdRepository mpd,
    this.playlistName = Settings.defaultFavoritePlaylistName,
  }) : _mpd = mpd,
       super(const FavoritesState()) {
    on<FavoritesRefreshed>(_onRefreshed, transformer: restartable());
    on<FavoriteToggled>(_onToggled, transformer: sequential());
    on<_FavoritesCleared>((e, emit) => emit(const FavoritesState()));

    _changesSub = _mpd.changes.listen((changed) {
      if (changed.contains(MpdSubsystem.storedPlaylist)) {
        add(const FavoritesRefreshed());
      }
    });
    _connectionSub = _mpd.connectionStatusStream.listen((status) {
      if (status == MpdConnectionStatus.disconnected) {
        add(const _FavoritesCleared());
      }
    });
    if (_mpd.isConnected) add(const FavoritesRefreshed());
  }

  final MpdRepository _mpd;
  final String playlistName;
  late final StreamSubscription<Set<MpdSubsystem>> _changesSub;
  late final StreamSubscription<MpdConnectionStatus> _connectionSub;

  Future<void> _onRefreshed(
    FavoritesRefreshed event,
    Emitter<FavoritesState> emit,
  ) async {
    try {
      final songs = await _mpd.playlistSongs(playlistName);
      emit(state.copyWith(songs: songs, loaded: true));
    } on MpdCommandException catch (e) {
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
    final song = event.song;
    final index = state.songs.indexWhere((s) => s.file == song.file);
    final previous = state.songs;
    try {
      if (index == -1) {
        emit(state.copyWith(songs: [...previous, song]));
        await _mpd.addToPlaylist(playlistName, song.file);
      } else {
        emit(state.copyWith(songs: [...previous]..removeAt(index)));
        await _mpd.removeFromPlaylist(playlistName, index);
      }
    } on MpdCommandException catch (e) {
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
