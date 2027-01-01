import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' show parse;
import 'package:html/dom.dart';
import 'package:komikuy/models/comic.dart';
import 'package:komikuy/models/comic_detail.dart';
import 'package:komikuy/models/chapter.dart';

class KomikuScraper {
  // Fallback jika gagal mengambil dari JSON
  static const String _fallbackBaseUrl = 'https://komiku.to';

  // Cache nilai base_url yang sudah diambil
  static String? _baseUrl;

  // URL raw file JSON
  static const String _configUrl =
      'https://raw.githubusercontent.com/RajaSunrise/AniDong/main/komikus.json';

  /// Memastikan baseUrl sudah dimuat dari JSON.
  /// Fungsi ini hanya melakukan fetch sekali (cache).
  static Future<void> _ensureBaseUrl() async {
    if (_baseUrl != null) return;

    try {
      final response = await http.get(Uri.parse(_configUrl));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        _baseUrl = data['base_url'] as String?;
      }
    } catch (_) {
      // Jika gagal, biarkan _baseUrl tetap null
    }

    // Jika masih null (gagal ambil / field tidak ada), pakai fallback
    _baseUrl ??= _fallbackBaseUrl;
  }

  /// Getter baseUrl yang aman digunakan secara sinkron.
  /// Jika belum dimuat, akan mengembalikan fallback.
  static String get baseUrl => _baseUrl ?? _fallbackBaseUrl;

  static Map<String, String> get headers => {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'Referer': '$baseUrl/',
      };

  static Map<String, String> getImageHeaders({String? referer}) {
    return {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      'Referer': referer ?? '$baseUrl/',
      'Accept':
          'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
    };
  }

  // Helper to fix relative URLs
  String _fixUrl(String url) {
    if (url.startsWith('//')) {
      return 'https:$url';
    }
    if (url.startsWith('/')) {
      return '$baseUrl$url';
    }
    return url;
  }

  // Helper to extract image source (data-src, data-lazy-src, data-original, srcset, or src)
  String _extractImage(Element element) {
    Element? img;
    if (element.localName == 'img') {
      img = element;
    } else {
      img = element.querySelector('img');
    }

    if (img == null) return '';

    final candidates = [
      img.attributes['data-src'],
      img.attributes['data-lazy-src'],
      img.attributes['data-original'],
    ];

    for (var candidate in candidates) {
      if (candidate != null &&
          candidate.isNotEmpty &&
          !candidate.contains('lazy.jpg')) {
        return _fixUrl(candidate.trim());
      }
    }

    var srcset = img.attributes['srcset'];
    if (srcset != null && srcset.isNotEmpty) {
      var firstUrl = srcset.split(',').first.trim().split(' ').first;
      if (firstUrl.isNotEmpty && !firstUrl.contains('lazy.jpg')) {
        return _fixUrl(firstUrl);
      }
    }

    var src = img.attributes['src'];
    if (src != null && src.isNotEmpty && !src.contains('lazy.jpg')) {
      return _fixUrl(src.trim());
    }

    return '';
  }

  // Helper to fetch and parse a list of comics from a URL
  Future<List<Comic>> _fetchComicList(String url,
      {String? errorMessage}) async {
    final response = await http.get(Uri.parse(url), headers: headers);
    if (response.statusCode != 200) {
      throw Exception(errorMessage ?? 'Failed to fetch data from $url');
    }

    return _parseComicList(parse(response.body));
  }

  // Helper to parse a document into a list of comics
  List<Comic> _parseComicList(Document document) {
    List<Comic> results = [];
    var articles = document.querySelectorAll('.bge');

    for (var article in articles) {
      try {
        var titleEl = article.querySelector('.kan h3');
        if (titleEl == null) continue;

        var title = titleEl.text.trim();
        var hrefEl = article.querySelector('.kan a');
        var href = _fixUrl(hrefEl?.attributes['href'] ?? '');
        var cover = _extractImage(article);

        var typeEl = article.querySelector('.tpe1_inf b');
        var type = typeEl?.text.trim() ?? 'Unknown';

        var genreEl = article.querySelector('.tpe1_inf');
        var genre = genreEl?.text.replaceAll(type, '').trim() ?? '';

        var latestChapter = '';
        var newEls = article.querySelectorAll('.new1');
        for (var newEl in newEls) {
          if (newEl.text.contains('Terbaru')) {
            latestChapter =
                newEl.querySelector('span:last-child')?.text.trim() ?? '';
          }
        }
        if (latestChapter.isEmpty && newEls.isNotEmpty) {
          latestChapter =
              newEls.last.querySelector('span:last-child')?.text.trim() ?? '';
        }

        var p = article.querySelector('.kan p');
        var timeAgo = p?.text.trim() ?? '';

        results.add(Comic(
            title: title,
            href: href,
            cover: cover,
            type: type,
            latestChapter: latestChapter,
            timeAgo: timeAgo,
            genre: genre));
      } catch (e) {
        // print('Error parsing comic: $e');
      }
    }
    return results;
  }

  Future<Map<String, List<Comic>>> getHomeData() async {
    await _ensureBaseUrl(); // Pastikan baseUrl sudah dimuat
    try {
      final response = await http.get(Uri.parse(baseUrl), headers: headers);
      if (response.statusCode != 200) {
        throw Exception('Failed to load home page');
      }

      var document = parse(response.body);

      List<Comic> popularComics = [];
      List<Comic> latestComics = [];

      var popularArticles = document.querySelectorAll('.ls12 .ls2');
      for (var article in popularArticles) {
        try {
          var titleEl = article.querySelector('h3 a');
          var title = titleEl?.text.trim() ?? 'Unknown';
          var href = _fixUrl(titleEl?.attributes['href'] ?? '');
          var cover = _extractImage(article);

          var typeInfo = article.querySelector('.ls2t');
          var typeText = typeInfo?.text.trim() ?? '';

          var chapterEl = article.querySelector('.ls2l');
          var latestChapter = chapterEl?.text.trim() ?? '';

          popularComics.add(Comic(
            title: title,
            href: href,
            cover: cover,
            type: 'Hot',
            latestChapter: latestChapter,
            rating: typeText,
          ));
        } catch (e) {
          // print('Error parsing popular comic: $e');
        }
      }

      var latestArticles = document.querySelectorAll('article.ls4');
      for (var article in latestArticles) {
        try {
          var titleEl =
              article.querySelector('h4 a') ?? article.querySelector('h3 a');
          var title = titleEl?.text.trim() ?? 'Unknown';
          var href = _fixUrl(titleEl?.attributes['href'] ?? '');
          var cover = _extractImage(article);

          var infoEl = article.querySelector('.ls4s');
          var infoText = infoEl?.text.trim() ?? '';

          var type = 'Manga';
          if (infoText.toLowerCase().contains('manhwa')) type = 'Manhwa';
          if (infoText.toLowerCase().contains('manhua')) type = 'Manhua';

          var timeAgo = '';
          var parts = infoText.split(' ');
          if (parts.length > 2) {
            timeAgo = parts.sublist(parts.length - 3).join(' ');
          }

          var chapterEl = article.querySelector('.ls24');
          var latestChapter = chapterEl?.text.trim() ?? '';

          var upEl = article.querySelector('.up');
          var upCount = upEl?.text.trim() ?? '';

          var colorEl = article.querySelector('.warna');
          var isColor = colorEl != null;

          latestComics.add(Comic(
              title: title,
              href: href,
              cover: cover,
              type: type,
              latestChapter: latestChapter,
              timeAgo: timeAgo.isNotEmpty ? timeAgo : infoText,
              isColor: isColor,
              rating: upCount));
        } catch (e) {
          // print('Error parsing latest comic: $e');
        }
      }

      return {
        'popular': popularComics,
        'latest': latestComics,
      };
    } catch (e) {
      rethrow;
    }
  }

  Future<List<Comic>> searchComics(String query) async {
    await _ensureBaseUrl();
    final url = 'https://api.komiku.org/?s=$query&post_type=manga';
    try {
      return await _fetchComicList(url, errorMessage: 'Failed to search');
    } catch (e) {
      rethrow;
    }
  }

  Future<List<Comic>> getComicsByGenre(String genre) async {
    await _ensureBaseUrl();
    final genreSlug = genre.toLowerCase();

    final page1Url = 'https://api.komiku.org/manga/page/1/?genre=$genreSlug';
    final page2Url = 'https://api.komiku.org/manga/page/2/?genre=$genreSlug';

    try {
      final futures = [
        _fetchComicList(page1Url),
        _fetchComicList(page2Url).catchError((_) => <Comic>[])
      ];

      final resultsList = await Future.wait(futures);
      return resultsList.expand((list) => list).toList();
    } catch (e) {
      rethrow;
    }
  }

  Future<ComicDetail> getComicDetail(String url) async {
    await _ensureBaseUrl();
    try {
      final response = await http.get(Uri.parse(url), headers: headers);
      if (response.statusCode != 200) {
        throw Exception('Failed to load detail page');
      }
      var document = parse(response.body);

      var titleEl = document.querySelector('#Judul h1');
      var title = titleEl?.text.trim().replaceFirst('Komik ', '') ?? 'Unknown';

      var coverEl = document.querySelector('.ims img');
      var cover = '';
      if (coverEl != null) {
        cover = _extractImage(coverEl);
      }

      var author = '';
      var status = '';
      var type = '';
      var rating = '';

      var tableRows = document.querySelectorAll('table.inftable tr');
      for (var row in tableRows) {
        var tds = row.querySelectorAll('td');
        if (tds.length >= 2) {
          var key = tds[0].text.trim();
          var value = tds[1].text.trim();
          if (key.contains('Jenis')) type = value;
          if (key.contains('Pengarang')) author = value;
          if (key.contains('Status')) status = value;
        }
      }

      var desc = '';
      var descEls = document.querySelectorAll('#Judul p');
      for (var p in descEls) {
        if (p.className != 'j2' && p.text.length > 30) {
          desc = p.text.trim();
          break;
        }
      }

      List<Chapter> chapters = [];
      var chapterRows = document.querySelectorAll('#Daftar_Chapter tbody tr');
      for (var row in chapterRows) {
        var titleCell = row.querySelector('.judulseries a');
        if (titleCell != null) {
          var chTitle = titleCell.querySelector('span')?.text.trim() ??
              titleCell.text.trim();
          var chHref = _fixUrl(titleCell.attributes['href'] ?? '');

          var dateCell = row.querySelector('.tanggalseries');
          var date = dateCell?.text.trim() ?? '';

          var viewCell = row.querySelector('.pembaca i');
          var views = viewCell?.text.trim() ?? '';

          chapters.add(
              Chapter(title: chTitle, href: chHref, date: date, views: views));
        }
      }

      return ComicDetail(
          title: title,
          cover: cover,
          type: type,
          description: desc,
          author: author,
          status: status,
          rating: rating,
          chapters: chapters);
    } catch (e) {
      rethrow;
    }
  }

  Future<List<String>> getChapterImages(String url) async {
    await _ensureBaseUrl();
    try {
      final response = await http.get(Uri.parse(url), headers: headers);
      if (response.statusCode != 200) {
        throw Exception('Failed to load chapter page');
      }
      var document = parse(response.body);

      List<String> images = [];
      var imgContainer = document.querySelector('#Baca_Komik');
      if (imgContainer != null) {
        var imgs = imgContainer.querySelectorAll('img');
        for (var img in imgs) {
          var src = _extractImage(img);
          if (src.isNotEmpty) {
            images.add(src);
          }
        }
      }
      return images;
    } catch (e) {
      rethrow;
    }
  }
}