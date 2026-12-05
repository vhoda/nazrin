import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/server_config.dart';
import '../state/app_state.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/top_toast.dart';

class ServerEditorScreen extends StatefulWidget {
  const ServerEditorScreen({super.key, this.existing});

  final ServerConfig? existing;

  @override
  State<ServerEditorScreen> createState() => _ServerEditorScreenState();
}

class _ServerEditorScreenState extends State<ServerEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _share;
  late final TextEditingController _path;
  late ServerProtocol _protocol;
  bool _testing = false;
  bool _saving = false;

  bool get _isHttps => _protocol == ServerProtocol.https;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _protocol = existing?.protocol ?? ServerProtocol.smb;
    _name = TextEditingController(text: existing?.name ?? '');
    _host = TextEditingController(text: existing?.host ?? '');
    _port = TextEditingController(
      text: '${existing?.port ?? _protocol.defaultPort}',
    );
    _username = TextEditingController(text: existing?.username ?? '');
    _password = TextEditingController();
    _share = TextEditingController(text: existing?.share ?? '');
    _path = TextEditingController(text: existing?.initialPath ?? '');
    if (existing != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final value = await context.read<AppState>().passwordFor(existing);
        if (mounted) _password.text = value;
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _username.dispose();
    _password.dispose();
    _share.dispose();
    _path.dispose();
    super.dispose();
  }

  ServerConfig _draft() {
    final host = _host.text.trim();
    return ServerConfig(
      id: widget.existing?.id ?? 'draft',
      name: _name.text.trim().isEmpty ? host : _name.text.trim(),
      protocol: _protocol,
      host: host,
      port: _isHttps
          ? 443
          : (int.tryParse(_port.text.trim()) ?? _protocol.defaultPort),
      username: _username.text.trim(),
      share: _isHttps
          ? null
          : (_share.text.trim().isEmpty ? null : _share.text.trim()),
      // HTTPS root is resolved by the API — no initial path.
      initialPath: _isHttps ? '' : _path.text.trim(),
    );
  }

  Future<void> _test() async {
    if (!_formKey.currentState!.validate()) return;
    final s = AppStrings.of(context);
    setState(() => _testing = true);
    TopToast.show(context, message: s.testingConnection, isError: false);
    try {
      await context.read<AppState>().testServer(_draft(), _password.text);
      if (mounted) {
        TopToast.show(context, message: s.connectionOk, isError: false);
      }
    } catch (error) {
      if (mounted) {
        TopToast.show(context, message: '$error');
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final s = AppStrings.of(context);
    if (widget.existing != null) {
      final ok = await confirmAction(
        context,
        title: s.editServer,
        message: s.areYouSure,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final draft = _draft();
      await context.read<AppState>().serverRepository.saveServer(
            existing: widget.existing,
            name: draft.name,
            protocol: draft.protocol,
            host: draft.host,
            port: draft.port,
            username: draft.username,
            password: _password.text,
            share: draft.share,
            initialPath: draft.initialPath,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        TopToast.show(context, message: '${s.saveFailed}: $error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? s.newServer : s.editServer),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(s.save),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            DropdownButtonFormField<ServerProtocol>(
              // ignore: deprecated_member_use
              value: _protocol,
              decoration: InputDecoration(labelText: s.protocol),
              items: [
                for (final protocol in ServerProtocol.values)
                  if (protocol != ServerProtocol.local)
                    DropdownMenuItem(
                      value: protocol,
                      child: Text(protocol.label),
                    ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _protocol = value;
                  _port.text = '${value.defaultPort}';
                });
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: InputDecoration(labelText: s.name),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _host,
              decoration: InputDecoration(
                labelText: _isHttps ? 'Host' : s.hostOrIp,
                hintText: _isHttps ? 'fuckspotify.vhoda.sh' : '192.168.1.10',
              ),
              validator: (value) =>
                  value == null || value.trim().isEmpty ? s.required : null,
            ),
            if (!_isHttps) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: s.port),
                validator: (value) =>
                    int.tryParse(value ?? '') == null ? s.invalidPort : null,
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _username,
              decoration: InputDecoration(labelText: s.username),
              validator: _isHttps
                  ? (value) =>
                      value == null || value.trim().isEmpty ? s.required : null
                  : null,
              autofillHints: const [AutofillHints.username],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(labelText: s.password),
              validator: _isHttps
                  ? (value) =>
                      value == null || value.isEmpty ? s.required : null
                  : null,
              autofillHints: const [AutofillHints.password],
            ),
            if (_protocol == ServerProtocol.smb) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _share,
                decoration: InputDecoration(
                  labelText: s.shareOptional,
                  hintText: 'Music',
                ),
              ),
            ],
            if (!_isHttps) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _path,
                decoration: InputDecoration(labelText: s.initialPathOptional),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: _testing ? null : _test,
              icon: _testing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering_rounded),
              label: Text(s.testConnection),
            ),
          ],
        ),
      ),
    );
  }
}
