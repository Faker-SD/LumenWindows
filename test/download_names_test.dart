import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/downloads/download_names.dart';

void main() {
  String path(List<String> parts) => parts.join(Platform.pathSeparator);

  test('a movie goes in Movies, in a folder named with its year', () {
    expect(downloadStem('D', type: 'movie', name: 'Primetime', year: '2025'), path(['D', 'Movies', 'Primetime (2025)', 'Primetime (2025)']));
    expect(downloadStem('D', type: 'movie', name: 'Primetime', year: '2025-'), path(['D', 'Movies', 'Primetime (2025)', 'Primetime (2025)']));
    expect(downloadStem('D', type: 'movie', name: 'Nameless'), path(['D', 'Movies', 'Nameless', 'Nameless']));
  });

  test('an episode goes in Series, by show and season, named the way Plex reads it', () {
    expect(
      downloadStem('D', type: 'series', name: 'Rick and Morty', year: '2013-', season: 2, episode: 6, episodeName: 'The Ricks Must Be Crazy'),
      path(['D', 'Series', 'Rick and Morty (2013)', 'Season 02', 'Rick and Morty - S02E06 - The Ricks Must Be Crazy']),
    );
    expect(downloadStem('D', type: 'series', name: 'Show', season: 1, episode: 12), path(['D', 'Series', 'Show', 'Season 01', 'Show - S01E12']));
    expect(downloadStem('D', type: 'series', name: 'Show', season: 0, episode: 1), path(['D', 'Series', 'Show', 'Specials', 'Show - S00E01']));
  });

  test('names Windows refuses are made safe, never empty', () {
    expect(safeFileName('Who? What: <Why>/|*'), 'Who What Why');
    expect(safeFileName('Trailing dots...'), 'Trailing dots');
    expect(safeFileName('CON'), 'CON _');
    expect(safeFileName('???'), 'Untitled');
    expect(safeFileName('a' * 300).length, 120);
  });

  test('the extension comes from the file name, mkv when it names none', () {
    expect(videoExtension('Show.S02E06.2160p.mkv'), '.mkv');
    expect(videoExtension('Film.1080p.MP4'), '.mp4');
    expect(videoExtension('Film 1080p WEB'), '.mkv');
    expect(videoExtension(null), '.mkv');
  });

  test('the folder starts in Videos, Vesper', () {
    expect(defaultDownloadRoot(), endsWith(path(['Videos', 'Vesper'])));
  });
}
