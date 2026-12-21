import '../services/playlist_service.dart';

/// ─────────────────────────────────────────────────────────────────────────────
///  TIME + QUALITY HELPERS
///
///  Two small formatters shared by the dashboard clock, the player and the
///  channel cards so the "12-hour clock" and "resolution badge" preferences
///  behave identically everywhere instead of each screen inventing its own.
/// ─────────────────────────────────────────────────────────────────────────────
class TimeFormat {
  TimeFormat._();

  /// Formats [time] as `HH:mm` (24-hour) or `h:mm AM/PM` when [use12Hour].
  ///
  /// The 12-hour form drops the leading zero, matching what Android's own
  /// status bar shows, so `13:05` becomes `1:05 PM` and `00:05` becomes
  /// `12:05 AM`.
  static String clock(DateTime time, {required bool use12Hour}) {
    if (!use12Hour) {
      return '${time.hour.toString().padLeft(2, '0')}:'
          '${time.minute.toString().padLeft(2, '0')}';
    }

    final isPm = time.hour >= 12;
    var hour12 = time.hour % 12;
    if (hour12 == 0) hour12 = 12;

    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour12:$minute ${isPm ? 'PM' : 'AM'}';
  }
}

/// Resolution tiers a channel can be badged with on its card.
enum StreamQuality { sd, hd, fhd, uhd }

class StreamQualityBadge {
  StreamQualityBadge._();

  /// Infers a quality tier from the channel name and its stream URLs.
  ///
  /// The catalogue is a static snapshot, so the real track resolution is not
  /// known until playback starts. Channels that advertise a tier in their name
  /// ("beIN 4K", "FHD", "HD") carry that badge; anything unlabelled is treated
  /// as SD so the badge never over-promises.
  static StreamQuality of(Channel channel) {
    final haystack = [
      channel.name,
      channel.group,
      channel.url,
      channel.url2 ?? '',
      channel.url3 ?? '',
    ].join(' ').toLowerCase();

    // Order matters: 4K first so "4K" is not read as a plain HD channel.
    if (haystack.contains('4k') ||
        haystack.contains('uhd') ||
        haystack.contains('2160')) {
      return StreamQuality.uhd;
    }
    if (haystack.contains('fhd') || haystack.contains('1080')) {
      return StreamQuality.fhd;
    }
    if (haystack.contains('hd') || haystack.contains('720')) {
      return StreamQuality.hd;
    }
    return StreamQuality.sd;
  }

  /// Short label drawn on the card. SD gets no badge because most of the
  /// catalogue is SD and a badge on every tile is noise.
  static String? label(Channel channel) {
    return switch (of(channel)) {
      StreamQuality.uhd => '4K',
      StreamQuality.fhd => 'FHD',
      StreamQuality.hd => 'HD',
      StreamQuality.sd => null,
    };
  }
}
