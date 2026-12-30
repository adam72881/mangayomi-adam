import 'package:mangayomi/services/torrent_status.dart';

/// A playback failure the player can show instead of spinning forever.
class PlaybackErrorMessage {
  const PlaybackErrorMessage({required this.reason, required this.detail});

  final String reason;
  final String detail;
}

/// Classifies a player, playlist, or network failure into an Italian reason.
PlaybackErrorMessage torrentPlaybackError(String error, TorrentStatus? status) {
  final text = error.toLowerCase();
  String reason;
  if (text.contains('connection refused') || text.contains('non risponde')) {
    reason = 'Il motore torrent locale non risponde. Riprova.';
  } else if (text.contains('metadati')) {
    reason = 'Metadati del torrent non ancora ricevuti. Riprova più tardi.';
  } else if (text.contains('codec') ||
      text.contains('decoder') ||
      text.contains('unsupported')) {
    reason = 'Il lettore non supporta il formato del video.';
  } else if (status == null) {
    reason =
        'Impossibile aprire il flusso locale. Stato dei peer non disponibile.';
  } else if (status.transferred > 0 || status.bytesDownloaded > 0) {
    reason =
        'Sono arrivati dati, ma il lettore non ha aperto il video. Riprova.';
  } else if (status.peers == 0 && status.activePeers == 0) {
    reason = 'Nessun peer trovato finora. Riprova più tardi.';
  } else if (status.activePeers == 0) {
    reason = 'Peer noti: ${status.peers}. Nessuno è connesso. Riprova.';
  } else {
    reason =
        'Peer connessi: ${status.activePeers}. Non sono ancora arrivati dati del video. Riprova.';
  }
  // Nel messaggio copiabile non esporre il nome del file né il magnet.
  final detail = error.replaceAll(
    RegExp(
      r'(?:https?://127\.0\.0\.1:\d+/torrent/|magnet:\?)[^\r\n]*',
      caseSensitive: false,
    ),
    '[flusso locale]',
  );
  return PlaybackErrorMessage(reason: reason, detail: detail);
}

PlaybackErrorMessage describePlaybackError(String error) {
  final detail = error.trim();
  final lower = detail.toLowerCase();

  if (lower.contains('/torrent/stream?') ||
      lower.contains('motore torrent') ||
      lower.contains('metadati del torrent')) {
    return torrentPlaybackError(error, null);
  }
  if (lower.contains('master') && lower.contains('playlist')) {
    return PlaybackErrorMessage(
      reason: 'La playlist principale del video non si è aperta.',
      detail: detail,
    );
  }
  if (lower.contains('m3u8') ||
      lower.contains('media playlist') ||
      lower.contains('failed to load playlist')) {
    return PlaybackErrorMessage(
      reason: 'La playlist del video non si è aperta.',
      detail: detail,
    );
  }
  if (lower.contains('segment') || lower.contains('.ts')) {
    return PlaybackErrorMessage(
      reason: 'Un segmento del video non si è scaricato.',
      detail: detail,
    );
  }
  if (lower.contains('audio') &&
      (lower.contains('codec') || lower.contains('decoder'))) {
    return PlaybackErrorMessage(
      reason: 'L\'audio di questo video non è supportato.',
      detail: detail,
    );
  }
  if (lower.contains('codec') ||
      lower.contains('decoder') ||
      lower.contains('unsupported')) {
    return PlaybackErrorMessage(
      reason: 'Il formato di questo video non è supportato.',
      detail: detail,
    );
  }
  if (lower.contains('401') ||
      lower.contains('403') ||
      lower.contains('unauthorized') ||
      lower.contains('forbidden')) {
    return PlaybackErrorMessage(
      reason: 'Il server ha rifiutato l\'accesso al video.',
      detail: detail,
    );
  }
  if (lower.contains('404') ||
      lower.contains('410') ||
      lower.contains('expired')) {
    return PlaybackErrorMessage(
      reason: 'Il link del video è scaduto o non esiste più.',
      detail: detail,
    );
  }
  if (lower.contains('timeout') || lower.contains('timed out')) {
    return PlaybackErrorMessage(
      reason: 'Il video ha impiegato troppo tempo ad avviarsi.',
      detail: detail,
    );
  }
  if (lower.contains('server') ||
      lower.contains('502') ||
      lower.contains('503')) {
    return PlaybackErrorMessage(
      reason: 'Il server del video non ha risposto.',
      detail: detail,
    );
  }
  if (lower.contains('stall') || lower.contains('buffer')) {
    return PlaybackErrorMessage(
      reason: 'Il video si è fermato e non riparte.',
      detail: detail,
    );
  }
  if (lower.contains('torrent') || lower.contains('peer')) {
    return torrentPlaybackError(error, null);
  }
  return PlaybackErrorMessage(
    reason: 'Il video non si è avviato.',
    detail: detail,
  );
}
