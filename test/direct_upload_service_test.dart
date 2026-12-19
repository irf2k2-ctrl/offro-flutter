// Tests of the presigned direct-to-R2 upload (HTTP is mocked; nothing leaves the machine).
// Run: flutter test test/direct_upload_service_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:offro_user/core/media/direct_upload_service.dart';
import 'package:offro_user/core/media/image_compress_logic.dart';

const api = 'https://api.staging.example';
const r2host = 'acct.r2.cloudflarestorage.com';

CompressedImage image() =>
    CompressedImage(bytes: Uint8List.fromList(List.filled(120000, 7)), thumbBytes: Uint8List.fromList(List.filled(9000, 3)), contentType: kWebp, quality: 82);

Map<String, dynamic> authBody({String id = 'u1', String n = '1'}) => {
      'upload_id': id,
      'key': 'images/deal/2026/12/${'a' * 32}.webp',
      'upload_url': 'https://$r2host/offro/main$n?X-Amz-Signature=sig$n',
      'headers': {'Content-Type': 'image/webp', 'Content-Length': '120000', 'Cache-Control': 'public, max-age=31536000, immutable'},
      'thumb_upload_url': 'https://$r2host/offro/thumb$n?X-Amz-Signature=sigt$n',
      'thumb_headers': {'Content-Type': 'image/webp', 'Content-Length': '9000', 'Cache-Control': 'public, max-age=31536000, immutable'},
      'public_url': 'https://images.example/images/deal/2026/12/${'a' * 32}.webp',
      'expires_in': 600,
    };

http.Response json200(Object o) => http.Response(json.encode(o), 200, headers: {'content-type': 'application/json'});

class Recorder {
  final List<http.BaseRequest> requests = [];
  final List<Uint8List> bodies = [];
}

DirectUploadService svc(Recorder rec, Future<http.Response> Function(http.Request r) handler, {Duration? putTimeout}) => DirectUploadService(
      baseUrl: api,
      putTimeout: putTimeout ?? const Duration(seconds: 5),
      client: MockClient((r) async {
        rec.requests.add(r);
        rec.bodies.add(r.bodyBytes);
        return handler(r);
      }),
    );

void main() {
  test('happy path: authorize -> PUT image -> PUT thumbnail -> confirm, in that order', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async {
      if (r.url.path == '/media/upload/authorize') return json200(authBody());
      if (r.method == 'PUT') return http.Response('', 200);
      if (r.url.path == '/media/upload/confirm') {
        return json200({'url': 'https://images.example/images/deal/2026/12/${'a' * 32}.webp', 'thumb_url': 'https://images.example/t.webp', 'key': 'k'});
      }
      return http.Response('', 404);
    });
    final up = await s.upload(token: 'T0KEN', kind: ImageKind.deal, image: image());
    expect(up.url, startsWith('https://images.example/'));
    expect(rec.requests.map((r) => '${r.method} ${r.url.host}${r.url.path}').toList(), [
      'POST api.staging.example/media/upload/authorize',
      'PUT $r2host/offro/main1',
      'PUT $r2host/offro/thumb1',
      'POST api.staging.example/media/upload/confirm',
    ]);
  });

  test('authorization request carries purpose, content type, EXACT sizes and the bearer token', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async => r.url.path.endsWith('authorize') ? json200(authBody()) : (r.method == 'PUT' ? http.Response('', 200) : json200({'url': 'https://i/x.webp'})));
    await s.upload(token: 'T0KEN', kind: ImageKind.banner, image: image());
    final a = rec.requests.first as http.Request;
    expect(a.headers['Authorization'], 'Bearer T0KEN');
    final body = json.decode(a.body) as Map;
    expect(body, {'purpose': 'banner', 'content_type': 'image/webp', 'size': 120000, 'thumb_size': 9000});
  });

  test('PUT goes straight to the presigned URL with the exact bytes and signed headers (no Content-Length forced, no token)', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async => r.url.path.endsWith('authorize') ? json200(authBody()) : (r.method == 'PUT' ? http.Response('', 200) : json200({'url': 'https://i/x.webp'})));
    await s.upload(token: 'T0KEN', kind: ImageKind.deal, image: image());
    final put = rec.requests.where((r) => r.method == 'PUT').toList();
    expect(put.length, 2);
    expect(put[0].url.toString(), contains('X-Amz-Signature=sig1'));
    expect(put[0].headers['Content-Type'], 'image/webp');
    expect(put[0].headers['Cache-Control'], 'public, max-age=31536000, immutable');
    expect(put[0].headers.containsKey('Authorization'), isFalse, reason: 'the app token must never reach R2');
    expect(rec.bodies[1].length, 120000);
    expect(rec.bodies[2].length, 9000);
  });

  test('image bytes / base64 never go to the API host (Railway): every API body is small JSON', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async => r.url.path.endsWith('authorize') ? json200(authBody()) : (r.method == 'PUT' ? http.Response('', 200) : json200({'url': 'https://i/x.webp'})));
    await s.upload(token: 'T0KEN', kind: ImageKind.deal, image: image());
    for (var i = 0; i < rec.requests.length; i++) {
      if (rec.requests[i].url.host == 'api.staging.example') {
        expect(rec.bodies[i].length, lessThan(400), reason: 'API call ${rec.requests[i].url.path}');
        expect(utf8.decode(rec.bodies[i]).contains('base64'), isFalse);
        expect(utf8.decode(rec.bodies[i]).contains('data:image'), isFalse);
      }
    }
  });

  test('confirm is NOT called when the image upload fails', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async => r.url.path.endsWith('authorize') ? json200(authBody()) : http.Response('boom', 500));
    await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()),
        throwsA(isA<DirectUploadException>().having((e) => e.kind, 'kind', DirectUploadFailure.failed)));
    expect(rec.requests.any((r) => r.url.path.endsWith('confirm')), isFalse);
  });

  test('confirm is NOT called when the thumbnail upload fails', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async {
      if (r.url.path.endsWith('authorize')) return json200(authBody());
      if (r.url.path.contains('thumb')) return http.Response('boom', 500);
      return http.Response('', 200);
    });
    await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()), throwsA(isA<DirectUploadException>()));
    expect(rec.requests.any((r) => r.url.path.endsWith('confirm')), isFalse);
  });

  test('expired presigned URL (403): one automatic fresh authorization, then success', () async {
    final rec = Recorder();
    var authCalls = 0;
    final s = svc(rec, (r) async {
      if (r.url.path.endsWith('authorize')) {
        authCalls++;
        return json200(authBody(id: 'u$authCalls', n: '$authCalls'));
      }
      if (r.method == 'PUT') return r.url.path.endsWith('main1') ? http.Response('<Error>expired</Error>', 403) : http.Response('', 200);
      return json200({'url': 'https://images.example/ok.webp', 'key': 'k'});
    });
    final up = await s.upload(token: 't', kind: ImageKind.deal, image: image());
    expect(up.url, 'https://images.example/ok.webp');
    expect(authCalls, 2);
  });

  test('expired twice -> expired failure, nothing confirmed', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async => r.url.path.endsWith('authorize') ? json200(authBody()) : http.Response('expired', 403));
    await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()),
        throwsA(isA<DirectUploadException>().having((e) => e.kind, 'kind', DirectUploadFailure.expired)));
    expect(rec.requests.any((r) => r.url.path.endsWith('confirm')), isFalse);
  });

  test('confirm answers 410 (authorization expired) -> expired failure', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async {
      if (r.url.path.endsWith('authorize')) return json200(authBody());
      if (r.method == 'PUT') return http.Response('', 200);
      return http.Response('{"detail":"expired"}', 410);
    });
    await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()),
        throwsA(isA<DirectUploadException>().having((e) => e.kind, 'kind', DirectUploadFailure.expired)));
  });

  test('confirm answers 422 (file rejected) -> rejected, no retry', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async {
      if (r.url.path.endsWith('authorize')) return json200(authBody());
      if (r.method == 'PUT') return http.Response('', 200);
      return http.Response('{"detail":"Uploaded file is not a valid image"}', 422);
    });
    await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()),
        throwsA(isA<DirectUploadException>().having((e) => e.kind, 'kind', DirectUploadFailure.rejected)));
    expect(rec.requests.where((r) => r.url.path.endsWith('authorize')).length, 1);
  });

  test('storage not configured (503) -> notAvailable (screen may use the legacy path); nothing is PUT', () async {
    final rec = Recorder();
    final s = svc(rec, (r) async => http.Response('{"detail":"Image storage is not configured"}', 503));
    await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()),
        throwsA(isA<DirectUploadException>().having((e) => e.kind, 'kind', DirectUploadFailure.notAvailable)));
    expect(rec.requests.where((r) => r.method == 'PUT'), isEmpty);
  });

  test('401 / 403 / 400 on authorize map to unauthorized / notPermitted / rejected', () async {
    for (final e in {401: DirectUploadFailure.unauthorized, 403: DirectUploadFailure.notPermitted, 400: DirectUploadFailure.rejected}.entries) {
      final s = svc(Recorder(), (r) async => http.Response('{"detail":"x"}', e.key));
      await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()),
          throwsA(isA<DirectUploadException>().having((x) => x.kind, 'kind', e.value)), reason: 'HTTP ${e.key}');
    }
  });

  test('timeouts and network errors are classified', () async {
    final slow = svc(Recorder(), (r) async => throw TimeoutException('slow'));
    await expectLater(slow.upload(token: 't', kind: ImageKind.deal, image: image()),
        throwsA(isA<DirectUploadException>().having((e) => e.kind, 'kind', DirectUploadFailure.timeout)));
    final down = svc(Recorder(), (r) async => throw const SocketException('no route'));
    await expectLater(down.upload(token: 't', kind: ImageKind.deal, image: image()),
        throwsA(isA<DirectUploadException>().having((e) => e.kind, 'kind', DirectUploadFailure.network)));
  });

  test('garbage authorize response is a clean failure', () async {
    final s = svc(Recorder(), (r) async => http.Response('<html>oops</html>', 200));
    await expectLater(s.upload(token: 't', kind: ImageKind.deal, image: image()), throwsA(isA<DirectUploadException>()));
  });

  test('exception text never contains presigned URLs or the token', () async {
    final s = svc(Recorder(), (r) async => r.url.path.endsWith('authorize') ? json200(authBody()) : http.Response('boom', 500));
    try {
      await s.upload(token: 'SECRET-TOKEN', kind: ImageKind.deal, image: image());
      fail('should throw');
    } on DirectUploadException catch (e) {
      expect(e.toString().contains('X-Amz'), isFalse);
      expect(e.toString().contains('SECRET-TOKEN'), isFalse);
    }
  });

  test('source guard: the upload service never builds base64 and holds no R2 credentials', () {
    final src = File('lib/core/media/direct_upload_service.dart').readAsStringSync();
    expect(src.contains('base64Encode'), isFalse);
    expect(RegExp(r'(secret|access_key|R2_)', caseSensitive: false).hasMatch(src.replaceAll(RegExp(r'//.*'), '')), isFalse);
  });
}
