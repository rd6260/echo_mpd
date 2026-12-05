part of 'queue_bloc.dart';

class QueueState extends Equatable {
  const QueueState({this.songs = const [], this.message});

  final List<Track> songs;
  final UiMessage? message;

  QueueState copyWith({List<Track>? songs, UiMessage? message}) {
    return QueueState(songs: songs ?? this.songs, message: message);
  }

  @override
  List<Object?> get props => [songs, message];
}
