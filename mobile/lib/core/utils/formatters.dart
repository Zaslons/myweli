import 'package:intl/intl.dart';

import 'app_clock.dart';
import 'app_locale.dart';

class Formatters {
  /// « 0 salon » · « 1 salon » · « 2 salons » — a count and its noun, in French
  /// (A13, SYSTEM.md §17.1).
  ///
  /// **French puts 0 in the SINGULAR**, and that one fact is the whole reason
  /// this exists. The app had grown four idioms for the same job — `== 1`,
  /// `<= 1`, `> 1`, and a hard-coded plural — and they disagree at exactly one
  /// value: `n == 1 ? 'visite' : 'visites'` prints « 0 visites », where French
  /// wants « 0 visite ».
  ///
  /// **Six sites already had it right** — `provider_list_screen.dart` via
  /// `<= 1`, and five more via `> 1` (`provider_detail_screen`,
  /// `client_list_screen`, `pro_subscription_screen`, `team_screen`,
  /// `submit_review_sheet`). An earlier draft of this docstring said one, which
  /// contradicted the same slice's claim that web is correct *because* it uses
  /// `> 1`. The problem was never that nobody knew the rule; it was that four
  /// spellings of it coexisted and only one value distinguishes them.
  ///
  /// **`locale:` is not defensive clutter.** `Intl.plural` without it resolves
  /// through `Intl.getCurrentLocale()`, which falls back to `en_US` — and
  /// English differs from French *only at n = 0*. So an unlocalised call is
  /// correct in every test that checks 1 and 2, and wrong at the single value
  /// this helper was written for. `initAppLocale()` does set
  /// `Intl.defaultLocale` in all three app roots and in `wrapApp`, but a unit
  /// test that constructs neither would silently measure the English rule.
  ///
  /// The CLDR data has been wired since A9 and had **zero callers** until now.
  ///
  /// **The count is glued to its noun** with a no-break space (SYSTEM.md
  /// §13.3, docs/design/app-count-noun-glue.md). « 12 » at a line's end says
  /// nothing, and a plain space let the engine put it there: the client list
  /// drew « … · 12 » / « visites » on every row at 2×, and « Revenus »
  /// « … FCFA · 1234 » / « rendez-vous » at the default size. A count drawn in
  /// a sentence goes through here, so it is glued without the screen knowing.
  static String count(int n, String one, String other) => Intl.plural(
    n,
    one: '$n$_noBreakSpace$one',
    other: '$n$_noBreakSpace$other',
    locale: kAppLocale,
  );

  /// U+00A0: the engine never ends a line at it, and Roboto draws it exactly
  /// as wide as a space, so a line whose breaks do not move draws the same
  /// pixels (docs/design/app-count-noun-glue.md §2.5). Written as an escape:
  /// the raw character is invisible in review.
  static const String _noBreakSpace = '\u00a0';

  /// [words] drawn on one line: each space made a no-break space.
  static String _whole(String words) => words.replaceAll(' ', _noBreakSpace);

  /// The noun alone, for the sites that render the number separately (a big
  /// figure above a small label, e.g. `my_bookings_screen`'s summary metrics).
  static String plural(int n, String one, String other) =>
      Intl.plural(n, one: one, other: other, locale: kAppLocale);

  /// « de Koffi » / « d’Aïcha » — French elides « de » before a vowel (a
  /// literal « de Aïcha » reads as a mistake). Names starting with « h » or
  /// « y » keep « de »: whether they elide depends on the name.
  static String de(String name) {
    final n = name.trim();
    return RegExp(r'^[aeiouàâäéèêëîïôöùûü]', caseSensitive: false).hasMatch(n)
        ? 'd’$n'
        : 'de $n';
  }

  /// Format a phone number for display. Côte d'Ivoire (+225) numbers are grouped
  /// in pairs — both the current 10-digit and legacy 8-digit formats; any other
  /// country (or unexpected length) is returned as-is.
  static String formatPhoneNumber(String phone) {
    final cleaned = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleaned.startsWith('+225')) {
      final digits = cleaned.substring(4); // strip +225
      if (digits.length == 10 || digits.length == 8) {
        final groups = <String>[];
        for (var i = 0; i < digits.length; i += 2) {
          groups.add(digits.substring(i, i + 2));
        }
        return '+225 ${groups.join(' ')}';
      }
    }
    return phone; // other country / unexpected length → as-is
  }

  /// Format currency for display: "15 000 FCFA". XOF and XAF (the two CFA
  /// francs) both read « FCFA » — the colloquial name across the zone
  /// (docs/modules/multi-pays.md §4); any other ISO code renders as itself.
  /// Null (unthreaded/pre-MP1 payloads) falls back to XOF HERE — the one
  /// designated seam — so call sites pass carriers straight through.
  ///
  /// **Exactly one separator before the unit, and a plain one.** This used
  /// `NumberFormat.currency(symbol: '')`, whose French pattern (`#,##0.00 ¤`)
  /// leaves a U+00A0 where the symbol would be; the code then added its own
  /// space, so every price in both apps read « 180 000  FCFA », two
  /// separators wide (docs/design/amounts-that-fit.md §1.3). The plain space
  /// is deliberate too: the thousands separator is glue (U+202F), so that
  /// space is the only place a narrow tile may break an amount —
  /// « 180 000 » / « FCFA ».
  static String formatCurrency(double amount, {String? currency}) =>
      '${_wholeAmount(amount)} ${_unit(currency)}';

  /// « 180 000 »: whole francs, French grouping, no unit.
  static String _wholeAmount(double amount) =>
      NumberFormat('#,##0', 'fr_FR').format(amount);

  static String _unit(String? currency) {
    final code = currency ?? 'XOF';
    return (code == 'XOF' || code == 'XAF') ? 'FCFA' : code;
  }

  /// A salon rating for display: « 4,8 » — French decimal COMMA, one decimal
  /// (docs/design/salon-rating-new-and-visits-card.md). Every site used to
  /// print `toStringAsFixed(1)`, the anglophone « 4.8 », on a French product;
  /// the web fixed the same in B6 (`ratingFr`).
  static String formatRating(double rating) =>
      NumberFormat('0.0', 'fr_FR').format(rating);

  /// Format a price as a single value or a range:
  /// "15 000 FCFA" or "15 000 – 25 000 FCFA".
  static String formatPriceRange(double min, double? max, {String? currency}) {
    if (max == null || max <= min) {
      return formatCurrency(min, currency: currency);
    }
    // The unit once, as the line above and the web's `priceRange` always
    // said; this printed « 15 000 FCFA – 25 000 FCFA ».
    return '${_wholeAmount(min)} – ${formatCurrency(max, currency: currency)}';
  }

  /// Format date: « lundi 15 janvier 2024 ».
  ///
  /// **Lowercase.** French does not capitalise weekday or month names, so the
  /// code was right and this docstring — which said « Lundi » — was wrong, for
  /// the helper's whole life. Found by A14b writing the first test it has ever
  /// had, which is the argument for having written it.
  ///
  /// *(An earlier draft of this note said "for three years". `formatters.dart`
  /// entered the repo at `75a28d8`, about five and a half weeks earlier — the
  /// number was invented, in a correction about an invented claim.)*
  ///
  /// It is now **every day cell's accessibility label** in the house calendar
  /// (`myweli_month_grid.dart`), so what it returns is what a screen-reader user
  /// hears.
  static String formatDate(DateTime date) {
    return DateFormat('EEEE d MMMM yyyy', 'fr_FR').format(date);
  }

  /// A date without its weekday: « 13 novembre 2026 » — the website's
  /// `formatDateFr`, for a sentence that names a day already past (« Demande
  /// envoyée le 13 novembre 2026 », B0.18 decision 136 item 6), where the
  /// weekday [formatDate] adds says nothing the reader needs.
  static String formatDayMonthYear(DateTime date) {
    return DateFormat('d MMMM yyyy', 'fr_FR').format(date);
  }

  /// A compact date for a narrow slot: « 13 oct. 2026 » — every break falls
  /// BETWEEN words, so a quarter-width tile wraps it as « 13 oct. / 2026 »
  /// where [formatDate]'s « mardi 13 octobre 2026 » broke as « dimanch / e »
  /// and the padded « 13/10/2026 » is one unbreakable token
  /// (docs/design/pro-screenshot-shoot-fixes.md §2.1).
  static String formatDateCompact(DateTime date) {
    return DateFormat('d MMM y', 'fr_FR').format(date);
  }

  /// Format date short: « 15/01/2024 » — **day first**, both parts padded.
  ///
  /// Day-first is not cosmetic: `03/11/2026` is a different date to a French
  /// reader than to an English one, which is what §21 row 29 was about on the
  /// input side.
  static String formatDateShort(DateTime date) {
    return DateFormat('dd/MM/yyyy', 'fr_FR').format(date);
  }

  /// The narrow weekday initials, **Monday first** — « L M M J V S D ».
  ///
  /// §17: a French calendar starts on Monday, and `french_test.dart` asserts
  /// `firstDayOfWeekIndex == 1` under the reason *"structural, not a string"*.
  ///
  /// It lives here because a calendar widget may not build its own — the
  /// `salon_time_pin_test.dart` pin keeps every `DateFormat(` in this file, so
  /// that a French app cannot grow an English label in a corner nobody reads.
  ///
  /// The reference week is a fixed Monday (2026-01-05). It is used to *name*
  /// the weekdays and never to mean a date, so no clock is involved and the
  /// §18 salon-time rule does not apply.
  static List<String> weekdayInitials() {
    final monday = DateTime.utc(2026, 1, 5);
    final narrow = DateFormat('EEEEE', kAppLocale);
    return List<String>.generate(
      7,
      (i) => narrow.format(monday.add(Duration(days: i))),
    );
  }

  /// Format month + year: « juin 2026 ».
  static String formatMonthYear(DateTime date) {
    return DateFormat('MMMM yyyy', 'fr_FR').format(date);
  }

  /// Format time: "14:30"
  static String formatTime(DateTime time) {
    return DateFormat('HH:mm', 'fr_FR').format(time);
  }

  /// « 14:30 » from an hour and a minute, with no date and no clock (A14b).
  ///
  /// [formatTime] needs a `DateTime`, and a wall-clock time the user is *picking*
  /// has no date yet — inventing one to format it is how `DateTime(2000, 1, 1,
  /// h, m)` ends up in a widget. This takes the two numbers.
  ///
  /// It lives here because it is the **third** spelling of one job:
  /// `weekly_hours_editor.dart` had a private `_fmt` doing exactly this with two
  /// `padLeft`s, and `formatTimeShort` renders the other house style («&nbsp;9h00&nbsp;»).
  /// A13 found four spellings of the plural rule coexisting and disagreeing at
  /// one value; two spellings of zero-padding is the same shape, earlier.
  ///
  /// 24-hour, always, with no AM/PM branch — `french_test.dart` asserts fr
  /// resolves to `TimeOfDayFormat.HH_colon_mm`, and §18's salon clock is the
  /// only clock this app displays.
  static String formatHourMinute(int hour, int minute) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// Format date and time: « lundi 15 janvier 2024 à 14:30 » — lowercase, for
  /// [formatDate]'s reason. The first pass at that correction fixed the
  /// docstring 69 lines above and left this one saying « Lundi », which is the
  /// same defect surviving in the same file.
  static String formatDateTime(DateTime dateTime) {
    return '${formatDate(dateTime)} à ${formatTime(dateTime)}';
  }

  /// Format duration: "30 min" or "1h 30min"
  static String formatDuration(int minutes) {
    if (minutes < 60) {
      return '$minutes min';
    }
    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;
    if (remainingMinutes == 0) {
      return '${hours}h';
    }
    return '${hours}h ${remainingMinutes}min';
  }

  /// Relative time in French: « À l’instant », « il y a 5 min », « il y a 2 h »,
  /// "Hier", "il y a 3 j", otherwise a short date. Pass [now] for testing.
  ///
  /// Two of those phrases stand alone with a capital. Set [midSentence] when
  /// the result follows other words — the clients list wrote « dernière À
  /// l’instant » and « dernière Hier ».
  ///
  /// **Each phrase is drawn whole**, its spaces no-break (SYSTEM.md §13.3): it
  /// stands in for a date, and a date never breaks. With plain spaces the
  /// client list drew « dernière il y a 25 » / « min » at the default size on
  /// a 360 dp phone (docs/design/app-count-noun-glue.md §2.1).
  static String formatRelative(
    DateTime time, {
    DateTime? now,
    bool midSentence = false,
  }) {
    final ref = now ?? AppClock.now();
    final diff = ref.difference(time);
    if (diff.inMinutes < 1) {
      return _whole(midSentence ? 'à l’instant' : 'À l’instant');
    }
    if (diff.inMinutes < 60) return _whole('il y a ${diff.inMinutes} min');
    if (diff.inHours < 24) return _whole('il y a ${diff.inHours} h');
    if (diff.inDays == 1) return midSentence ? 'hier' : 'Hier';
    if (diff.inDays < 7) return _whole('il y a ${diff.inDays} j');
    return formatDateShort(time);
  }

  /// Format time for display (e.g. "9h00", "18h30")
  static String formatTimeShort(DateTime time) {
    final h = time.hour;
    final m = time.minute;
    if (m == 0) return '${h}h00';
    return '${h}h${m.toString().padLeft(2, '0')}';
  }

  // ── Revenue analytics (docs/design/pro-revenue-analytics.md §4) ──────────
  //
  // Calendar days of the salon (`DateTime.utc(y, m, d)`, never an instant):
  // the server resolves every period, these only name its dates.

  /// « 1er » for the first of a month, else the number — French typography.
  static String _dayOrdinal(DateTime d) => d.day == 1 ? '1er' : '${d.day}';

  /// « 4 nov. » · « 1er nov. » — a chart's date, a range's end.
  static String formatDayMonthShort(DateTime d) =>
      '${_dayOrdinal(d)} ${DateFormat('MMM', kAppLocale).format(d)}';

  /// « mar. 4 nov. » — the chart's selected day.
  static String formatWeekdayDayMonthShort(DateTime d) =>
      '${DateFormat('EEE', kAppLocale).format(d)} ${formatDayMonthShort(d)}';

  /// « Mardi 25 novembre » — a « Jour » period's title; the year is added
  /// when it is not [currentYear] (« Lundi 24 novembre 2025 »).
  static String formatPeriodDay(DateTime d, {required int currentYear}) {
    final text =
        '${DateFormat('EEEE', kAppLocale).format(d)} ${_dayOrdinal(d)} '
        '${DateFormat('MMMM', kAppLocale).format(d)}'
        '${d.year == currentYear ? '' : ' ${d.year}'}';
    return capitalized(text);
  }

  /// « nov. » — a month bucket's name under the chart.
  static String formatMonthShort(DateTime d) =>
      DateFormat('MMM', kAppLocale).format(d);

  /// A range of days, the year always said once at the end:
  /// « 25 nov. 2026 » · « 24 – 30 nov. 2026 » · « 3 oct. – 25 nov. 2026 » ·
  /// « 29 déc. 2025 – 4 janv. 2026 ». Breaks fall between words only (a
  /// narrow tile wraps it, never inside a number).
  static String formatDayRange(DateTime from, DateTime to) {
    final sameDay =
        from.year == to.year && from.month == to.month && from.day == to.day;
    if (sameDay) return '${formatDayMonthShort(to)} ${to.year}';
    if (from.year != to.year) {
      return '${formatDayMonthShort(from)} ${from.year} – '
          '${formatDayMonthShort(to)} ${to.year}';
    }
    final start = from.month == to.month
        ? _dayOrdinal(from)
        : formatDayMonthShort(from);
    return '$start – ${formatDayMonthShort(to)} ${to.year}';
  }

  /// The first letter in capitals — a title that starts with a month or a
  /// weekday (« Novembre 2026 »), which French writes in lower case
  /// mid-sentence.
  static String capitalized(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

  /// « 5,9 % » — a ratio (0–1) as a French percentage: decimal comma, and the
  /// narrow no-break space (U+202F) before « % » that keeps the sign on the
  /// number's line.
  static String formatPercent(double ratio, {int decimals = 0}) {
    final pattern = decimals == 0 ? '0' : '0.${'0' * decimals}';
    return '${NumberFormat(pattern, kAppLocale).format(ratio * 100)} %';
  }

  /// « 1,2 » — a number with one decimal, French comma (a delta in points).
  static String formatOneDecimal(double value) =>
      NumberFormat('0.0', kAppLocale).format(value);

  /// An e-mail address with the places it may break marked (SYSTEM.md §13.3):
  /// U+200B, the zero-width space, **before its « @ » and before each « . » of
  /// its name part**. The engine draws nothing there and breaks there, rather
  /// than wherever the line runs out: « aminata.kone » / « @exemple.ci », not
  /// « aminata.kone@exem » / « ple.ci » (360 dp at 200 %, where a line holds
  /// about 18 characters — fewer than most real addresses).
  ///
  /// **Never before a « . » of the domain.** The engine fills each line
  /// greedily, so a mark there orphans the domain's end: « koffi.yao@gmail » /
  /// « .com » (measured 2026-11-27). A piece longer than a line by itself —
  /// a name of 18-odd letters with no dot — still breaks inside: no layout has
  /// more width, and §13.3 forbids a smaller font.
  ///
  /// **For drawing only.** A screen reader must hear the address without the
  /// marks (give the `Text` a `semanticsLabel`), and nothing typed, compared
  /// or sent may carry them.
  static String breakableEmail(String address) {
    final at = address.lastIndexOf('@');
    if (at <= 0) return address;
    final name = address.substring(0, at).replaceAll('.', '$_breakHere.');
    return '$name$_breakHere${address.substring(at)}';
  }

  /// U+200B, ZERO WIDTH SPACE: a break opportunity that draws nothing
  /// (UAX #14 LB8).
  static const String _breakHere = '\u200B';
}
