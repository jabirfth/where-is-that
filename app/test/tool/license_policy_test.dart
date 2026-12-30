import 'package:flutter_test/flutter_test.dart';

import '../../tool/license_policy.dart';

const _mit = '''
MIT License

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software, to deal in the Software without restriction''';

const _bsd = '''
Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:''';

void main() {
  test('accepts the allowed licences', () {
    expect(judgeLicense(_mit).allowed, isTrue);
    expect(judgeLicense(_mit).name, 'MIT');
    expect(judgeLicense(_bsd).name, 'BSD');
    expect(
      judgeLicense('Apache License\n   Version 2.0, January 2004').name,
      'Apache-2.0',
    );
    expect(
      judgeLicense(
        'Permission to use, copy, modify, and/or distribute this software '
        'for any purpose with or without fee is hereby granted',
      ).name,
      'ISC',
    );
    expect(
      judgeLicense(
        "This software is provided 'as-is', without any express or implied "
        'warranty. Permission is granted to anyone to use this software '
        'for any purpose',
      ).name,
      'Zlib',
    );
  });

  test('accepts the MPL 2.0 despite its Secondary License definition', () {
    const mpl = '''
Mozilla Public License Version 2.0
==================================

1.12. "Secondary License"
    means either the GNU General Public License, Version 2.0, the GNU
    Lesser General Public License, Version 2.1, the GNU Affero General
    Public License, Version 3.0, or any later versions of those
    licenses.''';
    expect(judgeLicense(mpl).name, 'MPL-2.0');
    expect(judgeLicense(mpl).allowed, isTrue);
    expect(
      judgeLicense('$mpl\n\nGNU General Public License v2').allowed,
      isFalse,
    );
  });

  test('recognises a licence whatever its line breaks', () {
    expect(judgeLicense(_mit.replaceAll(' ', '\r\n  ')).allowed, isTrue);
  });

  test('refuses the GPL family', () {
    for (final name in [
      'GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007',
      'GNU AFFERO GENERAL PUBLIC LICENSE\nVersion 3',
      'GNU LESSER GENERAL PUBLIC LICENSE\nVersion 2.1',
    ]) {
      expect(judgeLicense(name).allowed, isFalse, reason: name);
    }
  });

  test('refuses a file that combines an allowed licence with the GPL', () {
    final verdict = judgeLicense('$_mit\n\nGNU General Public License v2');
    expect(verdict.allowed, isFalse);
  });

  test('refuses an unknown, empty or missing licence', () {
    expect(judgeLicense('All rights reserved.').allowed, isFalse);
    expect(judgeLicense('').allowed, isFalse);
    expect(judgeLicense(null).allowed, isFalse);
  });
}
