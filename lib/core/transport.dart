import 'dart:io';

Uri? parseHttpsEndpoint(String input) {
  final value = input.trim();
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      RegExp(r'^https://[^/?#]*@', caseSensitive: false).hasMatch(value) ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return uri;
}

HttpClient secureHttpClient() => HttpClient(
  context: SecurityContext(withTrustedRoots: true)
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2,
);
