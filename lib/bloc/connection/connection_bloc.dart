import 'dart:async';

import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'connection_event.dart';
part 'connection_state.dart';

/// Owns the lifecycle of the MPD connection: auto-connect with saved settings,
/// manual connection attempts, reconnect feedback and disconnecting.
class MpdConnectionBloc extends Bloc<MpdConnectionEvent, MpdConnectionState> {
  MpdConnectionBloc({
    required MpdRepository mpd,
    required SettingsRepository settings,
  }) : _mpd = mpd,
       _settings = settings,
       super(const MpdConnectionState()) {
    on<ConnectionStarted>(_onStarted);
    on<ConnectionRequested>(_onRequested);
    on<ConnectionErrorDismissed>(_onErrorDismissed);
    on<DisconnectRequested>(_onDisconnectRequested);
    on<ReconnectRequested>(_onReconnectRequested);
    on<_ConnectionStatusChanged>(_onStatusChanged);

    _statusSub = _mpd.connectionStatusStream.listen(
      (status) => add(_ConnectionStatusChanged(status)),
    );
  }

  final MpdRepository _mpd;
  final SettingsRepository _settings;
  late final StreamSubscription<MpdConnectionStatus> _statusSub;

  Future<void> _onStarted(
    ConnectionStarted event,
    Emitter<MpdConnectionState> emit,
  ) async {
    emit(state.copyWith(phase: ConnectionPhase.initializing));
    final saved = await _settings.loadServer();
    if (saved == null) {
      emit(state.copyWith(phase: ConnectionPhase.idle));
      return;
    }
    await _connect(saved.host, saved.port, emit);
  }

  Future<void> _onRequested(
    ConnectionRequested event,
    Emitter<MpdConnectionState> emit,
  ) async {
    final host = event.host.trim();
    if (host.isEmpty) {
      emit(
        state.copyWith(
          phase: ConnectionPhase.failure,
          errorMessage: 'Please enter the server address.',
        ),
      );
      return;
    }
    if (event.port < 1 || event.port > 65535) {
      emit(
        state.copyWith(
          phase: ConnectionPhase.failure,
          errorMessage: 'Please enter a valid port number (1-65535).',
        ),
      );
      return;
    }
    await _connect(host, event.port, emit);
  }

  Future<void> _connect(
    String host,
    int port,
    Emitter<MpdConnectionState> emit,
  ) async {
    emit(
      MpdConnectionState(
        phase: ConnectionPhase.connecting,
        host: host,
        port: port,
      ),
    );
    try {
      await _mpd.connect(host: host, port: port);
      await _settings.saveServer(ServerConfig(host: host, port: port));
      emit(state.copyWith(phase: ConnectionPhase.connected));
    } catch (e) {
      emit(
        state.copyWith(
          phase: ConnectionPhase.failure,
          errorMessage: describeConnectionError(e),
        ),
      );
    }
  }

  void _onErrorDismissed(
    ConnectionErrorDismissed event,
    Emitter<MpdConnectionState> emit,
  ) {
    if (state.phase != ConnectionPhase.failure) return;
    emit(state.copyWith(phase: ConnectionPhase.idle, errorMessage: null));
  }

  Future<void> _onDisconnectRequested(
    DisconnectRequested event,
    Emitter<MpdConnectionState> emit,
  ) async {
    await _mpd.disconnect();
    if (event.forgetServer) await _settings.clearServer();
    emit(state.copyWith(phase: ConnectionPhase.idle, errorMessage: null));
  }

  Future<void> _onReconnectRequested(
    ReconnectRequested event,
    Emitter<MpdConnectionState> emit,
  ) async {
    try {
      await _mpd.reconnectNow();
    } catch (_) {
      // The repository keeps retrying in the background.
    }
  }

  void _onStatusChanged(
    _ConnectionStatusChanged event,
    Emitter<MpdConnectionState> emit,
  ) {
    if (!state.isInApp) return;
    switch (event.status) {
      case MpdConnectionStatus.reconnecting:
        emit(state.copyWith(phase: ConnectionPhase.reconnecting));
      case MpdConnectionStatus.connected:
        emit(state.copyWith(phase: ConnectionPhase.connected));
      case MpdConnectionStatus.connecting:
      case MpdConnectionStatus.disconnected:
        break;
    }
  }

  @override
  Future<void> close() {
    _statusSub.cancel();
    return super.close();
  }
}

/// Maps low level socket errors to something a user can act on.
String describeConnectionError(Object error) {
  final text = error.toString();
  if (text.contains('Connection refused')) {
    return 'Connection refused. Please check if MPD is running on the specified address.';
  } else if (text.contains('No route to host')) {
    return 'Cannot reach the host. Please check the IP address and network connectivity.';
  } else if (text.contains('Failed host lookup')) {
    return 'Unknown host. Please check the server address.';
  } else if (text.toLowerCase().contains('timeout') ||
      text.contains('timed out')) {
    return 'Connection timed out. Please check your network connection.';
  } else if (text.contains('SocketException')) {
    return 'Network error. Please check your connection settings.';
  }
  return 'Failed to connect to MPD server. Please check your settings and try again.';
}
