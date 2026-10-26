package ch.galaxberg.generator;

import ch.galaxberg.generator.CatalogGenerator.Catalog;
import ch.galaxberg.generator.Model.Product;

import java.time.OffsetDateTime;
import java.util.SplittableRandom;

/** Current stock snapshot per product and warehouse, as of the end date. */
final class InventoryGenerator {

    private final GeneratorConfig config;
    private final Catalog catalog;
    private final SplittableRandom rng;

    InventoryGenerator(GeneratorConfig config, Catalog catalog, SplittableRandom rng) {
        this.config = config;
        this.catalog = catalog;
        this.rng = rng;
    }

    void generate(CsvWriter out) {
        OffsetDateTime asOf = config.endDate().atTime(23, 59, 59).atZone(CatalogGenerator.ZURICH).toOffsetDateTime();
        double maxPopularity = catalog.products.stream().mapToDouble(Product::popularity).max().orElse(1);
        for (Product p : catalog.products) {
            double relative = p.popularity() / maxPopularity;
            for (var wh : ReferenceData.WAREHOUSES) {
                // Every product is stocked in the main warehouse; regional hubs carry popular items.
                double stockedProbability = switch (wh.code()) {
                    case "WOH" -> 1.0;
                    case "ECU" -> 0.35 + 0.5 * StrictMath.sqrt(relative);
                    default -> 0.15 + 0.4 * StrictMath.sqrt(relative);
                };
                if (rng.nextDouble() >= stockedProbability) continue;
                double regional = wh.code().equals("WOH") ? 1.0 : 0.35;
                double bulky = p.category().bulky() ? 0.2 : 1.0;
                int onHand = rng.nextDouble() < 0.04 ? 0
                        : (int) ((5 + 400 * StrictMath.sqrt(relative)) * (0.3 + rng.nextDouble() * 1.2) * regional * bulky);
                int reserved = onHand > 0 && rng.nextDouble() < 0.3 ? rng.nextInt(Math.min(onHand, 8) + 1) : 0;
                int reorderLevel = 5 + rng.nextInt(21);
                OffsetDateTime updatedAt = asOf.minusMinutes(rng.nextInt(72 * 60));
                out.row(p.id(), wh.code(), onHand, reserved, reorderLevel, OrderGenerator.fmt(updatedAt));
            }
        }
    }
}
