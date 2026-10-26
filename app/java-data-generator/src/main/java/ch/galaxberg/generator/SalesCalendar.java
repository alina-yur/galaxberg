package ch.galaxberg.generator;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.Month;
import java.time.temporal.ChronoUnit;
import java.time.temporal.TemporalAdjusters;

/** Daily demand curve: growth trend x month x weekday x shopping events (Black Friday & co.). */
final class SalesCalendar {

    enum Event { NONE, BLACK_WEEK, BLACK_FRIDAY, BLACK_WEEKEND, CYBER_MONDAY, SINGLES_DAY, CHRISTMAS_LULL }

    private static final double[] MONTH_FACTOR = {
            // Jan  Feb   Mar   Apr   May   Jun   Jul   Aug   Sep   Oct   Nov   Dec
            0.95, 0.80, 0.85, 0.85, 0.85, 0.80, 0.75, 0.80, 0.90, 1.00, 1.35, 1.60};

    /** Monday..Sunday. Shops are closed on Sundays in Switzerland, so online shopping peaks. */
    private static final double[] WEEKDAY_FACTOR = {1.05, 1.00, 1.00, 1.00, 0.95, 0.85, 1.15};

    static final double[] HOUR_WEIGHTS = {
            0.30, 0.15, 0.08, 0.05, 0.05, 0.10, 0.30, 0.60, 0.80, 0.90, 1.00, 1.10,
            1.40, 1.30, 1.00, 1.00, 1.00, 1.10, 1.30, 1.60, 1.90, 1.80, 1.20, 0.70};

    private final LocalDate start;
    private final long totalDays;

    SalesCalendar(LocalDate start, LocalDate end) {
        this.start = start;
        this.totalDays = Math.max(1, ChronoUnit.DAYS.between(start, end));
    }

    /** Black Friday is the day after the fourth Thursday of November. */
    static LocalDate blackFriday(int year) {
        LocalDate firstThursday = LocalDate.of(year, 11, 1).with(TemporalAdjusters.firstInMonth(DayOfWeek.THURSDAY));
        return firstThursday.plusWeeks(3).plusDays(1);
    }

    /** Monday before Black Friday through Cyber Monday: the discount window. */
    static boolean inBlackWeek(LocalDate d) {
        LocalDate bf = blackFriday(d.getYear());
        return !d.isBefore(bf.minusDays(4)) && !d.isAfter(bf.plusDays(3));
    }

    static Event event(LocalDate d) {
        LocalDate bf = blackFriday(d.getYear());
        if (d.equals(bf)) return Event.BLACK_FRIDAY;
        if (d.equals(bf.plusDays(1)) || d.equals(bf.plusDays(2))) return Event.BLACK_WEEKEND;
        if (d.equals(bf.plusDays(3))) return Event.CYBER_MONDAY;
        if (inBlackWeek(d)) return Event.BLACK_WEEK;
        if (d.getMonth() == Month.NOVEMBER && d.getDayOfMonth() == 11) return Event.SINGLES_DAY;
        if (d.getMonth() == Month.DECEMBER && d.getDayOfMonth() >= 24 && d.getDayOfMonth() <= 26) return Event.CHRISTMAS_LULL;
        return Event.NONE;
    }

    double dayWeight(LocalDate d) {
        // ~15 % year-over-year growth, linear over the period.
        double trend = 1.0 + 0.15 * (ChronoUnit.DAYS.between(start, d) / 365.0);
        double month = MONTH_FACTOR[d.getMonthValue() - 1];
        if (d.getMonth() == Month.DECEMBER && d.getDayOfMonth() > 22) month = 1.0; // gift deadline has passed
        double weekday = WEEKDAY_FACTOR[d.getDayOfWeek().getValue() - 1];
        double event = switch (event(d)) {
            case BLACK_FRIDAY -> 5.0;
            case BLACK_WEEKEND -> 2.3;
            case CYBER_MONDAY -> 3.0;
            case BLACK_WEEK -> d.getDayOfWeek() == DayOfWeek.THURSDAY ? 1.9 : 1.5;
            case SINGLES_DAY -> 1.7;
            case CHRISTMAS_LULL -> 0.45;
            case NONE -> 1.0;
        };
        return trend * month * weekday * event;
    }

    double[] hourWeights(LocalDate d) {
        if (event(d) != Event.BLACK_FRIDAY) return HOUR_WEIGHTS;
        double[] w = HOUR_WEIGHTS.clone();
        w[0] *= 6; // deals go live at midnight
        w[1] *= 3;
        return w;
    }

    /** Multiplier for a category's demand in a given month. */
    static double seasonFactor(ReferenceData.Season season, LocalDate d) {
        int m = d.getMonthValue();
        return switch (season) {
            case NONE -> 1.0;
            case WINTER -> new double[]{2.0, 1.4, 0.6, 0.25, 0.25, 0.25, 0.25, 0.25, 0.7, 1.6, 2.2, 2.6}[m - 1];
            case SUMMER -> new double[]{0.5, 0.7, 1.3, 1.8, 2.0, 1.9, 1.5, 1.1, 0.8, 0.6, 0.5, 0.6}[m - 1];
            case GIFT -> m == 11 ? 1.6 : m == 12 ? 2.4 : 0.85;
            case NEW_YEAR -> m == 1 ? 2.0 : m == 2 ? 1.3 : 0.9;
            case TECH_DEALS -> m == 11 ? 1.4 : m == 12 ? 1.3 : 0.9;
        };
    }
}
