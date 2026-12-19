// lib/core/media/direct_upload_service.dart
//
// Direct-to-R2 upload using backend-presigned URLs. The image bytes go from the phone to R2 ONLY; the backend
// (Railway) is only asked to authorize and to confirm (small JSON). No R2 credentials exist in the app.
//
//   1. POST {base}/media/upload/authorize {purpose, content_type, size, thumb_size}     (Bearer token)
//   2. PUT  upload_url        <- WebP bytes      (headers exactly as returned: they are part of the signature)
//   3. PUT  thumb_upload_url  <- thumbnail bytes
//   4. POST {base}/media/upload/confirm {upload_id}   -> {url, thumb_url, key}          (only after 2 and 3 succeeded)
//
// Pure Dart + package:http only, so it is fully testable with http's MockClient.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'image_compress_logic.dart';

enum DirectUploadFailure {
  /// Backend says image storage is not configured (503) - the screen may use the legacy path.
  notAvailable,
  unauthorized, // 401
  notPermitted, // 403 on authorize
  rejected, // confirm said the stored file is not acceptable (422) or authorize rejected the file (400)
  expired, // presigned URL / authorization expired and one automatic retry did not help
  network, // no connection / DNS / TLS
  timeout,
  failed, // anything else
}

class DirectUploadException implements Exception {
  DirectUploadException(this.kind, [this.detail = '']);
  final DirectUploadFailure kind;
  final String detail; // safe text only (never URLs with signatures)
  @override
  String toString() => 'DirectUploadException(${kind.name}${detail.isEmpty ? '' : ': $detail'})';
}

class UploadedImage {
  const UploadedImage({required this.url, required this.thumbUrl, required this.key});
  final String url;
  final String thumbUrl;
  final String key;
}

class DirectUploadService {
  DirectUploadService({required this.baseUrl, http.Client? client, this.apiTimeout = const Duration(seconds: 20), this.putTimeout = const Duration(seconds: 90)})
      : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  final Duration apiTimeout;
  final Duration putTimeout;

  /// Upload [image] and return its stable public URL. Throws [DirectUploadException].
  /// One automatic fresh authorization is attempted if the presigned URL turned out to be expired.
  Future<UploadedImage> upload({required String token, required ImageKind kind, required CompressedImage image}) async {
    DirectUploadException? last;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await _once(token, kind, image);
      } on DirectUploadException catch (e) {
        last = e;
        if (e.kind != DirectUploadFailure.expired) rethrow;
      }
    }
    throw last ?? DirectUploadException(DirectUploadFailure.failed);
  }

  Future<UploadedImage> _once(String token, ImageKind kind, CompressedImage image) async {
    final auth = await _authorize(token, kind, image);
    await _put(auth.uploadUrl, auth.headers, image.bytes, image.contentType);
    await _put(auth.thumbUrl, auth.thumbHeaders, image.thumbBytes, image.contentType);
    return _confirm(token, auth.uploadId);
  }

  // ---- steps -------------------------------------------------------------------------------------------------
  Future<_Auth> _authorize(String token, ImageKind kind, CompressedImage image) async {
    final r = await _guard(() => _client
        .post(Uri.parse('$baseUrl/media/upload/authorize'),
            headers: _jsonHeaders(token),
            body: json.encode({'purpose': kind.purpose, 'content_type': image.contentType, 'size': image.size, 'thumb_size': image.thumbSize}))
        .timeout(apiTimeout));
    if (r.statusCode == 503) throw DirectUploadException(DirectUploadFailure.notAvailable);
    if (r.statusCode == 401) throw DirectUploadException(DirectUploadFailure.unauthorized);
    if (r.statusCode == 403) throw DirectUploadException(DirectUploadFailure.notPermitted);
    if (r.statusCode == 400 || r.statusCode == 422) throw DirectUploadException(DirectUploadFailure.rejected, _detail(r));
    if (r.statusCode != 200) throw DirectUploadException(DirectUploadFailure.failed, 'authorize ${r.statusCode}');
    final d = _decode(r);
    final url = d['upload_url'], turl = d['thumb_upload_url'], id = d['upload_id'];
    if (url is! String || turl is! String || id is! String) throw DirectUploadException(DirectUploadFailure.failed, 'bad authorize response');
    return _Auth(id, url, turl, _headers(d['headers']), _headers(d['thumb_headers']));
  }

  Future<void> _put(String url, Map<String, String> headers, Uint8List bytes, String contentType) async {
    // Headers come from the server because they are part of the signature. Content-Length is set by the HTTP client from the body.
    final h = {for (final e in headers.entries) if (e.key.toLowerCase() != 'content-length') e.key: e.value};
    if (!h.keys.any((k) => k.toLowerCase() == 'content-type')) h['Content-Type'] = contentType;
    final r = await _guard(() => _client.put(Uri.parse(url), headers: h, body: bytes).timeout(putTimeout));
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    // R2 answers 403 for an expired or mismatching signature.
    if (r.statusCode == 403) throw DirectUploadException(DirectUploadFailure.expired);
    throw DirectUploadException(DirectUploadFailure.failed, 'upload ${r.statusCode}');
  }

  Future<UploadedImage> _confirm(String token, String uploadId) async {
    final r = await _guard(() => _client
        .post(Uri.parse('$baseUrl/media/upload/confirm'), headers: _jsonHeaders(token), body: json.encode({'upload_id': uploadId}))
        .timeout(apiTimeout));
    if (r.statusCode == 410) throw DirectUploadException(DirectUploadFailure.expired);
    if (r.statusCode == 401) throw DirectUploadException(DirectUploadFailure.unauthorized);
    if (r.statusCode == 422) throw DirectUploadException(DirectUploadFailure.rejected, _detail(r));
    if (r.statusCode != 200) throw DirectUploadException(DirectUploadFailure.failed, 'confirm ${r.statusCode}');
    final d = _decode(r);
    final url = d['url'];
    if (url is! String || !url.startsWith('https://')) throw DirectUploadException(DirectUploadFailure.failed, 'bad confirm response');
    return UploadedImage(url: url, thumbUrl: (d['thumb_url'] as String?) ?? '', key: (d['key'] as String?) ?? '');
  }

  // ---- helpers -----------------------------------------------------------------------------------------------
  Future<http.Response> _guard(Future<http.Response> Function() call) async {
    try {
      return await call();
    } on TimeoutException {
      throw DirectUploadException(DirectUploadFailure.timeout);
    } on DirectUploadException {
      rethrow;
    } catch (_) {
      throw DirectUploadException(DirectUploadFailure.network);
    }
  }

  static Map<String, String> _jsonHeaders(String token) => {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'};

  static Map<String, String> _headers(Object? raw) =>
      raw is Map ? {for (final e in raw.entries) e.key.toString(): e.value.toString()} : <String, String>{};

  static Map<String, dynamic> _decode(http.Response r) {
    try {
      return Map<String, dynamic>.from(json.decode(r.body) as Map);
    } catch (_) {
      throw DirectUploadException(DirectUploadFailure.failed, 'invalid server response');
    }
  }

  static String _detail(http.Response r) {
    try {
      final d = json.decode(r.body);
      if (d is Map && d['detail'] is String) return d['detail'] as String;
    } catch (_) {}
    return '';
  }
}

class _Auth {
  _Auth(this.uploadId, this.uploadUrl, this.thumbUrl, this.headers, this.thumbHeaders);
  final String uploadId;
  final String uploadUrl;
  final String thumbUrl;
  final Map<String, String> headers;
  final Map<String, String> thumbHeaders;
}
