import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Result returned from a single offline/OS voice search capture attempt.
class PosVoiceSearchResult {
  final String text;
  final String? errorMessage;

  const PosVoiceSearchResult({
    this.text = '',
    this.errorMessage,
  });

  bool get hasMatch => text.trim().isNotEmpty;
}

/// Lightweight cross-platform hook for POS Voice Product Search.
///
/// On Windows, uses the built-in offline `System.Speech.Recognition` engine via
/// PowerShell (no internet or paid API required), optionally seeded with the
/// store's catalog product names for higher accuracy.
class PosVoiceSearchService {
  PosVoiceSearchService._();

  static bool get isSupportedOnCurrentPlatform => Platform.isWindows;

  /// Listens once (up to [timeoutSeconds]) from the default Windows microphone
  /// and returns recognized product keywords or an actionable fallback message.
  static Future<PosVoiceSearchResult> listenOnce({
    List<String> productHints = const [],
    int timeoutSeconds = 4,
  }) async {
    if (!Platform.isWindows) {
      return const PosVoiceSearchResult(
        errorMessage:
            'Voice search is currently available on Windows terminals only.',
      );
    }

    final cleanHints = productHints
        .map((e) => e.trim())
        .where((e) => e.length >= 2 && e.length <= 64)
        .take(250)
        .toList();

    final hintsJson = jsonEncode(cleanHints);
    final hintsBase64 = base64Encode(utf8.encode(hintsJson));
    final sec = timeoutSeconds.clamp(2, 10);

    final psScript = '''
\$ErrorActionPreference = 'Stop'
try {
  Add-Type -AssemblyName System.Speech
  \$engine = New-Object System.Speech.Recognition.SpeechRecognitionEngine
  \$hintsJson = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String('$hintsBase64'))
  \$hints = ConvertFrom-Json -InputObject \$hintsJson
  if (\$hints -and \$hints.Count -gt 0) {
    \$choices = New-Object System.Speech.Recognition.Choices
    foreach (\$h in \$hints) { [void]\$choices.Add([string]\$h) }
    \$gb = New-Object System.Speech.Recognition.GrammarBuilder
    \$gb.Append(\$choices)
    \$engine.LoadGrammar((New-Object System.Speech.Recognition.Grammar(\$gb)))
  }
  \$engine.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar))
  \$engine.SetInputToDefaultAudioDevice()
  \$res = \$engine.Recognize([TimeSpan]::FromSeconds($sec))
  \$engine.Dispose()
  if (\$res -and \$res.Text) {
    Write-Output ('OK:' + \$res.Text)
  } else {
    Write-Output 'EMPTY:'
  }
} catch {
  Write-Output ('ERR:' + \$_.Exception.Message)
}
''';

    final encodedCmd = base64Encode(utf16leEncode(psScript));

    try {
      final result = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-EncodedCommand',
          encodedCmd,
        ],
      ).timeout(Duration(seconds: sec + 4));

      final lines = result.stdout
          .toString()
          .split(RegExp(r'\r?\n'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      for (final line in lines.reversed) {
        if (line.startsWith('OK:')) {
          return PosVoiceSearchResult(text: line.substring(3).trim());
        }
        if (line.startsWith('EMPTY:')) {
          return const PosVoiceSearchResult(
            errorMessage: 'No speech detected. Speak clearly or scan/type SKU.',
          );
        }
        if (line.startsWith('ERR:')) {
          final rawErr = line.substring(4).trim();
          return PosVoiceSearchResult(
            errorMessage: rawErr.isEmpty
                ? 'Windows Speech microphone is not available.'
                : 'Voice mic unavailable: $rawErr',
          );
        }
      }

      return const PosVoiceSearchResult(
        errorMessage: 'Voice mic unavailable or no speech recognized.',
      );
    } on TimeoutException {
      return const PosVoiceSearchResult(
        errorMessage:
            'Voice listening timed out. Try again or use barcode/SKU.',
      );
    } catch (e) {
      return PosVoiceSearchResult(
        errorMessage: 'Voice recognition unavailable: $e',
      );
    }
  }

  /// Encodes [input] as UTF-16LE bytes for PowerShell `-EncodedCommand`.
  static List<int> utf16leEncode(String input) {
    final out = <int>[];
    for (final unit in input.codeUnits) {
      out.add(unit & 0xFF);
      out.add((unit >> 8) & 0xFF);
    }
    return out;
  }
}
