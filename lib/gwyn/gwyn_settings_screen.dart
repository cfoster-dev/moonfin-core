import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:get_it/get_it.dart';
import '../auth/repositories/session_repository.dart';
import '../data/repositories/user_views_repository.dart';
import '../preference/preference_constants.dart';
import '../preference/user_preferences.dart';
import '../ui/navigation/destinations.dart';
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

  @override
  Widget build(BuildContext context) {
    final profileName = _activeProfileName();
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 22, 28, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header + Profile Switcher
              Row(
                children: [
                  const Text(
                    'Gwyn Settings',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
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
                  OutlinedButton.icon(
                    key: const ValueKey('gwyn_settings_switch_profile'),
                    onPressed: _switchProfile,
                    icon: const Icon(Icons.swap_horiz_rounded, color: _green, size: 18),
                    label: const Text('Switch Profile', style: TextStyle(color: _green)),
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: _green)),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Section tabs
              Wrap(
                spacing: 10,
                children: [
                  for (var i = 0; i < _sections.length; i++)
                    ChoiceChip(
                      key: ValueKey('gwyn_settings_tab_${_sections[i]}'),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _sectionIcons[i],
                            size: 18,
                            color: _sectionIndex == i ? Colors.black : _green,
                          ),
                          const SizedBox(width: 8),
                          Text(_sections[i]),
                        ],
                      ),
                      selected: _sectionIndex == i,
                      selectedColor: _green,
                      backgroundColor: _panel,
                      labelStyle: TextStyle(
                        color: _sectionIndex == i ? Colors.black : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) => setState(() => _sectionIndex = i),
                    ),
                ],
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
    );
  }

  Widget _rowTile(String label, String value, {Widget? trailing}) {
    return Container(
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
  }

  Widget _buildSectionBody(String profileName) {
    switch (_sectionIndex) {
      case 0: // Playback
        final subMode = _prefs.get(UserPreferences.subtitleMode);
        final hwDec = _prefs.get(UserPreferences.hardwareDecoding);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _rowTile(
              'Subtitle Mode',
              subMode.name,
              trailing: OutlinedButton(
                onPressed: () {
                  final vals = SubtitleMode.values;
                  final next = vals[(vals.indexOf(subMode) + 1) % vals.length];
                  _prefs.set(UserPreferences.subtitleMode, next);
                  setState(() {});
                },
                style: OutlinedButton.styleFrom(side: const BorderSide(color: _green)),
                child: Text(subMode.name.toUpperCase(), style: const TextStyle(color: _green)),
              ),
            ),
            _rowTile(
              'Preferred Subtitle Language',
              'English (eng)',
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
            _rowTile('Connection', 'Active (Quick Connect)'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _switchProfile,
              icon: const Icon(Icons.dns_rounded, color: _green, size: 18),
              label: const Text('Switch / Reconnect Server', style: TextStyle(color: _green)),
              style: OutlinedButton.styleFrom(side: const BorderSide(color: _green)),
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
            _rowTile('Profile', profileName),
          ],
        );
    }
  }
}
