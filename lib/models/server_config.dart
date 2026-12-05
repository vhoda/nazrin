enum ServerProtocol {
  smb,
  ftp,
  ftps,
  sftp,
  local,
  /// Nazrin cloud library over HTTPS (host only, port 443).
  https;

  String get label => switch (this) {
        ServerProtocol.smb => 'SMB',
        ServerProtocol.ftp => 'FTP',
        ServerProtocol.ftps => 'FTPS',
        ServerProtocol.sftp => 'SFTP',
        ServerProtocol.local => 'Local',
        ServerProtocol.https => 'HTTPS',
      };

  int get defaultPort => switch (this) {
        ServerProtocol.smb => 445,
        ServerProtocol.ftp => 21,
        ServerProtocol.ftps => 990,
        ServerProtocol.sftp => 22,
        ServerProtocol.local => 0,
        ServerProtocol.https => 443,
      };

  static ServerProtocol fromName(String name) =>
      ServerProtocol.values.firstWhere(
        (value) => value.name == name,
        orElse: () => ServerProtocol.smb,
      );
}

class ServerConfig {
  const ServerConfig({
    required this.id,
    required this.name,
    required this.protocol,
    required this.host,
    required this.port,
    required this.username,
    this.share,
    this.initialPath = '',
    this.createdAt,
  });

  final String id;
  final String name;
  final ServerProtocol protocol;
  final String host;
  final int port;
  final String username;
  final String? share;
  final String initialPath;
  final DateTime? createdAt;

  bool get isSmb => protocol == ServerProtocol.smb;
  bool get isLocal => protocol == ServerProtocol.local;
  bool get isHttps => protocol == ServerProtocol.https;
  bool get isFtpFamily =>
      protocol == ServerProtocol.ftp ||
      protocol == ServerProtocol.ftps ||
      protocol == ServerProtocol.sftp;

  /// `https://host` without trailing slash (HTTPS libraries).
  String get httpsBaseUrl {
    var h = host.trim();
    if (h.startsWith('https://')) h = h.substring(8);
    if (h.startsWith('http://')) h = h.substring(7);
    while (h.endsWith('/')) {
      h = h.substring(0, h.length - 1);
    }
    return 'https://$h';
  }

  /// Absolute folder path for [ServerProtocol.local] libraries.
  String get localRootPath => host;

  ServerConfig copyWith({
    String? id,
    String? name,
    ServerProtocol? protocol,
    String? host,
    int? port,
    String? username,
    String? share,
    String? initialPath,
    DateTime? createdAt,
  }) {
    return ServerConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      share: share ?? this.share,
      initialPath: initialPath ?? this.initialPath,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'protocol': protocol.name,
        'host': host,
        'port': port,
        'username': username,
        'share': share,
        'initial_path': initialPath,
        'created_at': (createdAt ?? DateTime.now()).toIso8601String(),
      };

  factory ServerConfig.fromMap(Map<String, Object?> map) {
    return ServerConfig(
      id: map['id'] as String,
      name: map['name'] as String,
      protocol: ServerProtocol.fromName(map['protocol'] as String),
      host: map['host'] as String,
      port: map['port'] as int,
      username: map['username'] as String? ?? '',
      share: map['share'] as String?,
      initialPath: map['initial_path'] as String? ?? '',
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? ''),
    );
  }
}
