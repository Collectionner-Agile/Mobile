import 'dart:io';

import 'package:collectionner/core/media/artwork.dart';
import 'package:flutter_test/flutter_test.dart';

/// The picture on a category's tile has to show what the category holds, and no two of the
/// catalogue's categories may look the same.
void main() {
  const expected = {
    'LEGO y sets de construcción': 'records/star-destroyer-model',
    'Lego & Sets': 'records/star-destroyer-model',
    'Videojuegos': 'records/zelda-adventure-set',
    'Videojuegos Retro': 'records/zelda-adventure-set',
    'Consolas': 'games/retro-console',
    'Figuras': 'figures/space-explorer',
    'Cartas coleccionables': 'cards/original-fantasy-card',
    'TCG & Cartas': 'cards/original-fantasy-card',
    'Relojes': 'watches/mechanical-watch',
    'Relojería Vintage': 'watches/mechanical-watch',
    'Vinilos y discos': 'categories/vinyl-records',
    'Memorabilia': 'categories/stamp-album',
  };

  for (final entry in expected.entries) {
    test('${entry.key} shows its own picture', () {
      expect(
        categoryArtwork(entry.key),
        matches(
          '/${entry.value}'
          r'\.(webp|jpg)$',
        ),
      );
    });
  }

  test('the categories in the live catalogue all look different and their pictures are in the app', () {
    const live = [
      'Memorabilia',
      'Figuras',
      'Videojuegos',
      'Cartas coleccionables',
      'Relojes',
      'Vinilos y discos',
      'Consolas',
      'LEGO y sets de construcción',
    ];
    final pictures = live.map(categoryArtwork).toSet();

    expect(pictures, hasLength(live.length));
    for (final picture in pictures) {
      expect(File(picture.replaceFirst('/assets/', 'assets/images/')).existsSync(), isTrue, reason: picture);
    }
    expect(File('pubspec.yaml').readAsStringSync(), contains('- assets/images/collectibles/categories/'));
  });
}
