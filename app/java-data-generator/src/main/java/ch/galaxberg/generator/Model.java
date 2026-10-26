package ch.galaxberg.generator;

import java.time.OffsetDateTime;

/** In-memory entities that later stages of the generator refer to. */
final class Model {

    private Model() {
    }

    /** @param quality 0..1, hidden "truth" that drives delivery speed and return rates */
    record Seller(int id, String name, String cantonCode, boolean firstParty, int commissionPermille,
                  String joinedOn, double quality) {
    }

    record Product(int id, String sku, String name, String brand, ReferenceData.Category category, Seller seller,
                   long listPriceRappen, double weightKg, OffsetDateTime createdAt, boolean active, double popularity) {
    }

    /** @param activity hidden purchase propensity; not exported */
    record Customer(int id, String firstName, String lastName, String email, String language, String street,
                    ReferenceData.Town town, ReferenceData.Canton canton, int birthYear, boolean marketingOptIn,
                    OffsetDateTime createdAt, double activity) {
    }
}
