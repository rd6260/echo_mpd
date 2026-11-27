import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/widgets/connecting_state_widget.dart';
import 'package:echo_mpd/widgets/connection_dialog.dart';
import 'package:echo_mpd/widgets/error_overlay_widget.dart';
import 'package:echo_mpd/widgets/idle_state_widget.dart';
import 'package:echo_mpd/widgets/loading_state_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Shown until a connection to MPD is established.
///
/// All connection logic lives in [MpdConnectionBloc]; this widget only owns
/// the form controllers and animations.
class MpdConnectionGateScreen extends StatefulWidget {
  const MpdConnectionGateScreen({super.key});

  @override
  State<MpdConnectionGateScreen> createState() =>
      _MpdConnectionGateScreenState();
}

class _MpdConnectionGateScreenState extends State<MpdConnectionGateScreen>
    with TickerProviderStateMixin {
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: '6600',
  );
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _dialogOpen = false;
  late MpdConnectionState _previous;

  late final AnimationController _pulseController = AnimationController(
    duration: const Duration(seconds: 2),
    vsync: this,
  )..repeat(reverse: true);

  late final AnimationController _errorController = AnimationController(
    duration: const Duration(milliseconds: 300),
    vsync: this,
  );

  late final AnimationController _loadingController = AnimationController(
    duration: const Duration(milliseconds: 1000),
    vsync: this,
  )..repeat();

  @override
  void initState() {
    super.initState();
    final state = context.read<MpdConnectionBloc>().state;
    _previous = state;
    _syncControllers(state);
    if (state.phase == ConnectionPhase.failure) _errorController.value = 1;
    if (state.phase == ConnectionPhase.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showDialog());
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _errorController.dispose();
    _loadingController.dispose();
    _ipController.dispose();
    _portController.dispose();
    super.dispose();
  }

  void _syncControllers(MpdConnectionState state) {
    if (state.host != null) _ipController.text = state.host!;
    if (state.port != null) _portController.text = state.port.toString();
  }

  Future<void> _showDialog() async {
    if (_dialogOpen || !mounted) return;
    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => ConnectionDialog(
        formKey: _formKey,
        ipController: _ipController,
        portController: _portController,
        isConnecting: false,
        onConnect: () {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          Navigator.of(dialogContext).pop();
          context.read<MpdConnectionBloc>().add(
            ConnectionRequested(
              host: _ipController.text,
              port: int.tryParse(_portController.text.trim()) ?? -1,
            ),
          );
        },
        onCancel: () => Navigator.of(dialogContext).pop(),
      ),
    );
    _dialogOpen = false;
  }

  void _onStateChanged(MpdConnectionState previous, MpdConnectionState state) {
    _syncControllers(state);
    if (state.phase == ConnectionPhase.failure) {
      _errorController.forward(from: 0);
    } else {
      _errorController.reset();
    }
    // First launch without a saved server: ask for one right away.
    if (previous.phase == ConnectionPhase.initializing &&
        state.phase == ConnectionPhase.idle) {
      Future<void>.delayed(const Duration(milliseconds: 300), _showDialog);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: BlocConsumer<MpdConnectionBloc, MpdConnectionState>(
          listenWhen: (a, b) => a.phase != b.phase,
          listener: (context, state) {
            _onStateChanged(_previous, state);
            _previous = state;
          },
          builder: (context, state) {
            return Stack(
              children: [
                switch (state.phase) {
                  ConnectionPhase.initializing => LoadingStateWidget(
                    animation: _loadingController,
                  ),
                  ConnectionPhase.connecting ||
                  ConnectionPhase.connected ||
                  ConnectionPhase.reconnecting => ConnectingStateWidget(
                    animation: _pulseController,
                    host: state.host ?? _ipController.text,
                    port: (state.port ?? _portController.text).toString(),
                  ),
                  ConnectionPhase.idle || ConnectionPhase.failure =>
                    IdleStateWidget(onConfigurePressed: _showDialog),
                },
                if (state.phase == ConnectionPhase.failure)
                  ErrorOverlayWidget(
                    animation: _errorController,
                    errorMessage: state.errorMessage ?? 'Connection failed',
                    onTryAgain: () {
                      context.read<MpdConnectionBloc>().add(
                        const ConnectionErrorDismissed(),
                      );
                      _showDialog();
                    },
                    onCancel: () => context.read<MpdConnectionBloc>().add(
                      const ConnectionErrorDismissed(),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
