/// Decides whether the licence of a package is allowed in this project.
///
/// The text must match a known permissive licence, or the Mozilla Public
/// License 2.0, and must not mention the GPL family. Anything that is not
/// recognised is refused.
library;

typedef LicenseVerdict = ({String name, bool allowed});

const _refused = {
  'AGPL': 'gnu affero general public license',
  'LGPL': 'gnu lesser general public license',
  'GPL': 'gnu general public license',
};

const _mpl = 'mozilla public license version 2.0';

const _allowed = {
  'MIT': 'permission is hereby granted, free of charge, to any person',
  'BSD': 'redistribution and use in source and binary forms',
  'Apache-2.0': 'apache license version 2.0',
  'ISC': 'permission to use, copy, modify, and/or distribute this software',
  'Zlib': 'permission is granted to anyone to use this software for any',
  'MPL-2.0': _mpl,
};

/// The MPL 2.0 names the GNU licences in its own definition of "Secondary
/// License" (section 1.12). That sentence is not a GPL licence, so it is
/// set aside before the GPL check; any other GNU mention still refuses.
const _mplSecondaryLicense =
    '"secondary license" means either the gnu general public license, '
    'version 2.0, the gnu lesser general public license, version 2.1, the '
    'gnu affero general public license, version 3.0, or any later versions '
    'of those licenses.';

LicenseVerdict judgeLicense(String? text) {
  if (text == null || text.trim().isEmpty) {
    return (name: 'missing', allowed: false);
  }
  var normalized = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.contains(_mpl)) {
    normalized = normalized.replaceFirst(_mplSecondaryLicense, '');
  }
  for (final MapEntry(key: name, value: phrase) in _refused.entries) {
    if (normalized.contains(phrase)) return (name: name, allowed: false);
  }
  for (final MapEntry(key: name, value: phrase) in _allowed.entries) {
    if (normalized.contains(phrase)) return (name: name, allowed: true);
  }
  return (name: 'unknown', allowed: false);
}
