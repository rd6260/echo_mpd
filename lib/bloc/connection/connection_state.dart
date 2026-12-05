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

  /// The server is unreachable; using the offline copy (Echo) and downloads.
  offline,
  failure,
}

const _unset = Object();

class MpdConnectionState extends Equatable {
  const MpdConnectionState({
    this.phase = ConnectionPhase.initializing,
    this.host,
    this.port,
    this.errorMessage,
    this.kind = BackendKind.mpd,
  });

  final ConnectionPhase phase;
  final String? host;
  final int? port;
  final String? errorMessage;
  final BackendKind kind;

  /// Whether the main UI (rather than the connection gate) should be shown.
  bool get isInApp =>
      phase == ConnectionPhase.connected ||
      phase == ConnectionPhase.reconnecting ||
      phase == ConnectionPhase.offline;

  MpdConnectionState copyWith({
    ConnectionPhase? phase,
    String? host,
    int? port,
    Object? errorMessage = _unset,
    BackendKind? kind,
  }) {
    return MpdConnectionState(
      phase: phase ?? this.phase,
      host: host ?? this.host,
      port: port ?? this.port,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      kind: kind ?? this.kind,
    );
  }

  @override
  List<Object?> get props => [phase, host, port, errorMessage, kind];
}
