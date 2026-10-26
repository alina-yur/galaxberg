package ch.galaxberg.generator;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.IOException;
import java.math.BigDecimal;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class DataGeneratorTest {

    private static final List<String> FILES = List.of("cantons", "warehouses", "categories", "sellers", "products",
            "customers", "orders", "order_items", "payments", "returns", "inventory");

    private static GeneratorConfig config(Path out, long seed) {
        return new GeneratorConfig("test", 300, 150, 8, 3_000, seed, out,
                LocalDate.of(2024, 1, 1), LocalDate.of(2025, 12, 31));
    }

    @Test
    void sameSeedProducesIdenticalFiles(@TempDir Path a, @TempDir Path b) throws Exception {
        new DataGenerator(config(a, 42)).run();
        new DataGenerator(config(b, 42)).run();
        for (String f : FILES) assertEquals(sha256(a.resolve(f + ".csv")), sha256(b.resolve(f + ".csv")), f);
    }

    @Test
    void differentSeedProducesDifferentOrders(@TempDir Path a, @TempDir Path b) throws Exception {
        new DataGenerator(config(a, 1)).run();
        new DataGenerator(config(b, 2)).run();
        assertNotEquals(sha256(a.resolve("orders.csv")), sha256(b.resolve("orders.csv")));
    }

    @Test
    void ordersAreInternallyConsistent(@TempDir Path out) throws Exception {
        Map<String, Long> counts = new DataGenerator(config(out, GeneratorConfig.DEFAULT_SEED)).run();
        assertEquals(3_000, counts.get("orders"));
        assertTrue(Files.exists(out.resolve("manifest.json")));

        // order_id -> subtotal, and sum of line totals per order
        Map<String, BigDecimal> subtotal = new HashMap<>();
        for (String[] r : rows(out, "orders")) subtotal.put(r[0], new BigDecimal(r[10]));
        Map<String, BigDecimal> lines = new HashMap<>();
        Set<String> itemIds = new HashSet<>();
        for (String[] r : rows(out, "order_items")) {
            assertTrue(subtotal.containsKey(r[1]), "item references unknown order " + r[1]);
            lines.merge(r[1], new BigDecimal(r[8]), BigDecimal::add);
            itemIds.add(r[0]);
        }
        assertEquals(subtotal.keySet(), lines.keySet(), "every order has items");
        subtotal.forEach((id, s) -> assertEquals(0, s.compareTo(lines.get(id)), "subtotal of order " + id));

        for (String[] r : rows(out, "returns")) assertTrue(itemIds.contains(r[1]), "return references unknown item");
    }

    @Test
    void vatIsExtractedFromGrossPrice() {
        assertEquals(7_49, Money.vatIncluded(100_00, 81));   // 100.00 * 0.081 / 1.081 = 7.493
        assertEquals(2_53, Money.vatIncluded(100_00, 26));   // 100.00 * 0.026 / 1.026 = 2.534
        assertEquals(2_95, Money.roundTo5Rappen(2_97));
        assertEquals("0.081", Money.formatVatRate(81));
        assertEquals("-1.05", Money.format(-1_05));
    }

    @Test
    void blackFridayDates() {
        assertEquals(LocalDate.of(2024, 11, 29), SalesCalendar.blackFriday(2024));
        assertEquals(LocalDate.of(2025, 11, 28), SalesCalendar.blackFriday(2025));
    }

    /** Our generated data never contains quoted fields, so a plain split is sufficient here. */
    private static List<String[]> rows(Path dir, String table) throws IOException {
        return Files.readAllLines(dir.resolve(table + ".csv")).stream().skip(1).map(l -> l.split(",", -1)).toList();
    }

    private static String sha256(Path file) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(file)));
    }
}
