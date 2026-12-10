import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../auth/repositories/session_repository.dart';
import '../data/repositories/user_views_repository.dart';
import '../preference/preference_constants.dart';
import '../preference/user_preferences.dart';
import '../ui/navigation/destinations.dart';
import '../util/focus/dpad_keys.dart';
import 'gwyn_build_info.dart';
import 'gwyn_catalog_rules.dart';

/// A1: Locked Gwyn Settings panel (Profile Switcher + Playback / Home Rows /
/// Appearance / Server / About). Stock Moonfin categories are unreachable.
class GwynSettingsScreen extends StatefulWidget {
  const GwynSettingsScreen({super.key});

  @override
  State<GwynSettingsScreen> createState() => _GwynSettingsScreenState();
}

class _GwynSettingsScreenState extends State<GwynSettingsScreen> {
  static const _bg = Color(0xFF0B1112);
  static const _panel = Color(0xFF131D1F);
  static const _green = Color(0xFF34F5A5);

  final _prefs = GetIt.instance<UserPreferences>();
  int _sectionIndex = 0;
  String _versionText = gwynResolveDisplayVersion();
  bool _isKatie = false;

  static const _sections = <String>[
    'Playback',
    'Home Rows',
    'Appearance',
    'Server',
    'About',
  ];

  static const _sectionIcons = <IconData>[
    Icons.play_arrow_rounded,
    Icons.view_list_rounded,
    Icons.palette_outlined,
    Icons.dns_outlined,
    Icons.info_outline,
  ];

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (!mounted) return;
      setState(() {
        _versionText = gwynResolveDisplayVersion(version: info.version, buildNumber: info.buildNumber);
      });
    }).catchError((_) {});
    if (GetIt.instance.isRegistered<UserViewsRepository>()) {
      GetIt.instance<UserViewsRepository>().getUserViews().then((views) {
        if (!mounted) return;
        final isKatie = views.any((v) {
          final n = v.name.toLowerCase();
          return n.contains('awen') || n.contains('britannia') || n.contains('documentar');
        });
        setState(() => _isKatie = isKatie);
      }).catchError((_) {});
    }
  }

  String _activeProfileName() => _isKatie ? 'Katie' : 'Chris';

  bool _isKatieProfile() => _isKatie;

  Future<void> _switchProfile() async {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    if (mounted) {
      final sid = GetIt.instance.isRegistered<SessionRepository>()
          ? GetIt.instance<SessionRepository>().activeServerId
          : null;
      if (sid != null && sid.isNotEmpty) {
        context.go('${Destinations.server}?serverId=$sid');
      } else {
        context.go(Destinations.serverSelect);
      }
    }
  }

  ButtonStyle _gwynButtonStyle() {
    return OutlinedButton.styleFrom(
      foregroundColor: _green,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ).copyWith(
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return const BorderSide(color: Colors.white, width: 2.5);
        }
        return const BorderSide(color: _green, width: 1.2);
      }),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return _green.withValues(alpha: 0.28);
        }
        return Colors.transparent;
      }),
    );
  }

  Widget _buildTabPill(int i) {
    final selected = _sectionIndex == i;
    return FocusTraversalOrder(
      order: NumericFocusOrder(10.0 + i),
      child: _GwynFocusablePill(
        key: ValueKey('gwyn_settings_tab_${_sections[i]}'),
        autofocus: i == 0,
        selected: selected,
        icon: _sectionIcons[i],
        label: _sections[i],
        onPressed: () => setState(() => _sectionIndex = i),
      ),
    );
  }

  void _closeSettings() {
    Navigator.of(context, rootNavigator: true).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final profileName = _activeProfileName();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _closeSettings,
        const SingleActivator(LogicalKeyboardKey.goBack): _closeSettings,
      },
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(40, 22, 40, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header + Profile Switcher
                  Row(
                    children: [
                      const Flexible(
                        child: Text(
                          'Gwyn Settings',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: _panel,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _green, width: 1.5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.person_rounded, color: _green, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              profileName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(1.0),
                        child: OutlinedButton.icon(
                          key: const ValueKey('gwyn_settings_switch_profile'),
                          onPressed: _switchProfile,
                          icon: const Icon(Icons.swap_horiz_rounded, color: _green, size: 18),
                          label: const Text('Switch Profile', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          style: _gwynButtonStyle(),
                        ),
                      ),
                      const Spacer(),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(2.0),
                        child: IconButton(
                          key: const ValueKey('gwyn_settings_close'),
                          onPressed: _closeSettings,
                          icon: const Icon(Icons.close_rounded, color: Colors.white),
                          style: IconButton.styleFrom(
                            backgroundColor: _panel,
                          ).copyWith(
                            side: WidgetStateProperty.resolveWith((states) {
                              if (states.contains(WidgetState.focused)) {
                                return const BorderSide(color: _green, width: 2.5);
                              }
                              return const BorderSide(color: Colors.white24);
                            }),
                            backgroundColor: WidgetStateProperty.resolveWith((states) {
                              if (states.contains(WidgetState.focused)) {
                                return _green.withValues(alpha: 0.28);
                              }
                              return _panel;
                            }),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Section tabs (single horizontal row so arrowRight/arrowLeft walks all 5)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < _sections.length; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          _buildTabPill(i),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Section body
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: _panel,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: SingleChildScrollView(
                        child: _buildSectionBody(profileName),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rowTile(String label, String value, {Widget? trailing, double order = 30.0}) {
    final rowContent = Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (trailing != null)
            trailing
          else
            Text(
              value,
              style: const TextStyle(
                color: _green,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
    if (trailing != null) {
      return FocusTraversalOrder(
        order: NumericFocusOrder(order),
        child: rowContent,
      );
    }
    // Read-only info tiles remain focusable on TV so every tab's body is reachable.
    return FocusTraversalOrder(
      order: NumericFocusOrder(order),
      child: Focus(
        child: Builder(
          builder: (ctx) {
            final focused = Focus.of(ctx).hasFocus;
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: focused ? _green.withValues(alpha: 0.14) : _bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused ? _green : Colors.white10,
                  width: focused ? 2.0 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    value,
                    style: const TextStyle(
                      color: _green,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSectionBody(String profileName) {
    switch (_sectionIndex) {
      case 0: // Playback
        final subMode = _prefs.get(UserPreferences.subtitleMode);
        final subLang = _prefs.get(UserPreferences.defaultSubtitleLanguage);
        final subSize = _prefs.get(UserPreferences.subtitlesTextSize);
        final hwDec = _prefs.get(UserPreferences.hardwareDecoding);
        final langLabel = subLang.isEmpty ? 'AUTO' : subLang.toUpperCase();
        final sizeLabel = switch (subSize.round()) {
          <= 16 => 'SMALL (16)',
          <= 20 => 'MEDIUM (20)',
          <= 26 => 'LARGE (26)',
          _ => 'XL (32)',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _rowTile(
              'Subtitle Mode',
              subMode.name,
              trailing: OutlinedButton.icon(
                key: const ValueKey('gwyn_settings_subtitle_mode'),
                onPressed: () {
                  final vals = SubtitleMode.values;
                  final next = vals[(vals.indexOf(subMode) + 1) % vals.length];
                  _prefs.set(UserPreferences.subtitleMode, next);
                  setState(() {});
                },
                icon: const Icon(Icons.subtitles_rounded, color: _green, size: 18),
                label: Text(subMode.name.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                style: _gwynButtonStyle(),
              ),
            ),
            _rowTile(
              'Preferred Subtitle Language',
              langLabel,
              trailing: OutlinedButton.icon(
                key: const ValueKey('gwyn_settings_subtitle_lang'),
                onPressed: () {
                  final next = subLang == 'eng' ? '' : 'eng';
                  _prefs.set(UserPreferences.defaultSubtitleLanguage, next);
                  setState(() {});
                },
                icon: const Icon(Icons.translate_rounded, color: _green, size: 18),
                label: Text(langLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                style: _gwynButtonStyle(),
              ),
            ),
            _rowTile(
              'Subtitle Size',
              sizeLabel,
              trailing: OutlinedButton.icon(
                key: const ValueKey('gwyn_settings_subtitle_size'),
                onPressed: () {
                  const sizes = [16.0, 20.0, 26.0, 32.0];
                  final idx = sizes.indexWhere((s) => (s - subSize).abs() < 1.0);
                  final next = sizes[(idx + 1) % sizes.length];
                  _prefs.set(UserPreferences.subtitlesTextSize, next);
                  setState(() {});
                },
                icon: const Icon(Icons.text_fields_rounded, color: _green, size: 18),
                label: Text(sizeLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                style: _gwynButtonStyle(),
              ),
            ),
            _rowTile(
              'Hardware Decoding',
              hwDec ? 'Enabled' : 'Disabled',
              trailing: Switch(
                value: hwDec,
                activeThumbColor: _green,
                onChanged: (v) {
                  _prefs.set(UserPreferences.hardwareDecoding, v);
                  setState(() {});
                },
              ),
            ),
            _rowTile('Detail Layout', 'Gwyn Modern (Locked)'),
          ],
        );
      case 1: // Home Rows
        final specs = gwynHomeRowSpecsForProfile(isKatie: _isKatieProfile());
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _rowTile('Spotlight Media Bar', 'Off (Locked)'),
            _rowTile('Merge Continue Watching & Next Up', 'Off (Locked)'),
            _rowTile('Profile Row Lock ($profileName)', 'Continue Watching + ${specs.length} rows'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in specs)
                  Chip(
                    label: Text(s.title, style: const TextStyle(color: Colors.white, fontSize: 12)),
                    backgroundColor: _bg,
                    side: const BorderSide(color: Color(0x6634F5A5)),
                  ),
              ],
            ),
          ],
        );
      case 2: // Appearance
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _rowTile('Theme', 'Gwyn Dark (#0B1112, Locked)'),
            _rowTile('Focus Accent', '#34F5A5 (Locked)'),
            _rowTile('Top Navigation Bar', 'Top · Always Expanded (Locked)'),
            _rowTile('Folder View', 'Off (Locked)'),
          ],
        );
      case 3: // Server
        final savedHost = _prefs.get(UserPreferences.gwynServerAddressOverride);
        final displayHost = savedHost.trim().isNotEmpty
            ? (Uri.tryParse(savedHost.trim())?.host ?? 'lugh.tail1e7b54.ts.net')
            : (Uri.tryParse(gwynServerPrefillUrl)?.host ?? 'lugh.tail1e7b54.ts.net');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _rowTile('Active Server Host', displayHost),
            _rowTile('Default Prefill', gwynServerPrefillUrl),
            _rowTile('Connection', 'Active'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('gwyn_settings_switch_server'),
              onPressed: _switchProfile,
              icon: const Icon(Icons.dns_rounded, color: _green, size: 18),
              label: const Text('Switch / Reconnect Server', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              style: _gwynButtonStyle(),
            ),
          ],
        );
      default: // About
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _rowTile('Application', 'Gwyn'),
            _rowTile('Bundle Identifier', 'com.annwn.gwyn'),
            _rowTile('Version', _versionText),
            _rowTile('Source Code', 'https://github.com/cfoster-dev/moonfin-core'),
            _rowTile('Profile', profileName),
          ],
        );
    }
  }
}

class _GwynFocusablePill extends StatefulWidget {
  final bool autofocus;
  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const _GwynFocusablePill({
    super.key,
    required this.autofocus,
    required this.selected,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  State<_GwynFocusablePill> createState() => _GwynFocusablePillState();
}

class _GwynFocusablePillState extends State<_GwynFocusablePill> {
  static const _panel = Color(0xFF131D1F);
  static const _green = Color(0xFF34F5A5);

  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? _green
        : (_focused ? _green.withValues(alpha: 0.25) : _panel);
    final fg = widget.selected ? Colors.black : Colors.white;
    final iconColor = widget.selected ? Colors.black : _green;
    final border = _focused
        ? Border.all(color: Colors.white, width: 2.5)
        : Border.all(color: widget.selected ? _green : Colors.white24, width: 1.2);

    return FocusableActionDetector(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed();
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(24),
            border: border,
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: _green.withValues(alpha: 0.45),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 18, color: iconColor),
              const SizedBox(width: 8),
              Text(
                widget.label,
                style: TextStyle(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
