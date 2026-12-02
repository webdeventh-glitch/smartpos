import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show Color;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'app_logger.dart';

/// Handles persistent storage, resizing, compression, and resolution of product images.
class ProductImageService {
  ProductImageService._();

  static int _sequence = 0;

  /// Resolves the managed product images directory (`%LOCALAPPDATA%/SmartPOS/product_images`).
  static Directory resolveStorageDirectory({Directory? directoryOverride}) {
    if (directoryOverride != null) return directoryOverride;
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return Directory(p.join(base, 'SmartPOS', 'product_images'));
  }

  /// Resolves an image path from `Product.imagePath` with fallback for legacy
  /// records that stored file paths inside `Product.imageColor`.
  static String? resolveImagePath({String? imagePath, String? imageColor}) {
    final direct = imagePath?.trim() ?? '';
    if (direct.isNotEmpty) return direct;
    final legacy = imageColor?.trim() ?? '';
    if (legacy.isNotEmpty && !legacy.startsWith('#')) {
      return legacy;
    }
    return null;
  }

  /// Safely parses a hex color string (`#RRGGBB` or `#AARRGGBB`).
  static Color parseHexColor(
    String? hex, {
    Color fallback = const Color(0xFF004EEB),
  }) {
    final clean = (hex ?? '').trim();
    if (!clean.startsWith('#')) return fallback;
    final body = clean.substring(1);
    if (body.length != 6 && body.length != 8) return fallback;
    final parsed = int.tryParse(body.length == 6 ? 'FF$body' : body, radix: 16);
    return parsed != null ? Color(parsed) : fallback;
  }

  /// Copies, resizes (max [maxDimension]px), and compresses [sourcePath] into
  /// `SmartPOS/product_images/`. Returns the managed file path, or `null` if invalid.
  ///
  /// Heavy image decoding/resizing/encoding runs in a background [Isolate] so
  /// the UI thread never freezes while processing large product photos.
  static Future<String?> saveCompressedProductImage(
    String sourcePath, {
    String? existingImagePath,
    Directory? directoryOverride,
    int maxDimension = 512,
    int jpegQuality = 82,
  }) async {
    try {
      final sourceFile = File(sourcePath);
      if (!await sourceFile.exists()) return null;

      final bytes = await sourceFile.readAsBytes();
      if (bytes.isEmpty) return null;

      final dir = resolveStorageDirectory(directoryOverride: directoryOverride);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      _sequence++;
      final stamp = '${DateTime.now().millisecondsSinceEpoch}_$_sequence';
      final dirPath = dir.path;
      final sourceExt = p.extension(sourcePath).toLowerCase();

      // Run all CPU-heavy image work in a background isolate to avoid UI jank.
      final result = await Isolate.run(() {
        return _processImageInIsolate(
          bytes,
          dirPath,
          stamp,
          sourceExt,
          maxDimension,
          jpegQuality,
        );
      });

      if (result == null) return null;

      await File(result.destination)
          .writeAsBytes(result.outputBytes, flush: true);

      if (existingImagePath != null &&
          existingImagePath != result.destination) {
        await deleteManagedImage(
          existingImagePath,
          directoryOverride: directoryOverride,
        );
      }

      return result.destination;
    } catch (e, st) {
      AppLogger.warning(
        'ProductImageService',
        'Failed saving compressed product image "$sourcePath"',
        e,
        st,
      );
      return null;
    }
  }

  /// Pure-data result from the isolate so no dart:ui types cross the boundary.
  static _ImageProcessResult? _processImageInIsolate(
    Uint8List bytes,
    String dirPath,
    String stamp,
    String sourceExt,
    int maxDimension,
    int jpegQuality,
  ) {
    final decoded = _tryDecode(bytes);

    if (decoded != null) {
      final resized = _resizeIfNeeded(decoded, maxDimension);
      final needsAlpha = _hasTransparentPixels(resized);
      if (needsAlpha) {
        final dest = p.join(dirPath, 'prod_$stamp.png');
        final out = Uint8List.fromList(img.encodePng(resized, level: 6));
        return _ImageProcessResult(dest, out);
      } else {
        final dest = p.join(dirPath, 'prod_$stamp.jpg');
        final out =
            Uint8List.fromList(img.encodeJpg(resized, quality: jpegQuality));
        return _ImageProcessResult(dest, out);
      }
    } else {
      final ext = sourceExt.isEmpty ? '.jpg' : sourceExt;
      final dest = p.join(dirPath, 'prod_$stamp$ext');
      return _ImageProcessResult(dest, bytes);
    }
  }

  /// Deletes [imagePath] if it is owned inside SmartPOS's managed image folders.
  static Future<void> deleteManagedImage(
    String? imagePath, {
    Directory? directoryOverride,
  }) async {
    final clean = imagePath?.trim() ?? '';
    if (clean.isEmpty || clean.startsWith('#')) return;
    try {
      final managedDir = resolveStorageDirectory(
        directoryOverride: directoryOverride,
      );
      final normalizedTarget = p.normalize(clean).toLowerCase();
      final normalizedManaged = p.normalize(managedDir.path).toLowerCase();
      if (!p.isWithin(normalizedManaged, normalizedTarget)) {
        return;
      }
      final file = File(clean);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e, st) {
      AppLogger.warning(
        'ProductImageService',
        'Failed deleting old product image "$clean"',
        e,
        st,
      );
    }
  }

  static img.Image? _tryDecode(Uint8List bytes) {
    try {
      return img.decodeImage(bytes);
    } catch (_) {
      return null;
    }
  }

  static img.Image _resizeIfNeeded(img.Image source, int maxDimension) {
    if (source.width <= maxDimension && source.height <= maxDimension) {
      return source;
    }
    if (source.width >= source.height) {
      return img.copyResize(
        source,
        width: maxDimension,
        interpolation: img.Interpolation.average,
      );
    }
    return img.copyResize(
      source,
      height: maxDimension,
      interpolation: img.Interpolation.average,
    );
  }

  static bool _hasTransparentPixels(img.Image image) {
    if (!image.hasAlpha) return false;
    for (final pixel in image) {
      if (pixel.a < 250) {
        return true;
      }
    }
    return false;
  }
}

/// Lightweight data class to pass image processing results out of an isolate
/// (no dart:ui types — only primitives and byte buffers).
class _ImageProcessResult {
  final String destination;
  final Uint8List outputBytes;
  _ImageProcessResult(this.destination, this.outputBytes);
}
