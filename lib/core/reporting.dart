import 'dart:convert';
import 'dart:io';

import 'transport.dart';

enum ReportReason {
  harmful('Harmful or dangerous content'),
  hateful('Hate or harassment'),
  sexual('Sexual content'),
  privacy('Personal information'),
  other('Other');

  const ReportReason(this.label);
  final String label;
}

class Reporting {
  Reporting(String url) : endpoint = parseHttpsEndpoint(url);

  static final configured = Reporting(
    const String.fromEnvironment('FLUX_REPORT_URL'),
  );

  static const excerptLimit = 4000;
  final Uri? endpoint;

  Future<void> send(ReportReason reason, String excerpt) async {
    final destination = endpoint;
    if (destination == null) throw StateError('Reporting unavailable.');
    final text = excerpt.trim();
    if (text.isEmpty || text.runes.length > excerptLimit) {
      throw const FormatException('Report excerpt is missing or too long.');
    }
    final body = utf8.encode(
      jsonEncode({'reason': reason.name, 'excerpt': text}),
    );
    final client = secureHttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      Future<void> post() async {
        final request = await client.postUrl(destination);
        request.followRedirects = false;
        request.headers.contentType = ContentType.json;
        request.contentLength = body.length;
        request.add(body);
        final response = await request.close();
        // The reporting endpoint acknowledges accepted reports with HTTP 204.
        if (response.statusCode != HttpStatus.noContent) {
          throw const HttpException('Report could not be confirmed.');
        }
        await response.drain<void>();
      }

      await post().timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }
}
