import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/widgets/custom_text_field.dart';
import 'package:flutter/material.dart';

/// Server type, address and credentials.
class ConnectionForm extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final ValueNotifier<BackendKind> kind;
  final TextEditingController ipController;
  final TextEditingController portController;
  final TextEditingController tokenController;
  final TextEditingController httpController;

  const ConnectionForm({
    super.key,
    required this.formKey,
    required this.kind,
    required this.ipController,
    required this.portController,
    required this.tokenController,
    required this.httpController,
  });

  void _setKind(BackendKind value) {
    final port = int.tryParse(portController.text.trim());
    // Follow the default port unless the user typed a custom one.
    if (port == null || port == kind.value.defaultPort) {
      portController.text = '${value.defaultPort}';
    }
    kind.value = value;
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: ValueListenableBuilder<BackendKind>(
        valueListenable: kind,
        builder: (context, current, _) => Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<BackendKind>(
                segments: [
                  for (final k in BackendKind.values)
                    ButtonSegment(value: k, label: Text(k.label)),
                ],
                selected: {current},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _setKind(s.first),
              ),
            ),
            const SizedBox(height: 16),
            CustomTextField(
              controller: ipController,
              labelText: 'IP Address',
              hintText: '192.168.1.100',
              prefixIcon: Icons.router,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Please enter IP address';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            CustomTextField(
              controller: portController,
              labelText: 'Port',
              hintText: '${current.defaultPort}',
              prefixIcon: Icons.lan,
              keyboardType: TextInputType.number,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Please enter port number';
                }
                final port = int.tryParse(value.trim());
                if (port == null || port < 1 || port > 65535) {
                  return 'Please enter a valid port (1-65535)';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            if (current == BackendKind.echo)
              CustomTextField(
                controller: tokenController,
                labelText: 'API token (optional)',
                hintText: 'auth_token from the daemon config',
                prefixIcon: Icons.key,
              )
            else
              CustomTextField(
                controller: httpController,
                labelText: 'Music HTTP URL (optional)',
                hintText: 'http://192.168.1.100:8000/music',
                prefixIcon: Icons.http,
                keyboardType: TextInputType.url,
                validator: (value) {
                  final v = value?.trim() ?? '';
                  if (v.isEmpty) return null;
                  final uri = Uri.tryParse(v);
                  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
                    return 'Enter a full URL, e.g. http://host:8000/music';
                  }
                  return null;
                },
              ),
          ],
        ),
      ),
    );
  }
}
