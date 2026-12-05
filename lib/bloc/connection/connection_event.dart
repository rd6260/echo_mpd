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
  const ConnectionRequested({
    required this.host,
    required this.port,
    this.kind = BackendKind.mpd,
    this.token,
    this.httpBaseUrl,
  });
  final String host;
  final int port;
  final BackendKind kind;
  final String? token;
  final String? httpBaseUrl;

  @override
  List<Object?> get props => [host, port, kind, token, httpBaseUrl];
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
  final BackendConnectionStatus status;

  @override
  List<Object?> get props => [status];
}
