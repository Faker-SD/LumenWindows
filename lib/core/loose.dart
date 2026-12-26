/// Finding a setting by words that are only near its name: half a word, a slip of the keys, another word for the same
/// thing, in English or Spanish ("subtitulos amarilos", "volumen", "captions"). The TV matches the same way
/// (`Loose.java`), and so do the phone and the PC (`loose.dart` in each): a change here goes there too.
library;

import 'dart:math' as math;

/// One thing to find: [name] counts most, [more] (its section, what it does, other names) less.
class LooseEntry<T> {
  LooseEntry(this.what, String name, [String more = '']) : name = looseWords(name), more = looseWords(more);
  final T what;
  final List<String> name, more;
}

/// Words for the same thing, in both languages, each line one meaning.
const _same = [
  'subtitle subtitles subtitulo subtitulos captions caption cc sub subs letra letras legendas untertitel',
  'color colour colores colours colors tint tinte tono white blanco yellow amarillo amarillos red rojo green verde blue azul orange naranja black negro',
  'size tamano grande pequeno big small bigger smaller larger grandor',
  'font letra letras tipografia fuente typeface text texto',
  'outline borde contorno edge border',
  'background fondo box caja',
  'position posicion height altura lugar',
  'audio sound sonido voz volume volumen speaker',
  'language languages idioma idiomas lengua lang spanish espanol english ingles',
  'picture imagen image pictures imagenes video',
  'wallpaper fondo pantalla photo photos foto fotos background',
  'remote control mando controlremoto',
  'button buttons boton botones key keys tecla teclas',
  'channel channels canal canales',
  'list lists lista listas playlist m3u xtream iptv sources source fuente fuentes',
  'guide guia epg schedule programacion',
  'movie movies film films pelicula peliculas series shows',
  'sport sports deporte deportes game games partido partidos juego juegos match',
  'team teams equipo equipos',
  'league leagues liga ligas competition competitions competicion competiciones',
  'score scores marcador marcadores resultado resultados',
  'update updates actualizar actualizacion actualizaciones version upgrade',
  'account cuenta login sign iniciar sesion user usuario',
  'profile profiles perfil perfiles kids ninos who quien',
  'weather clima tiempo temperature temperatura city ciudad',
  'clock reloj hora time hour',
  'hide hidden esconder escondido ocultar oculto ocultos',
  'show shown mostrar ver visible',
  'next siguiente proximo autoplay',
  'episode episodio episodes episodios chapter capitulo',
  'skip saltar intro outro recap',
  'start inicio startup arranque boot launch home pantalla',
  'restart reiniciar reboot',
  'delete remove borrar quitar eliminar uninstall desinstalar clear limpiar',
  'download downloads descarga descargas bajar offline',
  'quality calidad resolution resolucion 4k 1080p 720p hd',
  'addon addons add-on add-ons complemento complementos stremio extension',
  'poster posters caratula caratulas cover covers cartel portada portadas',
  'corner corners esquina esquinas rounded redondeado',
  'look aspecto apariencia appearance theme tema style estilo diseno layout',
  'row rows fila filas',
  'order orden ordenar sort arrange',
  'ads ad anuncios anuncio publicidad block bloquear dns shield',
  'phone telefono celular movil mobile iphone',
  'problem problema report informe reporte error bug issue fallo',
  'memory memoria slow lento speed velocidad fast rapido light ligero',
  'screensaver protector salvapantallas saver',
  'trailer trailers avance avances preview vista previa',
  'watching viendo continue continuar resume seguir',
  'backup respaldo copia save guardar restore restaurar',
  'notification notifications notificacion notificaciones alert alerts aviso avisos',
  'animation animations animacion animaciones motion movimiento',
  'on encender prender activar enable', 'off apagar desactivar disable',
  'buffer bufer cortes stall freezing congela pausa',
  'surround dolby dts passthrough soundbar receiver barra',
  'rating ratings nota notas puntuacion calificacion imdb',
  'tab tabs bar pestana pestanas barra menu',
  'recording recordings record grabacion grabaciones grabar',
  'privacy privacidad private',
  'storage almacenamiento espacio cache',
  'history historial visto',
  'keyboard teclado shortcut shortcuts atajo atajos',
  'cast actores actor reparto elenco',
  'spoiler spoilers',
  'folder folders carpeta carpetas',
];

/// Words that say nothing about which setting.
final _small = 'de del la el los las en un una y a al que con para por mi mis se the of to and in an my for is how como quiero cambiar change poner set ajuste ajustes setting settings todavia still'.split(' ').toSet();

final _syn = () {
  final out = <String, Set<String>>{};
  for (final line in _same) {
    final all = looseWords(line).toSet();
    for (final w in all) {
      (out[w] ??= {}).addAll(all);
    }
  }
  return out;
}();

const _accents = {'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'í': 'i', 'ï': 'i', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c'};
final _split = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Small letters, no accents, split at anything that's neither letter nor digit.
List<String> looseWords(String s) {
  final n = s.toLowerCase().split('').map((c) => _accents[c] ?? c).join().replaceAll('\u0301', '').replaceAll('\u0303', '').replaceAll('add-on', 'addon');
  return [for (final w in n.split(_split)) if (w.isNotEmpty) w];
}

/// The entries nearest [query], the nearest first; none when nothing comes near.
List<T> looseFind<T>(List<LooseEntry<T>> all, String query, {int most = 12}) {
  final asked = looseWords(query);
  var q = [for (final w in asked) if (!_small.contains(w)) w];
  if (q.isEmpty) q = asked;
  if (q.isEmpty) return [];
  final same = [for (final w in q) _meant(w)];
  final hits = <(double, int)>[];
  var best = 0.0;
  for (var i = 0; i < all.length; i++) {
    final e = all[i];
    var sum = 0.0, inName = 0.0;
    var missed = 0;
    for (var k = 0; k < q.length; k++) {
      final n = _near(q[k], same[k], e.name), got = math.max(n, 0.7 * _near(q[k], same[k], e.more));
      if (got == 0) missed++;
      sum += got;
      inName += n;
    }
    final s = sum / q.length * (missed == 0 ? 1 : 0.75);
    if (s <= 0.3) continue;
    // of two as near, the one whose name says little else ("Size" before "Size of the clock")
    final score = s + 0.12 * math.min(1, inName / math.max(1, e.name.length));
    best = math.max(best, score);
    hits.add((score, i));
  }
  hits.sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : b.$1.compareTo(a.$1));
  return [for (final h in hits.where((h) => h.$1 >= best * 0.55).take(most)) all[h.$2].what];
}

Set<String> _meant(String w) {
  final own = _syn[w];
  if (own != null) return own;
  var best = 0.0;
  var s = const <String>{};
  for (final e in _syn.entries) {
    final n = _one(w, e.key);
    if (n > best) {
      best = n;
      s = e.value;
    }
  }
  return best >= 0.6 ? s : const {};
}

/// How near [w] comes to one of [among]: 1 the word itself, 0 none of them.
double _near(String w, Set<String> same, List<String> among) {
  var best = 0.0;
  for (final x in among) {
    best = math.max(best, _one(w, x));
    if (best == 1) return 1;
    if (same.contains(x)) best = math.max(best, 0.8);
  }
  return best;
}

double _one(String w, String x) {
  if (w == x) return 1;
  if (x.startsWith(w)) return w.length >= 3 ? 0.92 : (w.length == 2 ? 0.7 : 0.4);
  if (w.length >= 4 && x.length >= 4 && w.startsWith(x)) return 0.8;
  if (w.length >= 4 && x.contains(w)) return 0.75;
  if (w.length < 4 || x.length < 3) return 0;
  final may = w.length >= 8 ? 2 : 1;
  var d = _apart(w, x, may);
  // still being typed: against as much of the word as is there
  if (d > may && x.length > w.length) d = _apart(w, x.substring(0, w.length), may) + (w.length < 6 ? 1 : 0);
  return d > may ? 0 : (d == 1 ? 0.72 : 0.6);
}

/// Letters changed, missing, extra or swapped between the two; more than [most] says only that.
int _apart(String a, String b, int most) {
  if ((a.length - b.length).abs() > most) return most + 1;
  final d = [for (var i = 0; i <= a.length; i++) List.filled(b.length + 1, 0)..[0] = i];
  for (var j = 0; j <= b.length; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      final c = a[i - 1] == b[j - 1] ? 0 : 1;
      d[i][j] = math.min(math.min(d[i - 1][j] + 1, d[i][j - 1] + 1), d[i - 1][j - 1] + c);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) d[i][j] = math.min(d[i][j], d[i - 2][j - 2] + 1);
    }
  }
  return d[a.length][b.length];
}
