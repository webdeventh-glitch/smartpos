import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/business_settings.dart';
import 'app_logger.dart';

typedef _LoadKeyboardLayoutNative = IntPtr Function(
    Pointer<Utf16> pwszKLID, Uint32 flags);
typedef _LoadKeyboardLayoutDart = int Function(
    Pointer<Utf16> pwszKLID, int flags);

typedef _GetKeyboardLayoutNative = IntPtr Function(Uint32 idThread);
typedef _GetKeyboardLayoutDart = int Function(int idThread);

/// Manages automatic Urdu keyboard switching on Windows (Win32 KLID `00000420`)
/// and provides a built-in CRULP/Pakistani Phonetic Urdu [TextInputFormatter]
/// fallback so title/name fields automatically type Urdu even when the Windows
/// Urdu IME pack is not installed.
class UrduKeyboardService {
  UrduKeyboardService._();

  static final ValueNotifier<bool> phoneticModeOverrideNotifier =
      ValueNotifier<bool>(true);

  static DynamicLibrary? _user32;
  static _LoadKeyboardLayoutDart? _loadKeyboardLayout;
  static _GetKeyboardLayoutDart? _getKeyboardLayout;
  static bool _win32Initialized = false;

  static void _ensureWin32() {
    if (_win32Initialized || !Platform.isWindows) return;
    _win32Initialized = true;
    try {
      _user32 = DynamicLibrary.open('user32.dll');
      _loadKeyboardLayout = _user32!
          .lookupFunction<_LoadKeyboardLayoutNative, _LoadKeyboardLayoutDart>(
              'LoadKeyboardLayoutW');
      _getKeyboardLayout = _user32!
          .lookupFunction<_GetKeyboardLayoutNative, _GetKeyboardLayoutDart>(
              'GetKeyboardLayout');
    } catch (e, st) {
      AppLogger.warning(
        'UrduKeyboardService',
        'Win32 keyboard layout API unavailable',
        e,
        st,
      );
    }
  }

  /// Returns `true` if Windows active keyboard layout is currently Urdu (`LANGID 0x0420`).
  static bool get isOsUrduLayoutActive {
    if (!Platform.isWindows) return false;
    _ensureWin32();
    try {
      if (_getKeyboardLayout == null) return false;
      final hkl = _getKeyboardLayout!(0);
      final langId = hkl & 0xFFFF;
      return langId == 0x0420;
    } catch (_) {
      return false;
    }
  }

  /// Attempts to switch Windows active keyboard layout to Urdu (`00000420`).
  static bool activateWindowsUrduLayout() {
    if (!Platform.isWindows) return false;
    _ensureWin32();
    if (_loadKeyboardLayout == null) return false;
    final klid = '00000420'.toNativeUtf16();
    try {
      _loadKeyboardLayout!(klid, 1); // KLF_ACTIVATE = 1
      return isOsUrduLayoutActive;
    } catch (_) {
      return false;
    } finally {
      calloc.free(klid);
    }
  }

  /// Switches Windows active keyboard layout back to English US (`00000409`).
  static void activateWindowsEnglishLayout() {
    if (!Platform.isWindows) return;
    _ensureWin32();
    if (_loadKeyboardLayout == null) return;
    final klid = '00000409'.toNativeUtf16();
    try {
      _loadKeyboardLayout!(klid, 1);
    } catch (_) {
    } finally {
      calloc.free(klid);
    }
  }

  static bool shouldAutoTypeUrdu(BusinessSettings? settings) {
    if (settings == null) return false;
    return settings.autoUrduKeyboard &&
        settings.activePrimaryLanguage == 'ur' &&
        phoneticModeOverrideNotifier.value;
  }

  static void syncKeyboardForSettings(BusinessSettings? settings) {
    if (shouldAutoTypeUrdu(settings)) {
      activateWindowsUrduLayout();
    } else if (Platform.isWindows && isOsUrduLayoutActive) {
      activateWindowsEnglishLayout();
    }
  }

  /// Builds input formatters for title/name/description/search text inputs so
  /// typing automatically produces Urdu characters when `autoUrduKeyboard` is
  /// active and Primary Language is Urdu (unless OS Urdu IME is already typing Urdu).
  static List<TextInputFormatter>? textInputFormatters(
    BusinessSettings? settings, {
    bool allowPhoneticUrdu = true,
  }) {
    if (!allowPhoneticUrdu || !shouldAutoTypeUrdu(settings)) return null;
    return [UrduPhoneticInputFormatter(settingsProvider: () => settings)];
  }
}

/// Pakistani CRULP-inspired phonetic keystroke mapper.
/// Only transforms newly inserted ASCII letters (`a-z`, `A-Z`, `,`, `.`, `?`)
/// when [BusinessSettings.autoUrduKeyboard] is ON, Primary Language is `'ur'`,
/// and the Windows Urdu keyboard layout (`0x0420`) is NOT already active.
class UrduPhoneticInputFormatter extends TextInputFormatter {
  final BusinessSettings? Function() settingsProvider;

  UrduPhoneticInputFormatter({required this.settingsProvider});

  static const Map<String, String> _phoneticMap = {
    'a': 'ا',
    'A': 'آ',
    'b': 'ب',
    'B': 'ٻ',
    'p': 'پ',
    'P': 'پ',
    't': 'ت',
    'T': 'ٹ',
    'C': 'ث',
    'j': 'ج',
    'c': 'چ',
    'H': 'ح',
    'K': 'خ',
    'd': 'د',
    'D': 'ڈ',
    'Z': 'ذ',
    'r': 'ر',
    'R': 'ڑ',
    'z': 'ز',
    'X': 'ژ',
    's': 'س',
    'S': 'ش',
    'x': 'ص',
    'J': 'ض',
    'v': 'ط',
    'V': 'ظ',
    'e': 'ع',
    'E': 'ے',
    'G': 'غ',
    'f': 'ف',
    'F': 'ف',
    'q': 'ق',
    'Q': 'ق',
    'k': 'ک',
    'g': 'گ',
    'l': 'ل',
    'L': 'ل',
    'm': 'م',
    'M': 'م',
    'n': 'ن',
    'N': 'ں',
    'w': 'و',
    'W': 'ؤ',
    'o': 'ہ',
    'O': 'ۃ',
    'h': 'ھ',
    'y': 'ی',
    'Y': 'ۓ',
    'i': 'ی',
    'I': 'ئ',
    'u': 'ء',
    'U': 'ئ',
    ',': '،',
    '?': '؟',
    ';': '؛',
  };

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final settings = settingsProvider();
    if (!UrduKeyboardService.shouldAutoTypeUrdu(settings)) return newValue;
    if (UrduKeyboardService.isOsUrduLayoutActive) return newValue;

    final oldText = oldValue.text;
    final newText = newValue.text;
    if (newText.length <= oldText.length) return newValue;

    // Identify inserted substring cleanly
    final selectionEnd = newValue.selection.extentOffset;
    final delta = newText.length - oldText.length;
    if (selectionEnd < delta || selectionEnd > newText.length) return newValue;
    final insertStart = selectionEnd - delta;
    final inserted = newText.substring(insertStart, selectionEnd);

    // Only convert plain single/short ASCII letter sequences typed cleanly
    var changed = false;
    final buf = StringBuffer();
    for (var i = 0; i < inserted.length; i++) {
      final ch = inserted[i];
      final mapped = _phoneticMap[ch];
      if (mapped != null) {
        buf.write(mapped);
        changed = true;
      } else {
        buf.write(ch);
      }
    }
    if (!changed) return newValue;

    final converted = buf.toString();
    final updated = newText.replaceRange(insertStart, selectionEnd, converted);
    final newCursor = insertStart + converted.length;
    return TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: newCursor),
    );
  }
}
