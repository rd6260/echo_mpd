import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'queue_event.dart';
part 'queue_state.dart';

/// The play queue and every operation that changes it.
class QueueBloc extends Bloc<QueueEvent, QueueState> {
  QueueBloc({required MpdRepository mpd})
    : _mpd = mpd,
      super(QueueState(songs: mpd.queue)) {
    on<_QueueUpdated>((e, emit) => emit(state.copyWith(songs: e.songs)));
    on<QueueSongTapped>(_onSongTapped);
    on<QueueSongRemoved>(_onSongRemoved, transformer: sequential());
    on<QueueReordered>(_onReordered, transformer: sequential());
    on<QueueCleared>(
      (e, emit) => _run(emit, _mpd.clearQueue, success: 'Queue cleared'),
    );
    on<QueueShuffled>((e, emit) => _run(emit, _mpd.shuffleQueue));
    on<QueueSavedAsPlaylist>(_onSavedAsPlaylist);
    on<SongsEnqueued>(_onSongsEnqueued);
    on<SongPlayedNow>((e, emit) => _run(emit, () => _mpd.playNow(e.song)));
    on<QueueReplaced>(_onReplaced);
    on<LibraryShuffled>((e, emit) => _run(emit, _mpd.replaceQueueWithLibrary));

    _sub = _mpd.queueStream.listen((q) => add(_QueueUpdated(q)));
  }

  final MpdRepository _mpd;
  late final StreamSubscription<List<MpdSong>> _sub;

  Future<void> _onSongTapped(
    QueueSongTapped event,
    Emitter<QueueState> emit,
  ) async {
    final id = event.song.id;
    final pos = event.song.pos;
    await _run(emit, () {
      if (id != null) return _mpd.playId(id);
      return _mpd.playAt(pos ?? state.songs.indexOf(event.song));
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
    await _run(emit, () => _mpd.removeFromQueue(id));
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
    if (id != null) await _run(emit, () => _mpd.moveInQueue(id, newIndex));
  }

  Future<void> _onSavedAsPlaylist(
    QueueSavedAsPlaylist event,
    Emitter<QueueState> emit,
  ) async {
    final name = event.name.trim();
    if (name.isEmpty) return;
    await _run(
      emit,
      () => _mpd.saveQueueAsPlaylist(name),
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
        // Insert in reverse so the order is preserved after the current song.
        for (final song in event.songs.reversed) {
          await _mpd.playNext(song.file);
        }
      } else {
        await _mpd.addAllToQueue(event.songs.map((s) => s.file));
      }
    }, success: event.next ? 'Playing $what next' : 'Added $what to queue');
  }

  Future<void> _onReplaced(
    QueueReplaced event,
    Emitter<QueueState> emit,
  ) async {
    await _run(
      emit,
      () => _mpd.replaceQueue(
        event.songs.map((s) => s.file).toList(),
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
    } on MpdCommandException catch (e) {
      emit(state.copyWith(message: UiMessage(e.message, isError: true)));
    }
  }

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
