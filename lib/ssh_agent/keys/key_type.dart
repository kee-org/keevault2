/// SSH key types (wire names from RFC 4253, RFC 5656, RFC 8709 and OpenSSH's PROTOCOL.certkeys and PROTOCOL.u2f).
///
/// Supported types are the ones the agent can sign with: `ssh-ed25519`, `ecdsa-sha2-nistp256/384/521`, `ssh-rsa`,
/// and the `-cert-v01@openssh.com` form of each. Recognised but unsupported types (DSA, FIDO `sk-*` keys and the
/// post-quantum `ssh-mldsa44-ed25519`) are named here so that parsers can report "unsupported type" instead of
/// "invalid". See plan decision D4.
enum SshKeyType {
  ed25519('ssh-ed25519', supported: true),
  ecdsaP256('ecdsa-sha2-nistp256', supported: true),
  ecdsaP384('ecdsa-sha2-nistp384', supported: true),
  ecdsaP521('ecdsa-sha2-nistp521', supported: true),
  rsa('ssh-rsa', supported: true),
  ed25519Cert('ssh-ed25519-cert-v01@openssh.com', supported: true, certificate: true),
  ecdsaP256Cert('ecdsa-sha2-nistp256-cert-v01@openssh.com', supported: true, certificate: true),
  ecdsaP384Cert('ecdsa-sha2-nistp384-cert-v01@openssh.com', supported: true, certificate: true),
  ecdsaP521Cert('ecdsa-sha2-nistp521-cert-v01@openssh.com', supported: true, certificate: true),
  rsaCert('ssh-rsa-cert-v01@openssh.com', supported: true, certificate: true),

  dss('ssh-dss'),
  dssCert('ssh-dss-cert-v01@openssh.com', certificate: true),
  skEd25519('sk-ssh-ed25519@openssh.com'),
  skEd25519Cert('sk-ssh-ed25519-cert-v01@openssh.com', certificate: true),
  skEcdsaP256('sk-ecdsa-sha2-nistp256@openssh.com'),
  skEcdsaP256Cert('sk-ecdsa-sha2-nistp256-cert-v01@openssh.com', certificate: true),
  mldsa44Ed25519('ssh-mldsa44-ed25519'),
  mldsa44Ed25519Cert('ssh-mldsa44-ed25519-cert-v01@openssh.com', certificate: true);

  const SshKeyType(this.wireName, {this.supported = false, this.certificate = false});

  /// The algorithm name as it appears on the wire and in OpenSSH key files.
  final String wireName;

  /// Whether the agent can parse and sign with this type.
  final bool supported;

  /// Whether this is an OpenSSH certificate (`-cert-v01@openssh.com`) form.
  final bool certificate;

  /// Looks up a wire name. Returns null for names this code does not know at all.
  static SshKeyType? fromWireName(String name) {
    for (final type in SshKeyType.values) {
      if (type.wireName == name) return type;
    }
    return null;
  }

  /// For a certificate type, the type of the key it certifies; for a plain type, this type.
  /// Null for types with no plain counterpart here (the unsupported ones).
  SshKeyType? get plainType => switch (this) {
    SshKeyType.ed25519Cert => SshKeyType.ed25519,
    SshKeyType.ecdsaP256Cert => SshKeyType.ecdsaP256,
    SshKeyType.ecdsaP384Cert => SshKeyType.ecdsaP384,
    SshKeyType.ecdsaP521Cert => SshKeyType.ecdsaP521,
    SshKeyType.rsaCert => SshKeyType.rsa,
    _ => certificate ? null : this,
  };

  /// For a plain supported type, its certificate form. Null when there is none.
  SshKeyType? get certificateType => switch (this) {
    SshKeyType.ed25519 => SshKeyType.ed25519Cert,
    SshKeyType.ecdsaP256 => SshKeyType.ecdsaP256Cert,
    SshKeyType.ecdsaP384 => SshKeyType.ecdsaP384Cert,
    SshKeyType.ecdsaP521 => SshKeyType.ecdsaP521Cert,
    SshKeyType.rsa => SshKeyType.rsaCert,
    _ => null,
  };

  bool get isEcdsa => this == ecdsaP256 || this == ecdsaP384 || this == ecdsaP521;

  bool get isRsa => this == rsa;

  bool get isEd25519 => this == ed25519;
}

/// Thrown when a key or certificate names a type that is recognised but not supported (DSA, FIDO `sk-*`, ML-DSA).
/// Parsers turn it into an "unsupported type" result, never "invalid". The name is a public algorithm name, so it is
/// safe to show.
class SshUnsupportedKeyTypeException implements Exception {
  const SshUnsupportedKeyTypeException(this.wireName);

  final String wireName;

  @override
  String toString() => 'SshUnsupportedKeyTypeException: unsupported key type $wireName';
}
