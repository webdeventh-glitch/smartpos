import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import '../../../models/models.dart';
import '../../../services/ai_assistant_service.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/smart_menu_dropdown.dart';

/// Modular Tab 8: AI Business Advisor (BYO Gemini / OpenAI) configuration view.
class AiSettingsTab extends StatefulWidget {
  final BusinessSettings settings;

  const AiSettingsTab({
    super.key,
    required this.settings,
  });

  @override
  State<AiSettingsTab> createState() => _AiSettingsTabState();
}

class _AiSettingsTabState extends State<AiSettingsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  AiSettings _aiSettings = AiSettings();
  final TextEditingController _aiApiKeyCtrl = TextEditingController();
  bool _obscureAiKey = true;
  bool _isTestingAi = false;

  @override
  void initState() {
    super.initState();
    _loadAiSettings();
  }

  Future<void> _loadAiSettings() async {
    final db = await DatabaseService.initialize();
    final ai = await db.getAiSettings();
    if (!mounted) return;
    setState(() {
      _aiSettings = ai;
      _aiApiKeyCtrl.text = ai.apiKey;
    });
  }

  @override
  void dispose() {
    _aiApiKeyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.auto_awesome_rounded,
                      color: Colors.white, size: 32),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr(
                            'Smart POS AI Business Advisor & Intelligence',
                            settings: widget.settings),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Bring Your Own (BYO) API Key: Connect Google Gemini (100% Free) or OpenAI GPT-4o to analyze financial turnover, predict inventory reorders, and guide staff in Roman Urdu.',
                            settings: widget.settings),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13, height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                          PosLocalization.tr('AI Engine Configuration',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      Row(
                        children: [
                          Text(
                              PosLocalization.tr('Enable AI Integration:',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(width: 8),
                          Switch(
                            value: _aiSettings.isEnabled,
                            activeThumbColor: const Color(0xFF7C3AED),
                            onChanged: (v) {
                              setState(() {
                                _aiSettings =
                                    _aiSettings.copyWith(isEnabled: v);
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                      PosLocalization.tr('Select AI Model Provider:',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _aiSettings = _aiSettings.copyWith(
                                provider: 'gemini',
                                modelName: 'gemini-1.5-flash',
                              );
                            });
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: _aiSettings.provider == 'gemini'
                                  ? const Color(0xFFEEF2FF)
                                  : (isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _aiSettings.provider == 'gemini'
                                    ? const Color(0xFF4F46E5)
                                    : const Color(0xFFCBD5E1),
                                width: _aiSettings.provider == 'gemini' ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.bolt_rounded,
                                    color: Color(0xFF4F46E5), size: 22),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Google Gemini 1.5 Flash',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14)),
                                    Text(
                                        PosLocalization.tr(
                                            '100% Free • Recommended • Fast',
                                            settings: widget.settings),
                                        style: const TextStyle(
                                            fontSize: 11, color: Colors.grey)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _aiSettings = _aiSettings.copyWith(
                                provider: 'openai',
                                modelName: 'gpt-4o-mini',
                              );
                            });
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: _aiSettings.provider == 'openai'
                                  ? const Color(0xFFECFDF5)
                                  : (isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _aiSettings.provider == 'openai'
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFCBD5E1),
                                width: _aiSettings.provider == 'openai' ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.auto_awesome,
                                    color: Color(0xFF059669), size: 22),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('OpenAI GPT-4o Mini',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14)),
                                    Text(
                                        PosLocalization.tr(
                                            'High Intelligence • Paid Key',
                                            settings: widget.settings),
                                        style: const TextStyle(
                                            fontSize: 11, color: Colors.grey)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _aiApiKeyCtrl,
                    obscureText: _obscureAiKey,
                    onChanged: (val) {
                      _aiSettings = _aiSettings.copyWith(apiKey: val.trim());
                    },
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr(
                        _aiSettings.provider == 'gemini'
                            ? 'Google Gemini API Key *'
                            : 'OpenAI Secret API Key *',
                        settings: widget.settings,
                      ),
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.key_rounded),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureAiKey
                            ? Icons.visibility_off
                            : Icons.visibility),
                        onPressed: () =>
                            setState(() => _obscureAiKey = !_obscureAiKey),
                      ),
                      helperText: PosLocalization.tr(
                        _aiSettings.provider == 'gemini'
                            ? 'Get your free key in 30 seconds from: https://aistudio.google.com/app/apikey'
                            : 'From your OpenAI account platform: https://platform.openai.com/api-keys',
                        settings: widget.settings,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: SmartMenuDropdown<String>(
                          value: _aiSettings.preferredLanguage,
                          items: const ['roman_urdu', 'urdu', 'english'],
                          decoration: InputDecoration(
                              labelText: PosLocalization.tr(
                                  'AI Advisory Language',
                                  settings: widget.settings),
                              border: const OutlineInputBorder()),
                          labelBuilder: (val) => PosLocalization.tr(
                            switch (val) {
                              'urdu' => 'Urdu (Script)',
                              'english' =>
                                'English (Executive Business Standard)',
                              _ => 'Roman Urdu (Urdu/English - Recommended)',
                            },
                            settings: widget.settings,
                          ),
                          onChanged: (v) => setState(() => _aiSettings =
                              _aiSettings.copyWith(preferredLanguage: v)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 14),
                        ),
                        icon: const Icon(Icons.save_rounded, size: 18),
                        label: Text(
                            PosLocalization.tr('Save AI Credentials',
                                settings: widget.settings),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          final messenger = AppToast.of(context);
                          final key = _aiApiKeyCtrl.text.trim();
                          final updated = _aiSettings.copyWith(apiKey: key);
                          final db = await DatabaseService.initialize();
                          await db.saveAiSettings(updated);
                          if (!mounted) return;
                          setState(() => _aiSettings = updated);
                          messenger.showSnackBar(
                            SnackBar(
                                content: Text(PosLocalization.tr(
                                    'AI Assistant settings saved successfully!',
                                    settings: widget.settings)),
                                backgroundColor: const Color(0xFF10B981)),
                          );
                        },
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 14),
                        ),
                        icon: const Icon(Icons.network_check_rounded, size: 18),
                        label: Text(PosLocalization.tr(
                            _isTestingAi
                                ? 'Connecting to AI...'
                                : 'Test AI Connection',
                            settings: widget.settings)),
                        onPressed: _isTestingAi
                            ? null
                            : () async {
                                final messenger = AppToast.of(context);
                                final key = _aiApiKeyCtrl.text.trim();
                                if (key.isEmpty) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                        content: Text(PosLocalization.tr(
                                            'Please enter an API key first!',
                                            settings: widget.settings)),
                                        backgroundColor: Colors.orange),
                                  );
                                  return;
                                }

                                setState(() {
                                  _isTestingAi = true;
                                });
                                try {
                                  final testSettings = _aiSettings.copyWith(
                                    apiKey: key,
                                    isEnabled: true,
                                  );
                                  final response =
                                      await AiAssistantService.generate(
                                    prompt:
                                        'Hello! Please confirm in one short sentence that you are connected and ready to assist Smart POS.',
                                    settingsOverride: testSettings,
                                  );

                                  if (context.mounted) {
                                    showDialog(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text(
                                            'AI Connection Test Result'),
                                        content: Text(response),
                                        actions: [
                                          ElevatedButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx),
                                              child: const Text('Done')),
                                        ],
                                      ),
                                    );
                                  }
                                } finally {
                                  if (mounted) {
                                    setState(() => _isTestingAi = false);
                                  }
                                }
                              },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.help_outline_rounded,
                        color: Color(0xFF4F46E5), size: 20),
                    const SizedBox(width: 8),
                    Text(
                        PosLocalization.tr(
                            'How to get a 100% FREE Google Gemini API Key:',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                    PosLocalization.tr(
                        '1. Go to Google AI Studio: https://aistudio.google.com/app/apikey in your browser.',
                        settings: widget.settings),
                    style: const TextStyle(fontSize: 12)),
                Text(
                    PosLocalization.tr(
                        '2. Sign in with any standard Gmail / Google account.',
                        settings: widget.settings),
                    style: const TextStyle(fontSize: 12)),
                Text(
                    PosLocalization.tr(
                        '3. Click the blue button: "Create API key".',
                        settings: widget.settings),
                    style: const TextStyle(fontSize: 12)),
                Text(
                    PosLocalization.tr(
                        '4. Copy your key, paste it into the box above, and click "Save AI Credentials".',
                        settings: widget.settings),
                    style: const TextStyle(fontSize: 12)),
                Text(
                    PosLocalization.tr(
                        '5. You will get 15 free AI requests every minute with zero billing required!',
                        settings: widget.settings),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF059669))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
