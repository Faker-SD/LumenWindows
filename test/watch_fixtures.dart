// Hand-written addon replies for Movies & Shows tests and tool/fake_addon.dart.
// Every title is made up. Pure Dart, so the fake addon can import it.

const fakeManifest = {
  'id': 'test.vesper.meta',
  'version': '1.2.0',
  'name': 'Test Meta',
  'description': 'Made-up titles for tests.',
  'logo': 'https://logos.example.test/meta.png',
  'types': ['movie', 'series'],
  'idPrefixes': ['tt'],
  'resources': ['catalog', 'meta'],
  'catalogs': [
    {
      'type': 'movie',
      'id': 'top',
      'name': 'Popular',
      'extra': [
        {'name': 'search'},
        {'name': 'skip'},
        {'name': 'genre', 'options': ['Drama', 'Comedy']},
      ],
    },
    {
      'type': 'series',
      'id': 'top',
      'name': 'Popular',
      'extra': [
        {'name': 'search'},
        {'name': 'skip'},
      ],
    },
    {
      'type': 'movie',
      'id': 'year',
      'name': 'New',
      'extra': [
        {'name': 'genre', 'isRequired': true, 'options': ['2026', '2025']},
      ],
    },
  ],
  'behaviorHints': {'configurable': true},
};

/// An addon that only gives streams, with resources as objects.
const fakeStreamManifest = {
  'id': 'test.vesper.streams',
  'version': '2.37.0',
  'name': 'Test Streams',
  'description': 'Streams for made-up titles.',
  'types': ['movie', 'series'],
  'catalogs': [],
  'resources': [
    {
      'name': 'stream',
      'types': ['movie', 'series'],
      'idPrefixes': ['tt', 'kitsu'],
    },
    {
      'name': 'meta',
      'types': ['series'],
      'idPrefixes': ['kitsu'],
    },
  ],
  'behaviorHints': {'configurable': true, 'configurationRequired': false},
};

const fakeMovies = {
  'metas': [
    {
      'id': 'tt9000001',
      'type': 'movie',
      'name': 'The Glass Orchard',
      'poster': 'https://image.example.test/t/p/w500/orchard.jpg',
      'background': 'https://image.example.test/t/p/original/orchard-bg.jpg',
      'logo': 'https://image.example.test/t/p/w500/orchard-logo.png',
      'description': 'The last family on a fruit farm under a glass dome.',
      'releaseInfo': '2025',
      'imdbRating': '7.9',
      'genres': ['Drama'],
    },
    {'id': 'tt9000002', 'type': 'movie', 'name': 'Ember Line', 'releaseInfo': '2025', 'genres': ['Thriller', 'Mystery']},
    {'type': 'movie', 'name': 'No id, dropped'},
    {'id': 'tt9000003', 'type': 'movie'},
    {'id': 'tt9000004', 'type': 'movie', 'name': 'Paper Saints', 'genres': 'not a list'},
  ],
};

const fakeShows = {
  'metas': [
    {'id': 'tt9100001', 'type': 'series', 'name': 'Northbound', 'releaseInfo': '2026-', 'imdbRating': '8.4', 'genres': ['Drama', 'Thriller']},
    {'id': 'tt9100002', 'type': 'series', 'name': 'Low Tide', 'releaseInfo': '2024-2026'},
  ],
};

const fakeShowMeta = {
  'meta': {
    'id': 'tt9100001',
    'type': 'series',
    'name': 'Northbound',
    'description': 'Two brothers drive a failing freight line across the far north.',
    'releaseInfo': '2026-',
    'imdbRating': '8.4',
    'genres': ['Drama', 'Thriller'],
    'cast': ['Ada Brennick', 'Tomas Ilves'],
    'director': ['Ilse Marrow'],
    'runtime': '52 min',
    'trailers': [
      {'source': 'aBcDeFgHiJk', 'type': 'Trailer'},
    ],
    'videos': [
      {'id': 'tt9100001:2:1', 'title': 'Thaw', 'season': 2, 'episode': 1, 'released': '2027-01-05T00:00:00.000Z'},
      {'id': 'tt9100001:1:2', 'title': 'White Miles', 'season': 1, 'episode': 2, 'overview': 'A storm closes the pass.', 'released': '2026-03-10T00:00:00.000Z'},
      {'id': 'tt9100001:1:1', 'title': 'The Long Haul', 'season': 1, 'episode': 1, 'thumbnail': 'https://image.example.test/e1.jpg', 'released': '2026-03-03T00:00:00.000Z'},
      {'id': 'tt9100001:0:1', 'name': 'Behind the Road', 'season': 0, 'episode': 1},
      {'title': 'No id, dropped', 'season': 1, 'episode': 3},
    ],
  },
};

const fakeMovieMeta = {
  'meta': {
    'id': 'tt9000001',
    'type': 'movie',
    'name': 'The Glass Orchard',
    'description': 'The last family on a fruit farm under a glass dome.',
    'releaseInfo': '2025',
    'runtime': '124 min',
    'genres': ['Drama'],
    'director': ['Wren Okafor'],
  },
};

/// A film as a rich metadata addon sends it: photos and roles, trailers and facts.
const fakeRichMovieMeta = {
  'meta': {
    'id': 'tt9000002',
    'type': 'movie',
    'name': 'Ember Line',
    'description': 'A night train carries a stolen engine across the border.',
    'releaseInfo': '2026',
    'released': '2026-01-16T00:00:00.000Z',
    'runtime': '93 min',
    'imdbRating': '6.8',
    'genres': ['Crime', 'Science Fiction', 'Thriller'],
    'status': 'Released',
    'country': 'United States',
    'language': 'en',
    'awards': '2 wins & 5 nominations',
    'cast': ['Marla Quist', 'Corin Vale'],
    'director': ['Pell Andrade'],
    'background': 'https://image.example.test/t/p/original/ember-bg.jpg',
    'trailers': [
      {'source': 'tRaIlEr0001', 'type': 'Trailer'},
      {'source': 'tEaSeR00002', 'type': 'Teaser'},
    ],
    'trailerStreams': [
      {'ytId': 'tRaIlEr0001', 'title': 'Official trailer'},
    ],
    'app_extras': {
      'cast': [
        {'name': 'Marla Quist', 'character': 'Detective Hale', 'photo': 'https://image.example.test/t/p/w276_and_h350_face/marla.jpg', 'tmdbId': 501},
        {'name': 'Corin Vale', 'character': '', 'photo': null},
        {'character': 'No name, dropped'},
      ],
      'directors': [
        {'name': 'Pell Andrade', 'photo': null},
      ],
      'writers': [
        {'name': 'Juno Sarr'},
        {'name': 'Teodor Laine'},
      ],
      'certification': 'PG-13',
      'certificationLocal': 'R',
    },
  },
};

/// A film with plain fields and links only, as other addons send it.
const fakePlainMovieMeta = {
  'meta': {
    'id': 'tt9000004',
    'type': 'movie',
    'name': 'Paper Saints',
    'runtime': 101,
    'writer': 'Ines Ho, Bram Kettle',
    'country': ['Canada', 'France'],
    'links': [
      {'name': 'Ines Ho', 'category': 'Writers', 'url': 'stremio:///search?search=Ines%20Ho'},
      {'name': 'Lio Fenn', 'category': 'Cast', 'url': 'stremio:///search?search=Lio%20Fenn'},
      {'name': 'Ada Moor', 'category': 'Cast'},
      {'name': 'Ruth Ober', 'category': 'Directors'},
      {'name': 'Drama', 'category': 'Genres'},
      {'name': '7.1', 'category': 'imdb'},
      'not a link',
    ],
  },
};
