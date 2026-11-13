import 'package:keevault/kprpc/dto/json_support.dart';

/// `Models/DataExchange/Configuration.cs`, the reply of `GetCurrentKFConfig`.
class Configuration implements KprpcJsonObject {
  Configuration({this.knownDatabases, this.autoCommit = false});

  factory Configuration.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('Configuration', json);
    return Configuration(
      knownDatabases: reader.stringList('knownDatabases'),
      autoCommit: reader.boolean('autoCommit') ?? false,
    );
  }

  /// The most recently used database file names.
  final List<String>? knownDatabases;

  /// Whether the application saves after every change.
  final bool autoCommit;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({'knownDatabases': knownDatabases, 'autoCommit': autoCommit});
}

/// `Models/DataExchange/ApplicationMetadata.cs`, the reply of `GetApplicationMetadata`.
///
/// Jayrock names the members `nETCLR` and `nETversion` (only the first letter is lower-cased), and so does this
/// class. Those names are kept as they are on the wire.
class ApplicationMetadata implements KprpcJsonObject {
  ApplicationMetadata({this.keePassVersion, this.isMono = false, this.nETCLR, this.nETversion, this.monoVersion});

  factory ApplicationMetadata.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('ApplicationMetadata', json);
    return ApplicationMetadata(
      keePassVersion: reader.string('keePassVersion'),
      isMono: reader.boolean('isMono') ?? false,
      nETCLR: reader.string('nETCLR'),
      nETversion: reader.string('nETversion'),
      monoVersion: reader.string('monoVersion'),
    );
  }

  final String? keePassVersion;
  final bool isMono;
  final String? nETCLR;
  final String? nETversion;
  final String? monoVersion;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'keePassVersion': keePassVersion,
    'isMono': isMono,
    'nETCLR': nETCLR,
    'nETversion': nETversion,
    'monoVersion': monoVersion,
  });
}
