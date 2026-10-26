package ch.galaxberg.generator;

import ch.galaxberg.generator.Model.Product;
import ch.galaxberg.generator.Model.Seller;
import ch.galaxberg.generator.ReferenceData.Canton;
import ch.galaxberg.generator.ReferenceData.Category;

import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.SplittableRandom;

/** Generates sellers and products, and provides popularity-weighted product sampling. */
final class CatalogGenerator {

    static final ZoneId ZURICH = ZoneId.of("Europe/Zurich");
    /** Share of products sold by Galaxberg itself (first party) rather than marketplace partners. */
    private static final double FIRST_PARTY_SHARE = 0.45;

    /** Products grouped by leaf category (same order as {@link ReferenceData#CATEGORIES}). */
    static final class Catalog {
        final List<Seller> sellers;
        final List<Product> products;
        private final List<List<Product>> byCategory;
        private final List<WeightedIndex> samplers;

        Catalog(List<Seller> sellers, List<Product> products, List<List<Product>> byCategory) {
            this.sellers = sellers;
            this.products = products;
            this.byCategory = byCategory;
            this.samplers = new ArrayList<>();
            for (List<Product> list : byCategory) {
                double[] w = new double[list.size()];
                for (int i = 0; i < w.length; i++) w[i] = list.get(i).popularity();
                samplers.add(new WeightedIndex(w));
            }
        }

        Product sample(int categoryIndex, SplittableRandom rng) {
            return byCategory.get(categoryIndex).get(samplers.get(categoryIndex).sample(rng));
        }
    }

    private final GeneratorConfig config;
    private final SplittableRandom rng;

    CatalogGenerator(GeneratorConfig config, SplittableRandom rng) {
        this.config = config;
        this.rng = rng;
    }

    Catalog generate() {
        List<Seller> sellers = generateSellers();
        List<Category> categories = ReferenceData.CATEGORIES;

        // Products per category ~ popularity^0.6 (popular categories have broader assortments), min 3 each.
        double[] share = new double[categories.size()];
        for (int i = 0; i < share.length; i++) share[i] = StrictMath.pow(categories.get(i).popularity(), 0.6);
        int[] counts = allocate(config.products() - 3 * categories.size(), share);
        for (int i = 0; i < counts.length; i++) counts[i] += 3;

        // Larger marketplace partners list more products (Zipf-like).
        double[] partnerWeights = new double[sellers.size() - 1];
        for (int i = 0; i < partnerWeights.length; i++) partnerWeights[i] = 1.0 / StrictMath.pow(i + 1, 0.8);
        WeightedIndex partnerIndex = new WeightedIndex(partnerWeights);

        List<Product> products = new ArrayList<>(config.products());
        List<List<Product>> byCategory = new ArrayList<>();
        for (int ci = 0; ci < categories.size(); ci++) {
            Category cat = categories.get(ci);
            List<String> brands = ReferenceData.topCategory(cat.parentId()).brands();
            int n = counts[ci];
            int[] rank = shuffledRanks(n);
            List<Product> list = new ArrayList<>(n);
            for (int k = 0; k < n; k++) {
                int id = products.size() + 1;
                String brand = brands.get(rng.nextInt(brands.size()));
                String series = ReferenceData.SERIES[rng.nextInt(ReferenceData.SERIES.length)];
                String model = rng.nextDouble() < 0.5 ? String.valueOf(2 + rng.nextInt(18))
                        : (char) ('A' + rng.nextInt(6)) + String.valueOf(1 + rng.nextInt(9));
                String name = brand + " " + series + " " + model + " " + cat.productNoun();
                long price = listPrice(cat);
                double kg = Math.round((cat.minKg() + rng.nextDouble() * (cat.maxKg() - cat.minKg())) * 100) / 100.0;
                var createdAt = randomDate(LocalDate.of(2021, 1, 1), config.startDate().minusDays(1))
                        .atTime(LocalTime.ofSecondOfDay(rng.nextInt(86_400))).atZone(ZURICH).toOffsetDateTime();
                boolean active = rng.nextDouble() < 0.96;
                Seller seller = rng.nextDouble() < FIRST_PARTY_SHARE ? sellers.get(0) : sellers.get(1 + partnerIndex.sample(rng));
                // Bestsellers: Zipf over a random rank, cheaper items slightly more popular, discontinued items rare.
                double popularity = 1.0 / StrictMath.pow(rank[k], 1.07)
                        * StrictMath.pow((double) price / (cat.minPriceChf() * 100L), -0.25)
                        * (active ? 1.0 : 0.05);
                Product p = new Product(id, "GB-%d-%06d".formatted(cat.id(), id), name, brand, cat, seller,
                        price, kg, createdAt, active, popularity);
                products.add(p);
                list.add(p);
            }
            byCategory.add(list);
        }
        return new Catalog(sellers, products, byCategory);
    }

    private List<Seller> generateSellers() {
        List<Seller> sellers = new ArrayList<>(config.sellers());
        sellers.add(new Seller(1, "Galaxberg AG", "ZH", true, 0, "2015-03-01", 0.95));
        WeightedIndex cantonIndex = cantonByPopulation();
        Set<String> names = new HashSet<>();
        names.add("Galaxberg AG");
        for (int id = 2; id <= config.sellers(); id++) {
            Canton canton = ReferenceData.CANTONS.get(cantonIndex.sample(rng));
            String lang = canton.languageRegion();
            String[] parts = ReferenceData.sellerNameParts(lang);
            String part = parts[rng.nextInt(parts.length)];
            String trade = ReferenceData.SELLER_TRADES[rng.nextInt(ReferenceData.SELLER_TRADES.length)];
            String legal = ReferenceData.legalForm(lang, rng.nextInt(2));
            String name = part + " " + trade + " " + legal;
            if (!names.add(name)) {
                name = part + " " + trade + " " + canton.code() + " " + legal;
                if (!names.add(name)) {
                    name = part + " " + trade + " " + id + " " + legal;
                    names.add(name);
                }
            }
            int commission = 80 + rng.nextInt(71); // 8.0 % .. 15.0 %
            String joined = randomDate(LocalDate.of(2016, 1, 1), config.startDate().minusDays(1)).toString();
            double quality = 0.55 + 0.45 * StrictMath.pow(rng.nextDouble(), 0.6);
            sellers.add(new Seller(id, name, canton.code(), false, commission, joined, quality));
        }
        return sellers;
    }

    /** Swiss-style price points: 49.90, 199.00, 1249.00. */
    private long listPrice(Category cat) {
        double lo = StrictMath.log(cat.minPriceChf()), hi = StrictMath.log(cat.maxPriceChf());
        double chf = StrictMath.exp(lo + rng.nextDouble() * (hi - lo));
        long rappen;
        if (chf < 100) rappen = (long) chf * 100 + 90;
        else if (chf < 1000) rappen = (StrictMath.round(chf / 10) * 10 - 1) * 100;
        else rappen = (StrictMath.round(chf / 50) * 50 - 1) * 100;
        return Math.max(rappen, cat.minPriceChf() * 100L - 10);
    }

    private int[] shuffledRanks(int n) {
        int[] ranks = new int[n];
        for (int i = 0; i < n; i++) ranks[i] = i + 1;
        for (int i = n - 1; i > 0; i--) {
            int j = rng.nextInt(i + 1);
            int t = ranks[i];
            ranks[i] = ranks[j];
            ranks[j] = t;
        }
        return ranks;
    }

    private LocalDate randomDate(LocalDate from, LocalDate to) {
        long days = to.toEpochDay() - from.toEpochDay();
        return from.plusDays(days <= 0 ? 0 : rng.nextLong(days + 1));
    }

    static WeightedIndex cantonByPopulation() {
        double[] w = new double[ReferenceData.CANTONS.size()];
        for (int i = 0; i < w.length; i++) w[i] = ReferenceData.CANTONS.get(i).populationK();
        return new WeightedIndex(w);
    }

    /** Splits {@code total} into integer parts proportional to {@code weights} (largest remainder method). */
    static int[] allocate(long total, double[] weights) {
        double sum = 0;
        for (double w : weights) sum += w;
        int[] result = new int[weights.length];
        double[] remainder = new double[weights.length];
        long assigned = 0;
        for (int i = 0; i < weights.length; i++) {
            double exact = total * weights[i] / sum;
            result[i] = (int) exact;
            remainder[i] = exact - result[i];
            assigned += result[i];
        }
        while (assigned < total) {
            int best = 0;
            for (int i = 1; i < remainder.length; i++) if (remainder[i] > remainder[best]) best = i;
            result[best]++;
            remainder[best] = -1;
            assigned++;
        }
        return result;
    }
}
