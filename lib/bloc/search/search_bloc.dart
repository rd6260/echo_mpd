import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:stream_transform/stream_transform.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

sealed class SearchEvent extends Equatable {
  const SearchEvent();

  @override
  List<Object?> get props => [];
}

final class SearchQueryChanged extends SearchEvent {
  const SearchQueryChanged(this.query);
  final String query;

  @override
  List<Object?> get props => [query];
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

enum SearchStatus { idle, loading, success, failure }

class SearchState extends Equatable {
  const SearchState({
    this.query = '',
    this.status = SearchStatus.idle,
    this.songs = const [],
    this.error,
  });

  final String query;
  final SearchStatus status;
  final List<Track> songs;
  final String? error;

  @override
  List<Object?> get props => [query, status, songs, error];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

EventTransformer<E> debounceRestartable<E>(Duration duration) {
  return (events, mapper) =>
      restartable<E>().call(events.debounce(duration), mapper);
}

/// Server side song search (all tags, case-insensitive), debounced.
class SearchBloc extends Bloc<SearchEvent, SearchState> {
  SearchBloc({
    required MusicBackend backend,
    Duration debounce = const Duration(milliseconds: 300),
  }) : _backend = backend,
       super(const SearchState()) {
    on<SearchQueryChanged>(
      _onQueryChanged,
      transformer: debounceRestartable(debounce),
    );
  }

  final MusicBackend _backend;

  Future<void> _onQueryChanged(
    SearchQueryChanged event,
    Emitter<SearchState> emit,
  ) async {
    final query = event.query.trim();
    if (query.length < 2) {
      emit(SearchState(query: query));
      return;
    }
    emit(
      SearchState(
        query: query,
        status: SearchStatus.loading,
        songs: state.songs,
      ),
    );
    try {
      final songs = await _backend.search(query);
      emit(
        SearchState(query: query, status: SearchStatus.success, songs: songs),
      );
    } on BackendException catch (e) {
      emit(
        SearchState(
          query: query,
          status: SearchStatus.failure,
          error: e.message,
        ),
      );
    }
  }
}
