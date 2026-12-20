/// Decides whether the licence of a package is allowed in this project.
///
/// The text must match a known permissive licence and must not mention the
/// GPL family. Anything that is not recognised is refused.
library;

typedef LicenseVerdict = ({String name, bool allowed});

const _refused = {
  'AGPL': 'gnu affero general public license',
  'LGPL': 'gnu lesser general public license',
  'GPL': 'gnu general public license',
};

const _allowed = {
  'MIT': 'permission is hereby granted, free of charge, to any person',
  'BSD': 'redistribution and use in source and binary forms',
  'Apache-2.0': 'apache license version 2.0',
  'ISC': 'permission to use, copy, modify, and/or distribute this software',
  'Zlib': 'permission is granted to anyone to use this software for any',
};

LicenseVerdict judgeLicense(String? text) {
  if (text == null || text.trim().isEmpty) {
    return (name: 'missing', allowed: false);
  }
  final normalized = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  for (final MapEntry(key: name, value: phrase) in _refused.entries) {
    if (normalized.contains(phrase)) return (name: name, allowed: false);
  }
  for (final MapEntry(key: name, value: phrase) in _allowed.entries) {
    if (normalized.contains(phrase)) return (name: name, allowed: true);
  }
  return (name: 'unknown', allowed: false);
}
