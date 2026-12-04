/// Build-time configuration, passed with --dart-define (see app/README.md).
abstract final class AppConfig {
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:8080');

  /// Comma-separated SHA-256 fingerprints (hex) of the API's TLS certificates,
  /// current and next. When set, the app refuses any other certificate, even
  /// one the device trusts (protects against rogue or corporate CAs).
  static const pinnedCertSha256 = String.fromEnvironment('API_PINNED_CERT_SHA256');

  static bool get isSecureTransport => apiBaseUrl.startsWith('https://');
}
