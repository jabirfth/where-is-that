/// Checks the licence of every package resolved for this app.
///
/// Run from `app/` after `flutter pub get`:
///   dart run tool/check_licenses.dart
library;

import 'dart:convert';
import 'dart:io';

import 'license_policy.dart';

void main() {
  final configFile = File('.dart_tool/package_config.json').absolute;
  if (!configFile.existsSync()) {
    stderr.writeln('Run "flutter pub get" first.');
    exit(2);
  }
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  // Packages inside the Flutter SDK are covered by the licence of the SDK.
  final flutterRoot = Uri.parse('${config['flutterRoot']}/').path;

  var checked = 0;
  final refused = <String>[];
  for (final package in config['packages'] as List<dynamic>) {
    final {'name': String name, 'rootUri': String rootUri} =
        package as Map<String, dynamic>;
    final root = configFile.uri.resolve(
      rootUri.endsWith('/') ? rootUri : '$rootUri/',
    );
    if (root == Directory.current.uri) continue;
    if (root.path.startsWith(flutterRoot)) continue;

    final verdict = judgeLicense(_readLicense(Directory.fromUri(root)));
    checked++;
    stdout.writeln('${verdict.name.padRight(12)} $name');
    if (!verdict.allowed) refused.add('$name (${verdict.name})');
  }

  if (checked == 0) {
    stderr.writeln(
      'No package was checked: the package list is not as expected.',
    );
    exit(2);
  }
  if (refused.isNotEmpty) {
    stderr.writeln('\nLicence not allowed: ${refused.join(', ')}');
    exit(1);
  }
  stdout.writeln('\n$checked packages checked, all licences are allowed.');
}

String? _readLicense(Directory root) {
  for (final name in ['LICENSE', 'LICENSE.md', 'LICENSE.txt', 'COPYING']) {
    final file = File.fromUri(root.uri.resolve(name));
    if (file.existsSync()) {
      return utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    }
  }
  return null;
}
