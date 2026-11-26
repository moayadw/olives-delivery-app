import 'dart:convert';
import 'package:http/http.dart' as http;

import 'config.dart';

class ApiException implements Exception {
  ApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;

  /// True when the phone could not reach the server — the offline queue uses this.
  bool get isNetwork => statusCode == null;

  @override
  String toString() => message;
}

/// Thin wrapper around `http` that adds the JWT and turns errors into [ApiException].
class ApiClient {
  ApiClient({String? baseUrl}) : baseUrl = baseUrl ?? AppConfig.apiBaseUrl;

  final String baseUrl;
  String? token;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Uri _uri(String path, [Map<String, String?>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null) q[k] = v;
    });
    return Uri.parse('$baseUrl$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<dynamic> get(String path, {Map<String, String?>? query}) =>
      _send(() => http.get(_uri(path, query), headers: _headers));

  Future<dynamic> post(String path, [Object? body]) =>
      _send(() => http.post(_uri(path), headers: _headers, body: body == null ? null : jsonEncode(body)));

  Future<dynamic> put(String path, [Object? body]) =>
      _send(() => http.put(_uri(path), headers: _headers, body: body == null ? null : jsonEncode(body)));

  Future<dynamic> delete(String path) => _send(() => http.delete(_uri(path), headers: _headers));

  /// Multipart upload — used for proof of delivery (signature + photos).
  Future<dynamic> multipart(
    String path, {
    required Map<String, String> fields,
    Map<String, List<int>> bytesFiles = const {},
    Map<String, List<String>> pathFiles = const {},
  }) {
    return _send(() async {
      final req = http.MultipartRequest('POST', _uri(path));
      if (token != null) req.headers['Authorization'] = 'Bearer $token';
      req.fields.addAll(fields);
      bytesFiles.forEach((name, bytes) {
        req.files.add(http.MultipartFile.fromBytes(name, bytes, filename: '$name.png'));
      });
      for (final entry in pathFiles.entries) {
        for (final p in entry.value) {
          req.files.add(await http.MultipartFile.fromPath(entry.key, p));
        }
      }
      return http.Response.fromStream(await req.send());
    });
  }

  Future<dynamic> _send(Future<http.Response> Function() call) async {
    http.Response res;
    try {
      res = await call().timeout(const Duration(seconds: 30));
    } on http.ClientException {
      throw ApiException('No connection to the server.');
    } on Exception {
      throw ApiException('The server did not respond.');
    }

    final body = res.body.isEmpty ? null : _tryDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) return body;

    final message = body is Map && body['error'] != null
        ? body['error'].toString()
        : body is Map && body['title'] != null
            ? body['title'].toString()
            : 'Request failed (${res.statusCode}).';
    throw ApiException(message, res.statusCode);
  }

  static dynamic _tryDecode(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return s;
    }
  }
}
