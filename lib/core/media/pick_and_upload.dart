// lib/core/media/pick_and_upload.dart
//
// One call per screen: pick -> compress to WebP -> upload straight to R2 (presigned) -> confirmed public URL.
//
//   final picked = await pickAndUploadImage(context, token: widget.token, kind: ImageKind.deal);
//   if (picked != null) setState(() => _dealImgB64 = picked.value);   // an https URL (or, see below, a data URI)
//
// The returned value is what the screen already knows how to save: the existing save endpoints accept an http(s) URL and keep it as is.
// The record is updated by the screen's normal Save call, i.e. only after the upload was confirmed. Old files are never deleted.
//
// LEGACY FALLBACK: only when the backend answers "image storage not configured" (503) - e.g. a build pointed at an environment where R2
// is not enabled yet - the compressed image is returned as a data URI so the old save path keeps working exactly as before.
// Every other failure shows a message and returns null (nothing is saved).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../constants/app_constants.dart';
import '../l10n/l10n.dart';
import 'direct_upload_service.dart';
import 'image_compress_logic.dart';
import 'image_compress_service.dart';

class PickedImage {
  const PickedImage({required this.value, required this.direct});

  /// https URL of the uploaded image (direct == true) or a `data:image/...;base64,` URI (legacy fallback, direct == false).
  final String value;
  final bool direct;
}

/// Maps a failure to the l10n message shown to the user (kept separate so it is testable without a BuildContext).
String uploadFailureMessage(dynamic l10n, DirectUploadFailure kind) {
  switch (kind) {
    case DirectUploadFailure.network:
    case DirectUploadFailure.timeout:
      return l10n.imageUploadNoConnection as String;
    case DirectUploadFailure.rejected:
      return l10n.imageUploadRejected as String;
    case DirectUploadFailure.unauthorized:
      return l10n.imageUploadSignIn as String;
    default:
      return l10n.imageUploadFailed as String;
  }
}

Future<PickedImage?> pickAndUploadImage(
  BuildContext context, {
  required String token,
  required ImageKind kind,
  ImagePicker? picker,
  ImageEncoder encoder = const PluginImageEncoder(),
  DirectUploadService? service,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final nav = Navigator.of(context, rootNavigator: true);

  final XFile? file;
  try {
    file = await (picker ?? ImagePicker()).pickImage(
      source: ImageSource.gallery,
      maxWidth: kind.maxPx.toDouble(),
      maxHeight: kind.maxPx.toDouble(),
      requestFullMetadata: false,
    );
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.imageUploadFailed), backgroundColor: Colors.red));
    return null;
  }
  if (file == null) return null;
  if (!context.mounted) return null;

  var dialogOpen = true;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (_) => PopScope(
      canPop: false,
      child: Center(
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 14),
              Text(l10n.imageUploadPreparing, style: const TextStyle(fontSize: 14, color: Colors.black87, decoration: TextDecoration.none)),
            ]),
          ),
        ),
      ),
    ),
  ).whenComplete(() => dialogOpen = false));

  void closeDialog() {
    if (dialogOpen && nav.canPop()) nav.pop();
  }

  try {
    final CompressedImage image = await compressForUpload(encoder, file.path, kind);
    try {
      final up = await (service ?? DirectUploadService(baseUrl: kBaseUrl)).upload(token: token, kind: kind, image: image);
      closeDialog();
      return PickedImage(value: up.url, direct: true);
    } on DirectUploadException catch (e) {
      closeDialog();
      if (e.kind == DirectUploadFailure.notAvailable) {
        return PickedImage(value: 'data:${image.contentType};base64,${base64Encode(image.bytes)}', direct: false);
      }
      messenger.showSnackBar(SnackBar(content: Text(uploadFailureMessage(l10n, e.kind)), backgroundColor: Colors.red));
      return null;
    }
  } on ImageCompressException {
    closeDialog();
    messenger.showSnackBar(SnackBar(content: Text(l10n.imageUploadRejected), backgroundColor: Colors.red));
    return null;
  } catch (_) {
    closeDialog();
    messenger.showSnackBar(SnackBar(content: Text(l10n.imageUploadFailed), backgroundColor: Colors.red));
    return null;
  }
}
