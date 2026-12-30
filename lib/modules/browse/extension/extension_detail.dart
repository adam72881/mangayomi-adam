import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/browse/widgets/source_code_error_banner.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/services/sensitive_preferences.dart';
import 'package:mangayomi/services/source_preference_visibility.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/extension/extension_log_screen.dart';
import 'package:mangayomi/modules/browse/extension/providers/extension_preferences_providers.dart';
import 'package:mangayomi/modules/browse/extension/widgets/source_preference_widget.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_list_tile.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/modules/browse/widgets/extension_server_warning_banner.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';
import 'package:mangayomi/services/get_source_preference.dart';
import 'package:mangayomi/modules/more/settings/browse/providers/browse_state_provider.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/modules/browse/extension/user_verification_prompt.dart';
import 'package:mangayomi/services/user_verification.dart';
import 'package:mangayomi/services/source_login_store.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/services/external_browser.dart';
import 'package:share_plus/share_plus.dart';

class ExtensionDetail extends ConsumerStatefulWidget {
  final Source source;
  const ExtensionDetail({super.key, required this.source});

  @override
  ConsumerState<ExtensionDetail> createState() => _ExtensionDetailState();
}

class _ExtensionDetailState extends ConsumerState<ExtensionDetail> {
  late Source source = sourceRepository.getById(widget.source.id!)!;
  late List<SourcePreference>? sourcePreference = () {
    try {
      if (source.sourceCodeLanguage == SourceCodeLanguage.mihon &&
          source.preferenceList != null) {
        return (jsonDecode(source.preferenceList!) as List)
            .map((e) => SourcePreference.fromJson(e))
            .toList();
      }
      return getSourcePreference(source: source)
          .map((e) => getSourcePreferenceEntry(e.key!, source.id!))
          .toList();
    } catch (e) {
      return null;
    }
  }();
  bool _supportsLogin = false;
  bool _loggedIn = false;
  bool _authBusy = false;

  List<SourcePreference>? _storedPreferences() {
    try {
      if (source.sourceCodeLanguage == SourceCodeLanguage.mihon &&
          source.preferenceList != null) {
        return (jsonDecode(source.preferenceList!) as List)
            .map((e) => SourcePreference.fromJson(e))
            .toList();
      }
      return getSourcePreference(source: source)
          .map((e) => getSourcePreferenceEntry(e.key!, source.id!))
          .toList();
    } catch (_) {
      return sourcePreference;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadLoginState();
  }

  Future<void> _loadLoginState() async {
    final supports = await sourceSupportsLogin(source);
    final session = source.id == null
        ? null
        : await sourceLoginStore.readSession(source.id!);
    if (!mounted) return;
    setState(() {
      _supportsLogin = supports;
      _loggedIn = session != null;
    });
  }

  Future<void> _login() async {
    if (_authBusy) return;
    _authBusy = true;
    final target = source;
    try {
      final browser = browserLoginUrl(target) != null;
      final Map<String, String> values;
      if (browser) {
        values = const {};
      } else {
        final fields = await sourceLoginFields(target);
        if (!mounted) return;
        final entered = await showDialog<Map<String, String>>(
          context: context,
          builder: (context) => _LoginDialog(fields: fields),
        );
        if (entered == null || !mounted) return;
        values = entered;
      }
      await afterUserVerification<void>(
        initial: () => loginSource(target, values),
        prompt: (error) async {
          if (!mounted) return false;
          return promptUserVerification(
            target,
            error,
            fromLoginButton: browser,
          );
        },
        retry: () => loginSource(target, values),
      );
      if (!mounted) return;
      setState(() => _loggedIn = true);
      botToast('Accesso effettuato');
    } catch (error) {
      if (mounted) {
        botToast(describeSourceError(error, sourceName: target.name).reason);
      }
    } finally {
      _authBusy = false;
    }
  }

  Future<void> _logout() async {
    if (_authBusy) return;
    _authBusy = true;
    try {
      await logoutSource(source);
      if (mounted) setState(() => _loggedIn = false);
    } catch (_) {
      if (mounted) botToast('Disconnessione non completata. Riprova.');
    } finally {
      _authBusy = false;
    }
  }

  Future<void> _importSettings() async {
    final pasted = await showShioriPrompt(
      context,
      title: 'Importa impostazioni',
      message: 'Incolla le impostazioni esportate.',
      confirmLabel: 'Importa',
      allowEmpty: false,
      maxLines: 8,
    );
    if (pasted == null || !mounted) return;
    final confirmed = await showShioriConfirm(
      context,
      title: 'Sovrascrivere le impostazioni?',
      message:
          'Le impostazioni attuali di questa estensione verranno sostituite.',
      confirmLabel: 'Sovrascrivi',
    );
    if (!confirmed || !mounted) return;
    try {
      final decoded = jsonDecode(pasted);
      if (decoded is! List) throw const FormatException('formato');
      final imported = [
        for (final item in decoded)
          if (item is Map)
            SourcePreference.fromJson(Map<String, dynamic>.from(item))
              ..sourceId = source.id,
      ];
      for (final preference in imported) {
        if (!importMayWritePreference(preference)) continue;
        await setPreferenceSetting(preference, source);
      }
      if (!mounted) return;
      setState(() => sourcePreference = _storedPreferences());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Importazione non riuscita')),
      );
    }
  }

  Future<void> _launchInBrowser(Uri url) async {
    if (!await ExternalBrowser.open(url.toString())) {
      throw 'Could not launch $url';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nLocalizations(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.extension_detail),
        leading: BackButton(onPressed: () => Navigator.pop(context, source)),
        actions: [
          if (source.repo?.website != null)
            IconButton(
              tooltip: context.l10n.open_in_browser,
              onPressed: () {
                _launchInBrowser(Uri.parse(source.repo!.website!));
              },
              icon: Icon(Symbols.open_in_new_rounded),
            ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            if (source.sourceCodeLanguage == SourceCodeLanguage.mihon)
              const ExtensionServerWarningBanner(),
            _Header(source: source),
            // In developer mode, what failed in the source's code.
            SourceCodeErrorBanner(source: source),
            ShioriSettingsGroup(
              children: [
                if (ref.watch(developerModeStateProvider))
                  ShioriSettingRow(
                    icon: Symbols.code_rounded,
                    title: l10n.edit_code,
                    trailing: const Icon(Symbols.chevron_forward_rounded),
                    onTap: () async {
                      final res = await context.push(
                        '/codeEditor',
                        extra: source.id,
                      );
                      if (res != null && mounted) {
                        setState(() {
                          source = res as Source;
                          sourcePreference = getSourcePreference(source: source)
                              .map(
                                (e) => getSourcePreferenceEntry(
                                  e.key!,
                                  source.id!,
                                ),
                              )
                              .toList();
                        });
                      }
                    },
                  ),
                if ((source.isLocal ?? false) &&
                    ref.watch(developerModeStateProvider))
                  ShioriSettingRow(
                    icon: Symbols.edit_rounded,
                    title: l10n.edit_metadata,
                    trailing: const Icon(Symbols.chevron_forward_rounded),
                    onTap: () async {
                      final res = await context.push(
                        '/createExtension',
                        extra: source,
                      );
                      if (res != null && mounted) {
                        setState(() => source = res as Source);
                      }
                    },
                  ),
                ShioriSettingRow(
                  icon: Symbols.receipt_long_rounded,
                  title: 'Registro estensione',
                  trailing: const Icon(Symbols.chevron_forward_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ExtensionLogScreen(sourceName: source.name ?? ''),
                      ),
                    );
                  },
                ),
                if (_supportsLogin)
                  ShioriSettingRow(
                    icon: Symbols.login_rounded,
                    title: _loggedIn ? 'Accedi di nuovo' : 'Accedi',
                    onTap: _login,
                  ),
                if (_supportsLogin && _loggedIn)
                  ShioriSettingRow(
                    icon: Symbols.logout_rounded,
                    title: 'Esci',
                    onTap: _logout,
                  ),
                ShioriSettingRow(
                  icon: Symbols.cookie_rounded,
                  title: l10n.delete_all_cookies,
                  onTap: () async {
                    if (browserLoginUrl(source) != null) {
                      await _logout();
                      return;
                    }
                    await MClient.deleteAllCookies(source.baseUrl ?? "");
                    if (mounted) botToast(l10n.cookies_deleted);
                  },
                ),
                ShioriSettingRow(
                  icon: Symbols.delete_rounded,
                  title: l10n.uninstall,
                  destructive: true,
                  onTap: () async {
                    final confirmed = await showShioriConfirm(
                      context,
                      title: widget.source.name!,
                      message: l10n.uninstall_extension(widget.source.name!),
                      confirmLabel: l10n.uninstall,
                      destructive: true,
                    );
                    if (!confirmed || !context.mounted) return;
                    sourceRepository.uninstall(source);
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            if (sourcePreference?.isNotEmpty ?? false)
              ShioriSettingsGroup(
                title: l10n.extension_settings,
                children: [
                  SourcePreferenceWidget(
                    sourcePreference: sourcePreference!,
                    source: source,
                  ),
                  ShioriSettingRow(
                    icon: Symbols.download_rounded,
                    title: 'Importa impostazioni',
                    onTap: _importSettings,
                  ),
                  ShioriSettingRow(
                    icon: Symbols.upload_rounded,
                    title: 'Esporta impostazioni',
                    onTap: () async {
                      final declared = getSourcePreference(source: source);
                      final stored = [
                        for (final pref in declared)
                          if (pref.key != null)
                            getSourcePreferenceEntry(pref.key!, source.id!),
                      ];
                      final payload = jsonEncode(
                        exportablePreferences(
                          declared.isEmpty
                              ? sourcePreference!
                              : preferencesForExport(declared, stored),
                        ),
                      );
                      await SharePlus.instance.share(
                        ShareParams(text: payload, subject: source.name),
                      );
                    },
                  ),
                  ShioriSettingRow(
                    icon: Symbols.refresh_rounded,
                    title: 'Aggiorna preferenze',
                    onTap: () async {
                      final service = getCachedExtensionService(source, '');
                      final fresh = service is JsExtensionService
                          ? service.refreshPreferences()
                          : getSourcePreference(source: source);
                      final stored = [
                        for (final pref in fresh)
                          getSourcePreferenceEntry(pref.key!, source.id!),
                      ];
                      final merged = mergePreferenceValues(fresh, stored);
                      for (final pref in merged) {
                        await setPreferenceSetting(pref, source);
                      }
                      if (!mounted) return;
                      setState(() => sourcePreference = merged);
                    },
                  ),
                ],
              ),
            SizedBox(height: pageBottomInsets(context).bottom),
          ],
        ),
      ),
    );
  }
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.fields});

  final List<SourceLoginField> fields;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  late final Map<String, TextEditingController> _controllers = {
    for (final field in widget.fields) field.key: TextEditingController(),
  };

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Accedi'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final field in widget.fields)
              TextField(
                controller: _controllers[field.key],
                obscureText: field.type == 'password',
                keyboardType: field.type == 'email'
                    ? TextInputType.emailAddress
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText: field.optional
                      ? '${field.label} (facoltativo)'
                      : field.label,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
        TextButton(
          onPressed: () {
            final values = <String, String>{};
            for (final field in widget.fields) {
              final value = loginFieldValue(
                field,
                _controllers[field.key]!.text,
              );
              if (value.isEmpty && !field.optional) return;
              if (value.isNotEmpty) values[field.key] = value;
            }
            Navigator.pop(context, values);
          },
          child: const Text('Accedi'),
        ),
      ],
    );
  }
}

/// Who the extension is: its icon, its name, its version and language on
/// one line, as in the lists, and the NSFW badge when it carries one.
class _Header extends StatelessWidget {
  const _Header({required this.source});

  final Source source;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final l10n = context.l10n;
    final meta = [
      if (source.version?.isNotEmpty ?? false)
        '${l10n.version} ${source.version}',
      if (source.lang?.isNotEmpty ?? false)
        languageName(context, source.lang!.toLowerCase()),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        ShioriSpace.s16,
        ShioriSpace.s16,
        ShioriSpace.s8,
      ),
      child: Row(
        spacing: ShioriSpace.s16,
        children: [
          SourceIcon(iconUrl: source.iconUrl, size: tokens.scaled(72)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: ShioriSpace.s4,
              children: [
                Text(
                  source.name ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.text.seriesTitle.copyWith(
                    color: tokens.color.fg,
                  ),
                ),
                if (meta.isNotEmpty) Text(meta, style: tokens.caption),
                if (source.isNsfw ?? false)
                  EntryBadgeChip(label: 'NSFW (18+)', tone: tokens.color.error),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
