package ch.galaxberg.generator;

/**
 * Money is handled as {@code long} Rappen (1 CHF = 100 Rappen), never as double.
 * VAT rates are integers in tenths of a percent: 81 = 8.1 %.
 *
 * Swiss consumer prices are VAT-inclusive, so VAT is extracted from the gross amount:
 * {@code vat = gross * rate / (1 + rate)}.
 */
final class Money {

    private Money() {
    }

    /** VAT contained in a VAT-inclusive amount, rounded half-up to the Rappen. */
    static long vatIncluded(long grossRappen, int vatTenthsPercent) {
        long numerator = grossRappen * vatTenthsPercent;
        long denominator = 1000L + vatTenthsPercent;
        return (2 * numerator + denominator) / (2 * denominator);
    }

    /** Swiss prices are commonly rounded to 5 Rappen. */
    static long roundTo5Rappen(long rappen) {
        return ((rappen + 2) / 5) * 5;
    }

    static String format(long rappen) {
        long abs = Math.abs(rappen);
        String s = (abs / 100) + "." + (abs % 100 < 10 ? "0" : "") + (abs % 100);
        return rappen < 0 ? "-" + s : s;
    }

    static String formatVatRate(int vatTenthsPercent) {
        // 81 -> "0.081"
        return "0.0" + (vatTenthsPercent < 10 ? "0" : "") + vatTenthsPercent;
    }
}
