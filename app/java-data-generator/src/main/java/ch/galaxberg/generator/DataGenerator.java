package ch.galaxberg.generator;

import ch.galaxberg.generator.CatalogGenerator.Catalog;
import ch.galaxberg.generator.Model.Customer;
import ch.galaxberg.generator.Model.Product;
import ch.galaxberg.generator.Model.Seller;
import ch.galaxberg.generator.ReferenceData.Canton;
import ch.galaxberg.generator.ReferenceData.Category;
import ch.galaxberg.generator.ReferenceData.TopCategory;
import ch.galaxberg.generator.ReferenceData.Warehouse;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.SplittableRandom;
import java.util.stream.Collectors;

/**
 * Orchestrates generation and writes one CSV per table plus {@code manifest.json}.
 *
 * Determinism: every stage draws from its own {@link SplittableRandom} derived from the seed, and
 * all floating-point maths uses {@link StrictMath}, so output is identical on every JVM and OS.
 */
public final class DataGenerator {

    public static final String VERSION = "1.0.0";

    private final GeneratorConfig config;

    public DataGenerator(GeneratorConfig config) {
        this.config = config;
    }

    private SplittableRandom stream(int stage) {
        return new SplittableRandom(config.seed() * 0x9E3779B97F4A7C15L + stage);
    }

    public Map<String, Long> run() throws IOException {
        Path out = config.outDir();
        Files.createDirectories(out);
        Files.deleteIfExists(out.resolve("manifest.json")); // the manifest marks a complete dataset
        Map<String, Long> counts = new LinkedHashMap<>();

        try (var w = new CsvWriter(out.resolve("cantons.csv"),
                "canton_code", "name", "language_region", "is_multilingual", "population")) {
            for (Canton c : ReferenceData.CANTONS) {
                w.row(c.code(), c.name(), c.languageRegion(), c.multilingual(), c.populationK() * 1000);
            }
            counts.put("cantons", w.rows());
        }

        try (var w = new CsvWriter(out.resolve("warehouses.csv"),
                "warehouse_code", "name", "city", "postal_code", "canton_code")) {
            for (Warehouse wh : ReferenceData.WAREHOUSES) {
                w.row(wh.code(), wh.name(), wh.city(), wh.postalCode(), wh.cantonCode());
            }
            counts.put("warehouses", w.rows());
        }

        try (var w = new CsvWriter(out.resolve("categories.csv"),
                "category_id", "parent_category_id", "name", "slug", "default_vat_rate", "is_bulky")) {
            for (TopCategory t : ReferenceData.TOP_CATEGORIES) w.row(t.id(), null, t.name(), t.slug(), null, false);
            for (Category c : ReferenceData.CATEGORIES) {
                w.row(c.id(), c.parentId(), c.name(), c.slug(), Money.formatVatRate(c.vatTenthsPercent()), c.bulky());
            }
            counts.put("categories", w.rows());
        }

        Catalog catalog = new CatalogGenerator(config, stream(1)).generate();
        try (var w = new CsvWriter(out.resolve("sellers.csv"),
                "seller_id", "name", "canton_code", "is_first_party", "commission_rate", "joined_on")) {
            for (Seller s : catalog.sellers) {
                w.row(s.id(), s.name(), s.cantonCode(), s.firstParty(), String.format(Locale.ROOT, "%.3f", s.commissionPermille() / 1000.0), s.joinedOn());
            }
            counts.put("sellers", w.rows());
        }
        try (var w = new CsvWriter(out.resolve("products.csv"),
                "product_id", "sku", "name", "brand", "category_id", "seller_id", "list_price_chf", "vat_rate",
                "weight_kg", "is_active", "created_at")) {
            for (Product p : catalog.products) {
                w.row(p.id(), p.sku(), p.name(), p.brand(), p.category().id(), p.seller().id(),
                        Money.format(p.listPriceRappen()), Money.formatVatRate(p.category().vatTenthsPercent()),
                        String.format(Locale.ROOT, "%.2f", p.weightKg()), p.active(), OrderGenerator.fmt(p.createdAt()));
            }
            counts.put("products", w.rows());
        }

        List<Customer> customers = new CustomerGenerator(config, stream(2)).generate();
        try (var w = new CsvWriter(out.resolve("customers.csv"),
                "customer_id", "first_name", "last_name", "email", "preferred_language", "street", "postal_code",
                "city", "canton_code", "birth_year", "marketing_opt_in", "created_at")) {
            for (Customer c : customers) {
                w.row(c.id(), c.firstName(), c.lastName(), c.email(), c.language(), c.street(), c.town().postalCode(),
                        c.town().city(), c.canton().code(), c.birthYear(), c.marketingOptIn(), OrderGenerator.fmt(c.createdAt()));
            }
            counts.put("customers", w.rows());
        }

        try (var orders = new CsvWriter(out.resolve("orders.csv"),
                "order_id", "customer_id", "order_ts", "status", "channel", "promo_code", "shipping_street",
                "shipping_postal_code", "shipping_city", "shipping_canton", "items_subtotal_chf", "discount_chf",
                "shipping_fee_chf", "vat_chf", "total_chf", "currency", "shipped_at", "delivered_at", "updated_at");
             var items = new CsvWriter(out.resolve("order_items.csv"),
                     "order_item_id", "order_id", "line_number", "product_id", "seller_id", "quantity",
                     "unit_price_chf", "discount_chf", "line_total_chf", "vat_rate", "vat_chf");
             var payments = new CsvWriter(out.resolve("payments.csv"),
                     "payment_id", "order_id", "method", "amount_chf", "status", "created_at", "captured_at", "updated_at");
             var returns = new CsvWriter(out.resolve("returns.csv"),
                     "return_id", "order_item_id", "order_id", "requested_at", "quantity", "reason", "status",
                     "refund_chf", "refunded_at", "updated_at")) {
            new OrderGenerator(config, catalog, customers, stream(3)).generate(orders, items, payments, returns);
            counts.put("orders", orders.rows());
            counts.put("order_items", items.rows());
            counts.put("payments", payments.rows());
            counts.put("returns", returns.rows());
        }

        try (var w = new CsvWriter(out.resolve("inventory.csv"),
                "product_id", "warehouse_code", "quantity_on_hand", "quantity_reserved", "reorder_level", "updated_at")) {
            new InventoryGenerator(config, catalog, stream(4)).generate(w);
            counts.put("inventory", w.rows());
        }

        writeManifest(out, counts);
        return counts;
    }

    private void writeManifest(Path out, Map<String, Long> counts) throws IOException {
        String rows = counts.entrySet().stream()
                .map(e -> "    \"%s\": %d".formatted(e.getKey(), e.getValue()))
                .collect(Collectors.joining(",\n"));
        String json = """
                {
                  "generator_version": "%s",
                  "size": "%s",
                  "seed": %d,
                  "start_date": "%s",
                  "end_date": "%s",
                  "row_counts": {
                %s
                  }
                }
                """.formatted(VERSION, config.sizeLabel(), config.seed(), config.startDate(), config.endDate(), rows);
        Files.writeString(out.resolve("manifest.json"), json, StandardCharsets.UTF_8);
    }
}
