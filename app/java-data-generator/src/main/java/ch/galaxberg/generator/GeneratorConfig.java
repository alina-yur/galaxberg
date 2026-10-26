package ch.galaxberg.generator;

import java.nio.file.Path;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.Locale;

/**
 * Generator settings. A preset {@link DatasetSize} provides defaults; individual counts can be overridden.
 * The same config (including seed) always produces byte-identical CSV output.
 */
public record GeneratorConfig(
        String sizeLabel,
        int customers,
        int products,
        int sellers,
        int orders,
        long seed,
        Path outDir,
        LocalDate startDate,
        LocalDate endDate) {

    /** Black Friday 2024. Any value works; it just has to stay fixed for reproducibility. */
    public static final long DEFAULT_SEED = 20241129L;

    public static final String USAGE = """
            Usage: java -jar galaxberg-data-generator.jar [options]

              --size small|medium|large   preset (default: medium)
                                            small : 1,000 customers,    200 products,  10,000 orders
                                            medium: 10,000 customers, 2,000 products, 100,000 orders
                                            large : 100,000 customers, 10,000 products, 2,000,000 orders
              --customers N               override customer count
              --products N                override product count (>= 100)
              --sellers N                 override seller count (>= 2)
              --orders N                  override order count
              --seed N                    random seed (default: 20241129)
              --start YYYY-MM-DD          first order date (default: 2024-01-01)
              --end YYYY-MM-DD            last order date, also the "as of" date (default: 2025-12-31)
              --out DIR                   output directory (default: data/seed)
              --help                      show this help
            """;

    public GeneratorConfig {
        if (customers < 10) throw new IllegalArgumentException("--customers must be >= 10");
        if (products < 100) throw new IllegalArgumentException("--products must be >= 100 (every category needs products)");
        if (sellers < 2) throw new IllegalArgumentException("--sellers must be >= 2 (Galaxberg itself + at least one partner)");
        if (orders < 1) throw new IllegalArgumentException("--orders must be >= 1");
        if (!startDate.isBefore(endDate)) throw new IllegalArgumentException("--start must be before --end");
    }

    /** Returns null when --help was requested. */
    public static GeneratorConfig fromArgs(String[] args) {
        DatasetSize size = DatasetSize.MEDIUM;
        Integer customers = null, products = null, sellers = null, orders = null;
        long seed = DEFAULT_SEED;
        Path out = Path.of("data/seed");
        LocalDate start = LocalDate.of(2024, 1, 1);
        LocalDate end = LocalDate.of(2025, 12, 31);

        for (int i = 0; i < args.length; i++) {
            String flag = args[i];
            if (flag.equals("--help") || flag.equals("-h")) return null;
            if (i + 1 >= args.length) throw new IllegalArgumentException("missing value for " + flag);
            String value = args[++i];
            switch (flag) {
                case "--size" -> size = DatasetSize.parse(value);
                case "--customers" -> customers = parseInt(flag, value);
                case "--products" -> products = parseInt(flag, value);
                case "--sellers" -> sellers = parseInt(flag, value);
                case "--orders" -> orders = parseInt(flag, value);
                case "--seed" -> seed = parseLong(flag, value);
                case "--start" -> start = parseDate(flag, value);
                case "--end" -> end = parseDate(flag, value);
                case "--out" -> out = Path.of(value);
                default -> throw new IllegalArgumentException("unknown option " + flag);
            }
        }
        boolean custom = customers != null || products != null || sellers != null || orders != null;
        return new GeneratorConfig(
                size.name().toLowerCase(Locale.ROOT) + (custom ? "+custom" : ""),
                customers != null ? customers : size.customers,
                products != null ? products : size.products,
                sellers != null ? sellers : size.sellers,
                orders != null ? orders : size.orders,
                seed, out, start, end);
    }

    private static int parseInt(String flag, String value) {
        try {
            return Integer.parseInt(value.replace("_", ""));
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException(flag + " expects an integer, got '" + value + "'");
        }
    }

    private static long parseLong(String flag, String value) {
        try {
            return Long.parseLong(value);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException(flag + " expects an integer, got '" + value + "'");
        }
    }

    private static LocalDate parseDate(String flag, String value) {
        try {
            return LocalDate.parse(value);
        } catch (DateTimeParseException e) {
            throw new IllegalArgumentException(flag + " expects YYYY-MM-DD, got '" + value + "'");
        }
    }

    public enum DatasetSize {
        SMALL(1_000, 200, 20, 10_000),
        MEDIUM(10_000, 2_000, 80, 100_000),
        LARGE(100_000, 10_000, 300, 2_000_000);

        final int customers, products, sellers, orders;

        DatasetSize(int customers, int products, int sellers, int orders) {
            this.customers = customers;
            this.products = products;
            this.sellers = sellers;
            this.orders = orders;
        }

        static DatasetSize parse(String value) {
            try {
                return valueOf(value.toUpperCase(Locale.ROOT));
            } catch (IllegalArgumentException e) {
                throw new IllegalArgumentException("--size must be small, medium or large, got '" + value + "'");
            }
        }
    }
}
