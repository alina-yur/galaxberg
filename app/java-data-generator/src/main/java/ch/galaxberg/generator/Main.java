package ch.galaxberg.generator;

import java.io.IOException;

/** CLI entry point. See {@link GeneratorConfig#USAGE}. */
public final class Main {

    public static void main(String[] args) throws IOException {
        GeneratorConfig config;
        try {
            config = GeneratorConfig.fromArgs(args);
        } catch (IllegalArgumentException e) {
            System.err.println("error: " + e.getMessage());
            System.err.println();
            System.err.println(GeneratorConfig.USAGE);
            System.exit(2);
            return;
        }
        if (config == null) {
            System.out.println(GeneratorConfig.USAGE);
            return;
        }

        System.out.printf("Generating Galaxberg dataset: size=%s seed=%d customers=%,d products=%,d sellers=%,d orders=%,d%n",
                config.sizeLabel(), config.seed(), config.customers(), config.products(), config.sellers(), config.orders());
        long started = System.nanoTime();
        var counts = new DataGenerator(config).run();
        long millis = (System.nanoTime() - started) / 1_000_000;

        counts.forEach((table, rows) -> System.out.printf("  %-12s %,12d rows%n", table, rows));
        System.out.printf("Wrote CSV files to %s in %.1f s%n", config.outDir().toAbsolutePath(), millis / 1000.0);
    }
}
