part of 'connection_bloc.dart';

sealed class MpdConnectionEvent extends Equatable {
  const MpdConnectionEvent();

  @override
  List<Object?> get props => [];
}

/// App start: auto-connect with the saved server, if any.
final class ConnectionStarted extends MpdConnectionEvent {
  const ConnectionStarted();
}

final class ConnectionRequested extends MpdConnectionEvent {
  const ConnectionRequested({required this.host, required this.port});
  final String host;
  final int port;

  @override
  List<Object?> get props => [host, port];
}

final class ConnectionErrorDismissed extends MpdConnectionEvent {
  const ConnectionErrorDismissed();
}

final class DisconnectRequested extends MpdConnectionEvent {
  const DisconnectRequested({this.forgetServer = false});
  final bool forgetServer;

  @override
  List<Object?> get props => [forgetServer];
}

final class ReconnectRequested extends MpdConnectionEvent {
  const ReconnectRequested();
}

final class _ConnectionStatusChanged extends MpdConnectionEvent {
  const _ConnectionStatusChanged(this.status);
  final MpdConnectionStatus status;

  @override
  List<Object?> get props => [status];
}
