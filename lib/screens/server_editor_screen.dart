import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/server_config.dart';
import '../state/app_state.dart';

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
  String? _status;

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
    return ServerConfig(
      id: widget.existing?.id ?? 'draft',
      name: _name.text.trim().isEmpty ? _host.text.trim() : _name.text.trim(),
      protocol: _protocol,
      host: _host.text.trim(),
      port: int.tryParse(_port.text.trim()) ?? _protocol.defaultPort,
      username: _username.text.trim(),
      share: _share.text.trim().isEmpty ? null : _share.text.trim(),
      initialPath: _path.text.trim(),
    );
  }

  Future<void> _test() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _status = 'Probando conexión…';
    });
    try {
      await context.read<AppState>().testServer(_draft(), _password.text);
      setState(() => _status = 'Conexión correcta');
    } catch (error) {
      setState(() => _status = 'Error: $error');
    } finally {
      setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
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
      setState(() => _status = 'No se pudo guardar: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Nuevo servidor' : 'Editar servidor'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Guardar'),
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
              decoration: const InputDecoration(labelText: 'Protocolo'),
              items: [
                for (final protocol in ServerProtocol.values)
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
              decoration: const InputDecoration(labelText: 'Nombre'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _host,
              decoration: const InputDecoration(
                labelText: 'Host o IP',
                hintText: '192.168.1.10',
              ),
              validator: (value) =>
                  value == null || value.trim().isEmpty ? 'Obligatorio' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _port,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Puerto'),
              validator: (value) =>
                  int.tryParse(value ?? '') == null ? 'Puerto inválido' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _username,
              decoration: const InputDecoration(labelText: 'Usuario'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Contraseña'),
            ),
            if (_protocol == ServerProtocol.smb) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _share,
                decoration: const InputDecoration(
                  labelText: 'Share (opcional)',
                  hintText: 'Music',
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _path,
              decoration: const InputDecoration(
                labelText: 'Ruta inicial (opcional)',
              ),
            ),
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
              label: const Text('Probar conexión'),
            ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              Text(_status!),
            ],
          ],
        ),
      ),
    );
  }
}
