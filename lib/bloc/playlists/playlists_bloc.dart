import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/service/settings.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'playlists_event.dart';
part 'playlists_state.dart';

/// Stored playlists (excluding the favourites playlist) and their management.
class PlaylistsBloc extends Bloc<PlaylistsEvent, PlaylistsState> {
  PlaylistsBloc({required MpdRepository mpd})
    : _mpd = mpd,
      super(const PlaylistsState()) {
    on<PlaylistsRefreshed>(_onRefreshed, transformer: restartable());
    on<SongsAddedToPlaylist>(_onSongsAdded, transformer: sequential());
    on<PlaylistRenamed>(_onRenamed);
    on<PlaylistDeleted>(_onDeleted);
    on<PlaylistPlayed>(_onPlayed);
    on<PlaylistEnqueued>(_onEnqueued);
    on<_PlaylistsCleared>((e, emit) => emit(const PlaylistsState()));

    _changesSub = _mpd.changes.listen((changed) {
      if (changed.contains(MpdSubsystem.storedPlaylist)) {
        add(const PlaylistsRefreshed());
      }
    });
    _connectionSub = _mpd.connectionStatusStream.listen((status) {
      if (status == MpdConnectionStatus.disconnected) {
        add(const _PlaylistsCleared());
      }
    });
    if (_mpd.isConnected) add(const PlaylistsRefreshed());
  }

  final MpdRepository _mpd;
  late final StreamSubscription<Set<MpdSubsystem>> _changesSub;
  late final StreamSubscription<MpdConnectionStatus> _connectionSub;

  Future<void> _onRefreshed(
    PlaylistsRefreshed event,
    Emitter<PlaylistsState> emit,
  ) async {
    try {
      final all = await _mpd.listPlaylists();
      final playlists =
          all
              .where((p) => p.playlist != Settings.defaultFavoritePlaylistName)
              .toList()
            ..sort(
              (a, b) =>
                  a.playlist.toLowerCase().compareTo(b.playlist.toLowerCase()),
            );
      emit(state.copyWith(playlists: playlists, loaded: true));
    } on MpdCommandException catch (e) {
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
    await _run(emit, () async {
      for (final song in event.songs) {
        await _mpd.addToPlaylist(name, song.file);
      }
    }, success: 'Added ${count == 1 ? '1 song' : '$count songs'} to "$name"');
  }

  Future<void> _onRenamed(
    PlaylistRenamed event,
    Emitter<PlaylistsState> emit,
  ) async {
    final newName = event.newName.trim();
    if (newName.isEmpty || newName == event.name) return;
    await _run(
      emit,
      () => _mpd.renamePlaylist(event.name, newName),
      success: 'Renamed to "$newName"',
    );
  }

  Future<void> _onDeleted(
    PlaylistDeleted event,
    Emitter<PlaylistsState> emit,
  ) async {
    emit(
      state.copyWith(
        playlists: state.playlists
            .where((p) => p.playlist != event.name)
            .toList(),
      ),
    );
    await _run(
      emit,
      () => _mpd.deletePlaylist(event.name),
      success: 'Deleted "${event.name}"',
    );
  }

  Future<void> _onPlayed(
    PlaylistPlayed event,
    Emitter<PlaylistsState> emit,
  ) async {
    await _run(emit, () async {
      await _mpd.clearQueue();
      await _mpd.loadPlaylist(event.name);
      if (event.shuffle) await _mpd.shuffleQueue();
      await _mpd.playAt(0);
    });
  }

  Future<void> _onEnqueued(
    PlaylistEnqueued event,
    Emitter<PlaylistsState> emit,
  ) async {
    await _run(
      emit,
      () => _mpd.loadPlaylist(event.name),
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
    } on MpdCommandException catch (e) {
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
