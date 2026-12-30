/// Primo valore presente, incluse le varianti delle vecchie estensioni.
String? _firstValue(List<dynamic> values) {
  for (final value in values) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return null;
}

String forumDateLabel(String? value) {
  final raw = value?.trim() ?? '';
  if (!RegExp(r'^\d{9,13}$').hasMatch(raw)) return raw;
  final epoch = int.tryParse(raw);
  if (epoch == null || epoch <= 0) return '';
  final day = DateTime.fromMillisecondsSinceEpoch(
    raw.length <= 10 ? epoch * 1000 : epoch,
  );
  const months = [
    'gen',
    'feb',
    'mar',
    'apr',
    'mag',
    'giu',
    'lug',
    'ago',
    'set',
    'ott',
    'nov',
    'dic',
  ];
  return '${day.day} ${months[day.month - 1]} ${day.year}';
}

class MForumBlock {
  MForumBlock({
    required this.type,
    this.text,
    this.html,
    this.url,
    this.author,
    this.title,
    this.thumbnailUrl,
    this.episodeId,
    this.children = const [],
  });

  /// Testo, citazione, immagine, anteprima (photo), cartella, video, link o embed.
  final String type;
  final String? text;
  final String? html;
  final String? url;
  final String? author;
  final String? title;
  final String? thumbnailUrl;
  final String? episodeId;
  final List<MForumBlock> children;

  factory MForumBlock.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['blocks'] ?? json['children'];
    final episode = json['episode'] is Map ? json['episode'] as Map : const {};
    final rawType = (json['type'] ?? json['kind'] ?? 'text').toString();
    return MForumBlock(
      type: rawType == 'album' ? 'link' : rawType,
      text: json['text']?.toString(),
      html: json['html']?.toString(),
      url: _firstValue([json['url'], episode['url'], json['originalUrl']]),
      author: json['author']?.toString(),
      title: _firstValue([json['title'], episode['name'], json['name']]),
      thumbnailUrl: _firstValue([
        json['thumbnailUrl'],
        json['imageUrl'],
        episode['thumbnailUrl'],
      ]),
      episodeId: _firstValue([json['episodeId'], episode['id']]),
      children: rawChildren is List
          ? [
              for (final child in rawChildren)
                if (child is Map)
                  MForumBlock.fromJson(Map<String, dynamic>.from(child)),
            ]
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type,
    if (text != null) 'text': text,
    if (html != null) 'html': html,
    if (url != null) 'url': url,
    if (author != null) 'author': author,
    if (title != null) 'title': title,
    if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
    if (episodeId != null) 'episodeId': episodeId,
    if (children.isNotEmpty)
      'blocks': [for (final child in children) child.toJson()],
  };

  bool get isVideo => type == 'video';
}

class MForumAttachment {
  MForumAttachment({this.url, this.name, this.mime, this.size});

  final String? url;
  final String? name;
  final String? mime;
  final String? size;

  factory MForumAttachment.fromJson(Map<String, dynamic> json) {
    return MForumAttachment(
      url: json['url']?.toString(),
      name: json['name']?.toString(),
      mime: (json['mime'] ?? json['type'])?.toString(),
      size: json['size']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    if (url != null) 'url': url,
    if (name != null) 'name': name,
    if (mime != null) 'mime': mime,
    if (size != null) 'size': size,
  };

  bool get isVideo {
    final kind = (mime ?? '').toLowerCase();
    if (kind.startsWith('video')) return true;
    final path = (url ?? name ?? '').toLowerCase();
    return path.endsWith('.mp4') ||
        path.endsWith('.m3u8') ||
        path.endsWith('.webm') ||
        path.endsWith('.mkv');
  }
}

/// One post returned by `getForumPosts`.
class MForumPost {
  MForumPost({
    required this.id,
    this.author,
    this.avatar,
    this.date,
    this.dateUpload,
    this.text,
    this.html,
    this.blocks = const [],
    this.attachments = const [],
    this.url,
    this.error,
  });

  final String id;
  final String? author;
  final String? avatar;
  final String? date;
  final String? dateUpload;
  final String? text;
  final String? html;
  final List<MForumBlock> blocks;
  final List<MForumAttachment> attachments;
  final String? url;

  /// `deleted`, `unavailable`, `unreachable`, `session`, `unauthorized`,
  /// `rateLimited`, `notLoaded`, or `unsupported`.
  final String? error;

  factory MForumPost.fromJson(Map<String, dynamic> json) {
    final rawBlocks = json['blocks'];
    final rawAttachments = json['attachments'];
    final id =
        _firstValue([json['id'], json['url'], json['originalUrl']]) ?? '';
    return MForumPost(
      id: id,
      author: json['author']?.toString(),
      avatar: (json['avatar'] ?? json['avatarUrl'])?.toString(),
      date: _firstValue([json['date'], json['dateUpload']]),
      dateUpload: json['dateUpload']?.toString(),
      text: json['text']?.toString(),
      html: json['html']?.toString(),
      blocks: rawBlocks is List
          ? [
              for (final block in rawBlocks)
                if (block is Map)
                  MForumBlock.fromJson(Map<String, dynamic>.from(block)),
            ]
          : const [],
      attachments: rawAttachments is List
          ? [
              for (final item in rawAttachments)
                if (item is Map)
                  MForumAttachment.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
      url: _firstValue([json['url'], json['originalUrl']]),
      error: json['error']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (author != null) 'author': author,
    if (avatar != null) 'avatar': avatar,
    if (date != null) 'date': date,
    if (dateUpload != null) 'dateUpload': dateUpload,
    if (text != null) 'text': text,
    if (html != null) 'html': html,
    if (blocks.isNotEmpty) 'blocks': [for (final b in blocks) b.toJson()],
    if (attachments.isNotEmpty)
      'attachments': [for (final a in attachments) a.toJson()],
    if (url != null) 'url': url,
    if (error != null) 'error': error,
  };

  MForumBlock? videoFor(String url) {
    MForumBlock? find(List<MForumBlock> items) {
      for (final item in items) {
        if (item.isVideo && item.url == url) return item;
        final child = find(item.children);
        if (child != null) return child;
      }
      return null;
    }

    return find(blocks);
  }

  bool get hasVideo {
    if (blocks.any(_blockHasVideo)) return true;
    if (attachments.any((a) => a.isVideo)) return true;
    return false;
  }

  /// First video URL in this post, if any.
  String? get videoUrl {
    for (final block in blocks) {
      final url = _firstVideoUrl(block);
      if (url != null) return url;
    }
    for (final attachment in attachments) {
      if (attachment.isVideo && (attachment.url ?? '').isNotEmpty) {
        return attachment.url;
      }
    }
    return null;
  }

  String get plainText {
    final buffer = StringBuffer();
    // Il testo riassuntivo spesso duplica i blocchi già presenti.
    for (final block in blocks) {
      _collectText(block, buffer);
    }
    final fromBlocks = buffer.toString().trim();
    if (fromBlocks.isNotEmpty) return fromBlocks;
    if (blocks.any((b) => b.type == 'link' || b.type == 'spoiler')) return '';
    return (text ?? '').trim();
  }
}

bool _blockHasVideo(MForumBlock block) {
  if (block.isVideo) return true;
  return block.children.any(_blockHasVideo);
}

String? _firstVideoUrl(MForumBlock block) {
  if (block.isVideo && (block.url ?? '').isNotEmpty) return block.url;
  for (final child in block.children) {
    final url = _firstVideoUrl(child);
    if (url != null) return url;
  }
  return null;
}

void _collectText(MForumBlock block, StringBuffer buffer) {
  if (block.isVideo ||
      const {
        'link',
        'image',
        'photo',
        'folder',
        'embed',
        'spoiler',
      }.contains(block.type)) {
    return;
  }
  final value = (block.text ?? '').trim();
  if (value.isNotEmpty) buffer.writeln(value);
  for (final child in block.children) {
    _collectText(child, buffer);
  }
}

/// One page of posts from `getForumPosts`.
class MForumPage {
  MForumPage({
    required this.posts,
    this.hasNextPage = false,
    this.cursor,
    this.page,
    this.totalPages,
  });

  final List<MForumPost> posts;
  final bool hasNextPage;
  final String? cursor;
  final int? page;
  final int? totalPages;

  factory MForumPage.fromJson(Map<String, dynamic> json) {
    final raw = json['posts'] ?? json['list'];
    return MForumPage(
      posts: raw is List
          ? [
              for (final item in raw)
                if (item is Map)
                  MForumPost.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
      hasNextPage: json['hasNextPage'] == true,
      cursor: json['cursor']?.toString(),
      page: int.tryParse('${json['page']}'),
      totalPages: int.tryParse('${json['totalPages'] ?? json['pagesTotal']}'),
    );
  }

  Map<String, dynamic> toJson() => {
    'posts': [for (final post in posts) post.toJson()],
    'hasNextPage': hasNextPage,
    if (cursor != null) 'cursor': cursor,
    if (page != null) 'page': page,
    if (totalPages != null) 'totalPages': totalPages,
  };
}

/// Posts that contain at least one video block or video attachment.
List<MForumPost> forumPostsWithVideo(List<MForumPost> posts) => [
  for (final post in posts)
    if (post.hasVideo) post,
];

/// Parses a page number typed in **Vai a pagina**. Returns null when invalid.
int? parseForumPageNumber(String raw, {int? totalPages}) {
  final page = int.tryParse(raw.trim());
  if (page == null || page < 1) return null;
  if (totalPages != null && totalPages > 0 && page > totalPages) return null;
  return page;
}
