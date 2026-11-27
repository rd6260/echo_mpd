part of 'connection_bloc.dart';

enum ConnectionPhase {
  /// Reading saved settings.
  initializing,

  /// Not connected; waiting for the user to configure a server.
  idle,
  connecting,
  connected,

  /// Was connected, lost the connection and is retrying.
  reconnecting,
  failure,
}

const _unset = Object();

class MpdConnectionState extends Equatable {
  const MpdConnectionState({
    this.phase = ConnectionPhase.initializing,
    this.host,
    this.port,
    this.errorMessage,
  });

  final ConnectionPhase phase;
  final String? host;
  final int? port;
  final String? errorMessage;

  /// Whether the main UI (rather than the connection gate) should be shown.
  bool get isInApp =>
      phase == ConnectionPhase.connected ||
      phase == ConnectionPhase.reconnecting;

  MpdConnectionState copyWith({
    ConnectionPhase? phase,
    String? host,
    int? port,
    Object? errorMessage = _unset,
  }) {
    return MpdConnectionState(
      phase: phase ?? this.phase,
      host: host ?? this.host,
      port: port ?? this.port,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }

  @override
  List<Object?> get props => [phase, host, port, errorMessage];
}
