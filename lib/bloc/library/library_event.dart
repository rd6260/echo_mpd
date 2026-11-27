part of 'library_bloc.dart';

sealed class LibraryEvent extends Equatable {
  const LibraryEvent();

  @override
  List<Object?> get props => [];
}

/// Load the library. Without [force] this is a no-op once loaded.
final class LibraryRequested extends LibraryEvent {
  const LibraryRequested({this.force = false});
  final bool force;

  @override
  List<Object?> get props => [force];
}

final class _LibraryCleared extends LibraryEvent {
  const _LibraryCleared();
}
