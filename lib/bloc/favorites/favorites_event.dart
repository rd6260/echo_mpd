part of 'favorites_bloc.dart';

sealed class FavoritesEvent extends Equatable {
  const FavoritesEvent();

  @override
  List<Object?> get props => [];
}

final class FavoritesRefreshed extends FavoritesEvent {
  const FavoritesRefreshed();
}

final class FavoriteToggled extends FavoritesEvent {
  const FavoriteToggled(this.song);
  final MpdSong song;

  @override
  List<Object?> get props => [song];
}

final class _FavoritesCleared extends FavoritesEvent {
  const _FavoritesCleared();
}
