/// Build version derived from pubspec.yaml (verified by tests) for platforms
/// without native package_info_plus registration (tvOS).
const String gwynPubspecVersion = '3.1.1+30000186';

String gwynResolveDisplayVersion({String? version, String? buildNumber}) {
  final v = (version ?? '').trim();
  final b = (buildNumber ?? '').trim();
  if (v.isNotEmpty && b.isNotEmpty) return '$v+$b';
  if (v.isNotEmpty) return v;
  const env = String.fromEnvironment('GWYN_APP_VERSION');
  if (env.isNotEmpty) return env;
  return gwynPubspecVersion;
}
