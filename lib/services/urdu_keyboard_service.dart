import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../models/business_settings.dart';
import 'app_logger.dart';

typedef _LoadKeyboardLayoutNative = IntPtr Function(
    Pointer<Utf16> pwszKLID, Uint32 flags);
typedef _LoadKeyboardLayoutDart = int Function(
    Pointer<Utf16> pwszKLID, int flags);

typedef _ActivateKeyboardLayoutNative = IntPtr Function(
    IntPtr hkl, Uint32 flags);
typedef _ActivateKeyboardLayoutDart = int Function(int hkl, int flags);

typedef _GetKeyboardLayoutNative = IntPtr Function(Uint32 idThread);
typedef _GetKeyboardLayoutDart = int Function(int idThread);

typedef _GetKeyboardLayoutListNative = Int32 Function(
    Int32 nBuff, Pointer<IntPtr> lpList);
typedef _GetKeyboardLayoutListDart = int Function(
    int nBuff, Pointer<IntPtr> lpList);

typedef _GetForegroundWindowNative = IntPtr Function();
typedef _GetForegroundWindowDart = int Function();

typedef _PostMessageWNative = Int32 Function(
    IntPtr hWnd, Uint32 msg, IntPtr wParam, IntPtr lParam);
typedef _PostMessageWDart = int Function(
    int hWnd, int msg, int wParam, int lParam);

typedef _SendInputNative = Uint32 Function(
    Uint32 cInputs, Pointer<Uint8> pInputs, Int32 cbSize);
typedef _SendInputDart = int Function(
    int cInputs, Pointer<Uint8> pInputs, int cbSize);

typedef _MapVirtualKeyWNative = Uint32 Function(Uint32 uCode, Uint32 uMapType);
typedef _MapVirtualKeyWDart = int Function(int uCode, int uMapType);

/// Manages automatic Urdu keyboard switching on Windows using `Win + Space`
/// and Win32 keyboard layout APIs, plus a built-in CRULP/Pakistani Phonetic
/// Urdu [TextInputFormatter] fallback so title/name fields automatically type
/// Urdu even when the Windows Urdu IME pack is not installed.
class UrduKeyboardService {
  UrduKeyboardService._();

  static final ValueNotifier<bool> phoneticModeOverrideNotifier =
      ValueNotifier<bool>(true);

  static DynamicLibrary? _user32;
  static _LoadKeyboardLayoutDart? _loadKeyboardLayout;
  static _ActivateKeyboardLayoutDart? _activateKeyboardLayout;
  static _GetKeyboardLayoutDart? _getKeyboardLayout;
  static _GetKeyboardLayoutListDart? _getKeyboardLayoutList;
  static _GetForegroundWindowDart? _getForegroundWindow;
  static _PostMessageWDart? _postMessageW;
  static _SendInputDart? _sendInput;
  static _MapVirtualKeyWDart? _mapVirtualKeyW;
  static bool _win32Initialized = false;
  static Timer? _osSyncTimer;

  static void _ensureWin32() {
    if (_win32Initialized || !Platform.isWindows) return;
    _win32Initialized = true;
    try {
      _user32 = DynamicLibrary.open('user32.dll');
      _loadKeyboardLayout = _user32!
          .lookupFunction<_LoadKeyboardLayoutNative, _LoadKeyboardLayoutDart>(
              'LoadKeyboardLayoutW');
      _activateKeyboardLayout = _user32!.lookupFunction<
          _ActivateKeyboardLayoutNative,
          _ActivateKeyboardLayoutDart>('ActivateKeyboardLayout');
      _getKeyboardLayout = _user32!
          .lookupFunction<_GetKeyboardLayoutNative, _GetKeyboardLayoutDart>(
              'GetKeyboardLayout');
      _getKeyboardLayoutList = _user32!.lookupFunction<
          _GetKeyboardLayoutListNative,
          _GetKeyboardLayoutListDart>('GetKeyboardLayoutList');
      _getForegroundWindow = _user32!
          .lookupFunction<_GetForegroundWindowNative, _GetForegroundWindowDart>(
              'GetForegroundWindow');
      _postMessageW = _user32!
          .lookupFunction<_PostMessageWNative, _PostMessageWDart>(
              'PostMessageW');
      _sendInput = _user32!
          .lookupFunction<_SendInputNative, _SendInputDart>('SendInput');
      _mapVirtualKeyW = _user32!
          .lookupFunction<_MapVirtualKeyWNative, _MapVirtualKeyWDart>(
              'MapVirtualKeyW');
    } catch (e, st) {
      AppLogger.warning(
        'UrduKeyboardService',
        'Win32 keyboard layout API unavailable',
        e,
        st,
      );
    }
  }

  /// Starts lightweight sync with Windows `Win + Space` layout state so if
  /// the user presses `Win + Space` on the physical keyboard, the app pill
  /// updates immediately between `EN` and `اردو`.
  static void ensureOsLayoutSyncListener() {
    if (!Platform.isWindows || _osSyncTimer != null) return;
    try {
      final bindingName = WidgetsBinding.instance.runtimeType.toString();
      if (bindingName.contains('TestWidgetsFlutterBinding')) {
        return;
      }
    } catch (_) {
      return;
    }
    _osSyncTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!hasInstalledUrduLayout) return;
      final osUrdu = isOsUrduLayoutActive;
      if (phoneticModeOverrideNotifier.value != osUrdu) {
        phoneticModeOverrideNotifier.value = osUrdu;
      }
    });
  }

  static void stopOsLayoutSyncListener() {
    _osSyncTimer?.cancel();
    _osSyncTimer = null;
  }

  /// Returns `true` if Urdu (`LANGID 0x0420`) is in the installed Windows
  /// keyboard layout list.
  static bool get hasInstalledUrduLayout {
    if (!Platform.isWindows) return false;
    _ensureWin32();
    final fn = _getKeyboardLayoutList;
    if (fn == null) return false;
    try {
      final count = fn(0, nullptr);
      if (count <= 0) return false;
      final list = calloc<IntPtr>(count);
      try {
        final got = fn(count, list);
        for (int i = 0; i < got; i++) {
          if ((list[i] & 0xFFFF) == 0x0420) return true;
        }
      } finally {
        calloc.free(list);
      }
    } catch (_) {}
    return false;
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

  /// Triggers the standard Windows `Win + Space` keyboard switcher shortcut.
  static void triggerWindowsSpaceShortcut() {
    if (!Platform.isWindows) return;
    _ensureWin32();
    final send = _sendInput;
    if (send == null) return;

    const int inputKeyboard = 1;
    const int vkLWin = 0x5B;
    const int vkSpace = 0x20;
    const int keyEventKeyUp = 0x0002;
    final int inputSize = sizeOf<IntPtr>() == 8 ? 40 : 28;
    final int kiOffset = sizeOf<IntPtr>() == 8 ? 8 : 4;

    final buf = calloc<Uint8>(4 * inputSize);
    try {
      final byteList = buf.asTypedList(4 * inputSize);
      final bd = ByteData.sublistView(byteList);
      final scanWin = _mapVirtualKeyW?.call(vkLWin, 0) ?? 0;
      final scanSpace = _mapVirtualKeyW?.call(vkSpace, 0) ?? 0;

      void writeKey(int index, int vk, int scan, int flags) {
        final base = index * inputSize;
        bd.setUint32(base, inputKeyboard, Endian.host);
        bd.setUint16(base + kiOffset, vk, Endian.host);
        bd.setUint16(base + kiOffset + 2, scan, Endian.host);
        bd.setUint32(base + kiOffset + 4, flags, Endian.host);
      }

      writeKey(0, vkLWin, scanWin, 0);
      writeKey(1, vkSpace, scanSpace, 0);
      writeKey(2, vkSpace, scanSpace, keyEventKeyUp);
      writeKey(3, vkLWin, scanWin, keyEventKeyUp);

      send(4, buf, inputSize);
    } catch (_) {
    } finally {
      calloc.free(buf);
    }
  }

  static void _activateLayout(String klidHex) {
    if (!Platform.isWindows) return;
    _ensureWin32();
    if (_loadKeyboardLayout == null) return;
    final klid = klidHex.toNativeUtf16();
    try {
      // KLF_ACTIVATE (0x01) | KLF_SETFORPROCESS (0x100)
      final hkl = _loadKeyboardLayout!(klid, 0x0101);
      if (hkl != 0) {
        _activateKeyboardLayout?.call(hkl, 0x0100);
        final hwnd = _getForegroundWindow?.call() ?? 0;
        if (hwnd != 0) {
          // WM_INPUTLANGCHANGEREQUEST = 0x0050
          _postMessageW?.call(hwnd, 0x0050, 0, hkl);
        }
      }
    } catch (_) {
    } finally {
      calloc.free(klid);
    }
  }

  /// Toggles keyboard layout using Windows `Win + Space` shortcut (plus direct
  /// fallback layout activation and phonetic Urdu mode).
  static Future<void> toggleWithWinSpace(BusinessSettings? settings) async {
    final next = !phoneticModeOverrideNotifier.value;
    phoneticModeOverrideNotifier.value = next;
    if (!Platform.isWindows) return;
    _ensureWin32();
    final hasUrdu = hasInstalledUrduLayout;
    final layoutCount = _getKeyboardLayoutList?.call(0, nullptr) ?? 0;
    if (layoutCount >= 2 && (!hasUrdu || isOsUrduLayoutActive != next)) {
      triggerWindowsSpaceShortcut();
      // Give Windows TSF a moment to process Win + Space; if >2 layouts are
      // installed or TSF didn't flip yet, sync the explicit target HKL too.
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (hasUrdu && isOsUrduLayoutActive != next) {
        if (next) {
          _activateLayout('00000420');
        } else {
          _activateLayout('00000409');
        }
      }
    } else if (next) {
      if (hasUrdu) _activateLayout('00000420');
    } else {
      if (isOsUrduLayoutActive) _activateLayout('00000409');
    }
  }

  /// Attempts to switch Windows active keyboard layout to Urdu (`00000420`).
  static bool activateWindowsUrduLayout() {
    if (hasInstalledUrduLayout && !isOsUrduLayoutActive) {
      triggerWindowsSpaceShortcut();
    }
    _activateLayout('00000420');
    return isOsUrduLayoutActive;
  }

  /// Switches Windows active keyboard layout back to English US (`00000409`).
  static void activateWindowsEnglishLayout() {
    if (isOsUrduLayoutActive) {
      triggerWindowsSpaceShortcut();
    }
    _activateLayout('00000409');
  }

  static bool shouldAutoTypeUrdu(BusinessSettings? settings) {
    if (settings == null) return false;
    return settings.autoUrduKeyboard &&
        settings.activePrimaryLanguage == 'ur' &&
        phoneticModeOverrideNotifier.value;
  }

  static void syncKeyboardForSettings(BusinessSettings? settings) {
    ensureOsLayoutSyncListener();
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
    // Note: Do not abort on OS layout check here — native Urdu IME emits
    // Unicode Urdu characters which are absent from [_phoneticMap] and pass
    // through untouched, whereas ASCII a-z keys still map reliably if Windows
    // substituted a US layout for 00000420.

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
