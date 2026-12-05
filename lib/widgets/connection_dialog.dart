import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/widgets/connection_form.dart';
import 'package:echo_mpd/widgets/dialog_buttons.dart';
import 'package:echo_mpd/widgets/dialog_header.dart';
import 'package:flutter/material.dart';

class ConnectionDialog extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final ValueNotifier<BackendKind> kind;
  final TextEditingController ipController;
  final TextEditingController portController;
  final TextEditingController tokenController;
  final TextEditingController httpController;
  final bool isConnecting;
  final VoidCallback onConnect;
  final VoidCallback onCancel;

  const ConnectionDialog({
    super.key,
    required this.formKey,
    required this.kind,
    required this.ipController,
    required this.portController,
    required this.tokenController,
    required this.httpController,
    required this.isConnecting,
    required this.onConnect,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF0A0A0A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF333333), width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.8),
              blurRadius: 30,
              offset: const Offset(0, 15),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DialogHeader(),
              const SizedBox(height: 24),
              ConnectionForm(
                formKey: formKey,
                kind: kind,
                ipController: ipController,
                portController: portController,
                tokenController: tokenController,
                httpController: httpController,
              ),
              const SizedBox(height: 24),
              DialogButtons(
                isConnecting: isConnecting,
                onConnect: onConnect,
                onCancel: onCancel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
