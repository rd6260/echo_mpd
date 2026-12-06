import 'dart:async';

import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'connection_event.dart';
part 'connection_state.dart';

/// Owns the lifecycle of the server connection (MPD or Echo): auto-connect with
/// saved settings, manual connection attempts, reconnect/offline feedback and
/// disconnecting. Also restores the local/remote playback choice.
class MpdConnectionBloc extends Bloc<MpdConnectionEvent, MpdConnectionState> {
  MpdConnectionBloc({
    required BackendRouter backend,
    required SettingsRepository settings,
  }) : _backend = backend,
       _settings = settings,
       super(const MpdConnectionState()) {
    on<ConnectionStarted>(_onStarted);
    on<ConnectionRequested>(_onRequested);
    on<ConnectionErrorDismissed>(_onErrorDismissed);
    on<DisconnectRequested>(_onDisconnectRequested);
    on<ReconnectRequested>(_onReconnectRequested);
    on<_ConnectionStatusChanged>(_onStatusChanged);

    _statusSub = _backend.connectionStatusStream.listen(
      (status) => add(_ConnectionStatusChanged(status)),
    );
  }

  final BackendRouter _backend;
  final SettingsRepository _settings;
  late final StreamSubscription<BackendConnectionStatus> _statusSub;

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
    await _connect(saved, emit, resuming: true);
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
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    await _connect(
      ServerConfig(
        kind: event.kind,
        host: host,
        port: event.port,
        token: clean(event.token),
        httpBaseUrl: clean(event.httpBaseUrl),
      ),
      emit,
    );
  }

  Future<void> _connect(
    ServerConfig config,
    Emitter<MpdConnectionState> emit, {
    bool resuming = false,
  }) async {
    emit(
      MpdConnectionState(
        phase: ConnectionPhase.connecting,
        host: config.host,
        port: config.port,
        kind: config.kind,
        resuming: resuming,
      ),
    );
    try {
      await _backend.connect(config);
      await _settings.saveServer(config);
      if (await _settings.loadLocalMode() && !_backend.localMode) {
        try {
          await _backend.setLocalMode(true, transfer: false);
        } on BackendException {
          // This server can't play on the phone; stay in remote mode.
        }
      }
      emit(
        state.copyWith(
          phase: _backend.isOffline
              ? ConnectionPhase.offline
              : ConnectionPhase.connected,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          phase: ConnectionPhase.failure,
          errorMessage: describeConnectionError(e, config.kind),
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
    await _backend.disconnect();
    if (event.forgetServer) await _settings.clearServer();
    emit(state.copyWith(phase: ConnectionPhase.idle, errorMessage: null));
  }

  Future<void> _onReconnectRequested(
    ReconnectRequested event,
    Emitter<MpdConnectionState> emit,
  ) async {
    try {
      await _backend.reconnectNow();
    } catch (_) {
      // The backend keeps retrying in the background.
    }
  }

  void _onStatusChanged(
    _ConnectionStatusChanged event,
    Emitter<MpdConnectionState> emit,
  ) {
    if (!state.isInApp) return;
    switch (event.status) {
      case BackendConnectionStatus.reconnecting:
        emit(state.copyWith(phase: ConnectionPhase.reconnecting));
      case BackendConnectionStatus.connected:
        emit(state.copyWith(phase: ConnectionPhase.connected));
      case BackendConnectionStatus.offline:
        emit(state.copyWith(phase: ConnectionPhase.offline));
      case BackendConnectionStatus.connecting:
      case BackendConnectionStatus.disconnected:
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
String describeConnectionError(
  Object error, [
  BackendKind kind = BackendKind.mpd,
]) {
  final name = kind == BackendKind.mpd ? 'MPD' : 'the Echo daemon';
  final text = error.toString();
  if (error is BackendException && error.message.contains('token')) {
    return 'The server rejected the token. Check the API token in the daemon config.';
  } else if (text.contains('Connection refused')) {
    return 'Connection refused. Please check if $name is running on the specified address.';
  } else if (text.contains('No route to host')) {
    return 'Cannot reach the host. Please check the IP address and network connectivity.';
  } else if (text.contains('Failed host lookup')) {
    return 'Unknown host. Please check the server address.';
  } else if (text.toLowerCase().contains('timeout') ||
      text.contains('timed out') ||
      text.contains('did not answer in time')) {
    return 'Connection timed out. Please check your network connection.';
  } else if (text.contains('SocketException') ||
      text.contains('Cannot reach')) {
    return 'Network error. Please check your connection settings.';
  }
  return 'Failed to connect to $name. Please check your settings and try again.';
}
