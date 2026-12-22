import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/search_key.dart';

void main() {
  group('searchKey', () {
    test('turns text to lower case', () {
      expect(searchKey('Garage SHELF'), 'garage shelf');
    });

    test('removes accents from Latin letters', () {
      expect(searchKey('Décorations de Noël'), 'decorations de noel');
      expect(
        searchKey('àâäáãå çèéêë ìíîï ñ òóôöõø ùúûü ýÿ'),
        'aaaaaa ceeee iiii n oooooo uuuu yy',
      );
      expect(searchKey('ÀÉÎÕÜ'), 'aeiou');
      expect(searchKey('ąćęłńśźż čďěňřšťůž'), 'acelnszz cdenrstuz');
    });

    test('drops combining accents', () {
      expect(searchKey('De\u0301cor'), 'decor');
    });

    test('expands ligatures and sharp s', () {
      expect(searchKey('Œuf cœur'), 'oeuf coeur');
      expect(searchKey('Æther'), 'aether');
      expect(searchKey('Straße'), 'strasse');
    });

    test('turns punctuation into spaces', () {
      expect(searchKey('  Attic BOX-3 '), 'attic box 3');
      expect(searchKey("l'armoire (haut)"), 'l armoire haut');
      expect(searchKey('50% off_now'), '50 off now');
    });

    test('collapses and trims spaces', () {
      expect(searchKey('  a \t  b\n c  '), 'a b c');
    });

    test('gives an empty key for empty, blank or punctuation-only text', () {
      expect(searchKey(''), '');
      expect(searchKey('   '), '');
      expect(searchKey('--!?'), '');
    });

    test('keeps letters of other scripts and digits', () {
      expect(searchKey('Box 12 東京'), 'box 12 東京');
    });

    test('differs only by case, accents or spaces gives the same key', () {
      expect(searchKey(' attic BOX 3'), searchKey('Attic box 3 '));
      expect(searchKey('Décor'), searchKey('DECOR'));
    });
  });
}
