import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'queue_event.dart';
part 'queue_state.dart';

/// The play queue and every operation that changes it.
class QueueBloc extends Bloc<QueueEvent, QueueState> {
  QueueBloc({required MusicBackend backend})
    : _backend = backend,
      super(QueueState(songs: backend.queue)) {
    on<_QueueUpdated>((e, emit) => emit(state.copyWith(songs: e.songs)));
    on<QueueSongTapped>(_onSongTapped);
    on<QueueSongRemoved>(_onSongRemoved, transformer: sequential());
    on<QueueReordered>(_onReordered, transformer: sequential());
    on<QueueCleared>(
      (e, emit) => _run(emit, _backend.clearQueue, success: 'Queue cleared'),
    );
    on<QueueShuffled>((e, emit) => _run(emit, _backend.shuffleQueue));
    on<QueueSavedAsPlaylist>(_onSavedAsPlaylist);
    on<SongsEnqueued>(_onSongsEnqueued);
    on<SongPlayedNow>((e, emit) => _run(emit, () => _backend.playNow(e.song)));
    on<QueueReplaced>(_onReplaced);
    on<LibraryShuffled>(
      (e, emit) => _run(emit, _backend.replaceQueueWithLibrary),
    );

    _sub = _backend.queueStream.listen((q) => add(_QueueUpdated(q)));
  }

  final MusicBackend _backend;
  late final StreamSubscription<List<Track>> _sub;

  Future<void> _onSongTapped(
    QueueSongTapped event,
    Emitter<QueueState> emit,
  ) async {
    final id = event.song.id;
    final pos = event.song.pos;
    await _run(emit, () {
      if (id != null) return _backend.playId(id);
      return _backend.playAt(pos ?? state.songs.indexOf(event.song));
    });
  }

  Future<void> _onSongRemoved(
    QueueSongRemoved event,
    Emitter<QueueState> emit,
  ) async {
    final id = event.song.id;
    if (id == null) return;
    // Optimistic removal; the idle loop will confirm with the real queue.
    emit(state.copyWith(songs: state.songs.where((s) => s.id != id).toList()));
    await _run(emit, () => _backend.removeFromQueue(id));
  }

  Future<void> _onReordered(
    QueueReordered event,
    Emitter<QueueState> emit,
  ) async {
    final songs = [...state.songs];
    if (event.oldIndex < 0 || event.oldIndex >= songs.length) return;
    var newIndex = event.newIndex;
    // ReorderableList reports the index *before* removal of the dragged item.
    if (newIndex > event.oldIndex) newIndex -= 1;
    newIndex = newIndex.clamp(0, songs.length - 1);
    if (newIndex == event.oldIndex) return;

    final song = songs.removeAt(event.oldIndex);
    songs.insert(newIndex, song);
    emit(state.copyWith(songs: songs));

    final id = song.id;
    if (id != null) await _run(emit, () => _backend.moveInQueue(id, newIndex));
  }

  Future<void> _onSavedAsPlaylist(
    QueueSavedAsPlaylist event,
    Emitter<QueueState> emit,
  ) async {
    final name = event.name.trim();
    if (name.isEmpty) return;
    await _run(
      emit,
      () => _backend.saveQueueAsPlaylist(name, state.songs),
      success: 'Saved queue as "$name"',
    );
  }

  Future<void> _onSongsEnqueued(
    SongsEnqueued event,
    Emitter<QueueState> emit,
  ) async {
    if (event.songs.isEmpty) return;
    final count = event.songs.length;
    final what = count == 1 ? '1 song' : '$count songs';
    await _run(emit, () async {
      if (event.next) {
        await _backend.playNext(event.songs);
      } else {
        await _backend.addAllToQueue(event.songs);
      }
    }, success: event.next ? 'Playing $what next' : 'Added $what to queue');
  }

  Future<void> _onReplaced(
    QueueReplaced event,
    Emitter<QueueState> emit,
  ) async {
    await _run(
      emit,
      () => _backend.replaceQueue(
        event.songs,
        startIndex: event.startIndex,
        shuffle: event.shuffle,
      ),
    );
  }

  Future<void> _run(
    Emitter<QueueState> emit,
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
    _sub.cancel();
    return super.close();
  }
}
