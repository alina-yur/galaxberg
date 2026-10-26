package ch.galaxberg.generator;

import ch.galaxberg.generator.Model.Customer;
import ch.galaxberg.generator.ReferenceData.Canton;
import ch.galaxberg.generator.ReferenceData.Town;

import java.text.Normalizer;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.SplittableRandom;

/** Generates synthetic customers spread across cantons by population. IDs follow sign-up order. */
final class CustomerGenerator {

    /** Purchase-propensity segments: share of customers and relative order frequency. */
    private static final double[] SEGMENT_SHARE = {0.40, 0.35, 0.18, 0.07};
    private static final double[] SEGMENT_ACTIVITY = {0.08, 1.0, 3.5, 12.0};

    private final GeneratorConfig config;
    private final SplittableRandom rng;

    CustomerGenerator(GeneratorConfig config, SplittableRandom rng) {
        this.config = config;
        this.rng = rng;
    }

    private record Draft(String firstName, String lastName, String language, String street, Town town, Canton canton,
                         int birthYear, boolean optIn, OffsetDateTime createdAt, double activity) {
    }

    List<Customer> generate() {
        WeightedIndex cantonIndex = CatalogGenerator.cantonByPopulation();
        WeightedIndex segmentIndex = new WeightedIndex(SEGMENT_SHARE);
        long earlyFrom = LocalDateTime.of(2018, 1, 1, 0, 0).toEpochSecond(ZoneOffset.UTC);
        long periodFrom = config.startDate().atStartOfDay().toEpochSecond(ZoneOffset.UTC);
        long periodTo = config.endDate().minusDays(14).atStartOfDay().toEpochSecond(ZoneOffset.UTC);

        List<Draft> drafts = new ArrayList<>(config.customers());
        for (int i = 0; i < config.customers(); i++) {
            Canton canton = ReferenceData.CANTONS.get(cantonIndex.sample(rng));
            List<Town> towns = ReferenceData.TOWNS.stream().filter(t -> t.cantonCode().equals(canton.code())).toList();
            Town town = towns.get(rng.nextInt(towns.size()));
            String language = town.altLanguage() != null && rng.nextDouble() < town.altShare() ? town.altLanguage() : town.language();
            if (rng.nextDouble() < 0.04) language = "en";
            String[] first = ReferenceData.firstNames(language);
            String[] last = ReferenceData.lastNames(language);
            String[] streets = ReferenceData.streets(town.language());
            String street = streets[rng.nextInt(streets.length)] + " " + (1 + rng.nextInt(120));
            int birthYear = 1950 + (int) Math.round((rng.nextDouble() + rng.nextDouble()) / 2 * 56);
            boolean optIn = rng.nextDouble() < 0.45;
            // 65 % signed up before the order period, 35 % during it.
            long epoch = rng.nextDouble() < 0.65
                    ? earlyFrom + rng.nextLong(periodFrom - earlyFrom)
                    : periodFrom + rng.nextLong(Math.max(1, periodTo - periodFrom));
            OffsetDateTime createdAt = LocalDateTime.ofEpochSecond(epoch, 0, ZoneOffset.UTC)
                    .atZone(CatalogGenerator.ZURICH).toOffsetDateTime();
            double activity = SEGMENT_ACTIVITY[segmentIndex.sample(rng)];
            drafts.add(new Draft(first[rng.nextInt(first.length)], last[rng.nextInt(last.length)], language, street,
                    town, canton, birthYear, optIn, createdAt, activity));
        }

        drafts.sort(Comparator.comparing(Draft::createdAt));
        List<Customer> customers = new ArrayList<>(drafts.size());
        for (int i = 0; i < drafts.size(); i++) {
            Draft d = drafts.get(i);
            int id = i + 1;
            String email = asciiSlug(d.firstName()) + "." + asciiSlug(d.lastName()) + "." + id + "@example.com";
            customers.add(new Customer(id, d.firstName(), d.lastName(), email, d.language(), d.street(), d.town(),
                    d.canton(), d.birthYear(), d.optIn(), d.createdAt(), d.activity()));
        }
        return customers;
    }

    /** "Müller" -> "muller", "Théo" -> "theo". */
    static String asciiSlug(String s) {
        return Normalizer.normalize(s, Normalizer.Form.NFD)
                .replaceAll("\\p{M}", "")
                .toLowerCase(Locale.ROOT)
                .replaceAll("[^a-z]", "");
    }
}
