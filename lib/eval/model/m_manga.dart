import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

class MManga {
  String? name;

  String? link;

  String? imageUrl;

  String? description;

  String? author;

  String? artist;

  Status? status;

  List<String>? genre;

  List<MChapter>? chapters;

  // Solo tra estensione e aggiornamento; non modifica lo schema della libreria.
  MEpisodePage? episodePage;

  String? kind;

  int? videoCount;

  int? imageCount;

  // Anteprime temporanee: non sono episodi, né dati della libreria.
  final List<String> albumPhotos;
  final String? emptyEpisodesMessage;

  static List<String> _photoUrls(Object? value) {
    if (value is! List) return const [];
    final urls = <String>{};
    var length = 0;
    for (final entry in value.take(2000)) {
      if (entry is! String || entry.length > 2048) continue;
      final uri = Uri.tryParse(entry);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.port != 443) {
        continue;
      }
      if (!urls.add(entry)) continue;
      length += entry.length;
      if (length >= 512 * 1024) break;
    }
    return urls.toList(growable: false);
  }

  /// When true, the detail page offers the Discussione tab.
  bool hasDiscussion;

  MManga({
    this.author,
    this.artist,
    this.genre,
    this.imageUrl,
    this.link,
    this.name,
    this.status = Status.unknown,
    this.description,
    this.chapters,
    this.episodePage,
    this.kind,
    this.videoCount,
    this.imageCount,
    this.albumPhotos = const [],
    this.emptyEpisodesMessage,
    this.hasDiscussion = false,
  });

  factory MManga.fromJson(Map<String, dynamic> json) {
    final first = json['episodePage'] is Map
        ? MEpisodePage.fromJson(Map<String, dynamic>.from(json['episodePage']))
        : null;
    return MManga(
      name: json['name'],
      link: json['link'],
      imageUrl: json['imageUrl'],
      description: json['description'],
      author: json['author'],
      artist: json['artist'],
      status: switch (json['status'] as int?) {
        0 => Status.ongoing,
        1 => Status.completed,
        2 => Status.onHiatus,
        3 => Status.canceled,
        4 => Status.publishingFinished,
        _ => Status.unknown,
      },
      genre: (json['genre'] as List?)?.map((e) => e.toString()).toList() ?? [],
      kind: json['kind']?.toString(),
      videoCount: (json['videoCount'] as num?)?.toInt(),
      imageCount: (json['imageCount'] as num?)?.toInt(),
      albumPhotos: _photoUrls(json['albumPhotos']),
      emptyEpisodesMessage: json['emptyEpisodesMessage']?.toString(),
      hasDiscussion: json['hasDiscussion'] == true,
      episodePage: first,
      chapters:
          first?.episodes ??
          (json['chapters'] != null
              ? (json['chapters'] as List)
                    .map((e) => MChapter.fromJson(e))
                    .toList()
              : json['episodes'] != null
              ? (json['episodes'] as List)
                    .map((e) => MChapter.fromJson(e))
                    .toList()
              : []),
    );
  }
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'link': link,
      'imageUrl': imageUrl,
      'description': description,
      'author': author,
      'artist': artist,
      'status': status.toString().substringAfter("."),
      'genre': genre,
      'chapters': chapters!.map((e) => e.toJson()).toList(),
    };
  }
}
