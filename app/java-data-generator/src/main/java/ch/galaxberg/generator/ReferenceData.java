package ch.galaxberg.generator;

import java.util.List;

/**
 * Static Swiss reference data. Canton populations are rounded (thousands, ~2023); towns and postal
 * codes are real places. Categories, brands and all people are fictional.
 */
final class ReferenceData {

    private ReferenceData() {
    }

    // ------------------------------------------------------------------ cantons and towns

    /**
     * @param languageRegion majority language: de, fr or it (bilingual cantons use their majority)
     * @param alpine         mountain canton: drives winter-sports demand
     */
    record Canton(String code, String name, String languageRegion, boolean multilingual, int populationK, boolean alpine) {
    }

    /** A town with its postal code; {@code altShare} of residents prefer {@code altLanguage}. */
    record Town(String cantonCode, String city, String postalCode, String language, String altLanguage, double altShare) {
        Town(String cantonCode, String city, String postalCode, String language) {
            this(cantonCode, city, postalCode, language, null, 0);
        }
    }

    static final List<Canton> CANTONS = List.of(
            new Canton("ZH", "Zürich", "de", false, 1580, false),
            new Canton("BE", "Bern", "de", true, 1060, true),
            new Canton("LU", "Luzern", "de", false, 430, false),
            new Canton("UR", "Uri", "de", false, 38, true),
            new Canton("SZ", "Schwyz", "de", false, 166, true),
            new Canton("OW", "Obwalden", "de", false, 39, true),
            new Canton("NW", "Nidwalden", "de", false, 44, true),
            new Canton("GL", "Glarus", "de", false, 41, true),
            new Canton("ZG", "Zug", "de", false, 131, false),
            new Canton("FR", "Fribourg", "fr", true, 336, false),
            new Canton("SO", "Solothurn", "de", false, 284, false),
            new Canton("BS", "Basel-Stadt", "de", false, 200, false),
            new Canton("BL", "Basel-Landschaft", "de", false, 293, false),
            new Canton("SH", "Schaffhausen", "de", false, 85, false),
            new Canton("AR", "Appenzell Ausserrhoden", "de", false, 56, false),
            new Canton("AI", "Appenzell Innerrhoden", "de", false, 16, true),
            new Canton("SG", "St. Gallen", "de", false, 530, false),
            new Canton("GR", "Graubünden", "de", true, 203, true),
            new Canton("AG", "Aargau", "de", false, 711, false),
            new Canton("TG", "Thurgau", "de", false, 289, false),
            new Canton("TI", "Ticino", "it", false, 357, false),
            new Canton("VD", "Vaud", "fr", false, 830, false),
            new Canton("VS", "Valais", "fr", true, 357, true),
            new Canton("NE", "Neuchâtel", "fr", false, 177, false),
            new Canton("GE", "Genève", "fr", false, 515, false),
            new Canton("JU", "Jura", "fr", false, 74, false));

    static final List<Town> TOWNS = List.of(
            new Town("ZH", "Zürich", "8001", "de"), new Town("ZH", "Zürich", "8004", "de"),
            new Town("ZH", "Zürich", "8005", "de"), new Town("ZH", "Zürich", "8032", "de"),
            new Town("ZH", "Zürich", "8050", "de"), new Town("ZH", "Winterthur", "8400", "de"),
            new Town("ZH", "Uster", "8610", "de"), new Town("ZH", "Dübendorf", "8600", "de"),
            new Town("ZH", "Dietikon", "8953", "de"), new Town("ZH", "Wädenswil", "8820", "de"),
            new Town("BE", "Bern", "3011", "de"), new Town("BE", "Bern", "3013", "de"),
            new Town("BE", "Biel/Bienne", "2502", "de", "fr", 0.42), new Town("BE", "Thun", "3600", "de"),
            new Town("BE", "Köniz", "3098", "de"), new Town("BE", "Burgdorf", "3400", "de"),
            new Town("BE", "Langenthal", "4900", "de"), new Town("BE", "Saint-Imier", "2610", "fr"),
            new Town("LU", "Luzern", "6003", "de"), new Town("LU", "Luzern", "6005", "de"),
            new Town("LU", "Emmen", "6020", "de"), new Town("LU", "Kriens", "6010", "de"),
            new Town("LU", "Sursee", "6210", "de"),
            new Town("UR", "Altdorf", "6460", "de"), new Town("UR", "Erstfeld", "6472", "de"),
            new Town("SZ", "Schwyz", "6430", "de"), new Town("SZ", "Einsiedeln", "8840", "de"),
            new Town("SZ", "Freienbach", "8807", "de"), new Town("SZ", "Küssnacht", "6403", "de"),
            new Town("OW", "Sarnen", "6060", "de"), new Town("OW", "Engelberg", "6390", "de"),
            new Town("NW", "Stans", "6370", "de"), new Town("NW", "Hergiswil", "6052", "de"),
            new Town("GL", "Glarus", "8750", "de"), new Town("GL", "Näfels", "8752", "de"),
            new Town("ZG", "Zug", "6300", "de"), new Town("ZG", "Baar", "6340", "de"),
            new Town("ZG", "Cham", "6330", "de"),
            new Town("FR", "Fribourg", "1700", "fr", "de", 0.25), new Town("FR", "Bulle", "1630", "fr"),
            new Town("FR", "Murten/Morat", "3280", "de", "fr", 0.35), new Town("FR", "Villars-sur-Glâne", "1752", "fr"),
            new Town("FR", "Düdingen", "3186", "de"),
            new Town("SO", "Solothurn", "4500", "de"), new Town("SO", "Olten", "4600", "de"),
            new Town("SO", "Grenchen", "2540", "de"),
            new Town("BS", "Basel", "4051", "de"), new Town("BS", "Basel", "4056", "de"),
            new Town("BS", "Basel", "4058", "de"), new Town("BS", "Riehen", "4125", "de"),
            new Town("BL", "Liestal", "4410", "de"), new Town("BL", "Allschwil", "4123", "de"),
            new Town("BL", "Reinach", "4153", "de"), new Town("BL", "Muttenz", "4132", "de"),
            new Town("SH", "Schaffhausen", "8200", "de"), new Town("SH", "Neuhausen am Rheinfall", "8212", "de"),
            new Town("AR", "Herisau", "9100", "de"), new Town("AR", "Teufen", "9053", "de"),
            new Town("AI", "Appenzell", "9050", "de"),
            new Town("SG", "St. Gallen", "9000", "de"), new Town("SG", "Rapperswil-Jona", "8640", "de"),
            new Town("SG", "Wil", "9500", "de"), new Town("SG", "Gossau", "9200", "de"),
            new Town("GR", "Chur", "7000", "de"), new Town("GR", "Davos", "7270", "de"),
            new Town("GR", "St. Moritz", "7500", "de", "it", 0.25), new Town("GR", "Landquart", "7302", "de"),
            new Town("GR", "Poschiavo", "7742", "it"),
            new Town("AG", "Aarau", "5000", "de"), new Town("AG", "Baden", "5400", "de"),
            new Town("AG", "Wettingen", "5430", "de"), new Town("AG", "Wohlen", "5610", "de"),
            new Town("AG", "Brugg", "5200", "de"),
            new Town("TG", "Frauenfeld", "8500", "de"), new Town("TG", "Kreuzlingen", "8280", "de"),
            new Town("TG", "Arbon", "9320", "de"), new Town("TG", "Weinfelden", "8570", "de"),
            new Town("TI", "Lugano", "6900", "it"), new Town("TI", "Bellinzona", "6500", "it"),
            new Town("TI", "Locarno", "6600", "it"), new Town("TI", "Mendrisio", "6850", "it"),
            new Town("TI", "Chiasso", "6830", "it"),
            new Town("VD", "Lausanne", "1003", "fr"), new Town("VD", "Lausanne", "1004", "fr"),
            new Town("VD", "Yverdon-les-Bains", "1400", "fr"), new Town("VD", "Montreux", "1820", "fr"),
            new Town("VD", "Nyon", "1260", "fr"), new Town("VD", "Renens", "1020", "fr"),
            new Town("VD", "Vevey", "1800", "fr"),
            new Town("VS", "Sion", "1950", "fr"), new Town("VS", "Martigny", "1920", "fr"),
            new Town("VS", "Monthey", "1870", "fr"), new Town("VS", "Sierre", "3960", "fr", "de", 0.2),
            new Town("VS", "Brig", "3900", "de"), new Town("VS", "Visp", "3930", "de"),
            new Town("NE", "Neuchâtel", "2000", "fr"), new Town("NE", "La Chaux-de-Fonds", "2300", "fr"),
            new Town("NE", "Le Locle", "2400", "fr"),
            new Town("GE", "Genève", "1201", "fr"), new Town("GE", "Genève", "1205", "fr"),
            new Town("GE", "Genève", "1207", "fr"), new Town("GE", "Carouge", "1227", "fr"),
            new Town("GE", "Vernier", "1214", "fr"), new Town("GE", "Lancy", "1212", "fr"),
            new Town("GE", "Meyrin", "1217", "fr"),
            new Town("JU", "Delémont", "2800", "fr"), new Town("JU", "Porrentruy", "2900", "fr"));

    static Canton canton(String code) {
        for (Canton c : CANTONS) if (c.code.equals(code)) return c;
        throw new IllegalArgumentException("unknown canton " + code);
    }

    // ------------------------------------------------------------------ warehouses

    record Warehouse(String code, String name, String city, String postalCode, String cantonCode) {
    }

    static final List<Warehouse> WAREHOUSES = List.of(
            new Warehouse("WOH", "Galaxberg Logistics Center Wohlen", "Wohlen", "5610", "AG"),
            new Warehouse("ECU", "Galaxberg Romandie Hub", "Ecublens", "1024", "VD"),
            new Warehouse("CAD", "Galaxberg Ticino Hub", "Cadenazzo", "6593", "TI"));

    // ------------------------------------------------------------------ categories

    /** Seasonal demand profile of a category. */
    enum Season { NONE, WINTER, SUMMER, GIFT, NEW_YEAR, TECH_DEALS }

    /** Which return reasons dominate a category. */
    enum ReturnProfile { FIT, ELECTRONICS, FURNITURE, CONSUMABLE, GENERAL }

    static final String[] RETURN_REASONS = {
            "size_or_fit", "changed_mind", "defective", "not_as_described", "damaged_in_transit", "better_price_found"};

    static double[] returnReasonWeights(ReturnProfile profile) {
        return switch (profile) {
            case FIT -> new double[]{0.55, 0.20, 0.08, 0.10, 0.00, 0.07};
            case ELECTRONICS -> new double[]{0.00, 0.30, 0.30, 0.15, 0.10, 0.15};
            case FURNITURE -> new double[]{0.15, 0.25, 0.10, 0.20, 0.25, 0.05};
            case CONSUMABLE -> new double[]{0.00, 0.35, 0.15, 0.30, 0.15, 0.05};
            case GENERAL -> new double[]{0.05, 0.35, 0.20, 0.20, 0.10, 0.10};
        };
    }

    record TopCategory(int id, String name, String slug, List<String> brands) {
    }

    /**
     * A leaf category; products always belong to one.
     *
     * @param vatTenthsPercent Swiss VAT: 81 = 8.1 % standard rate, 26 = 2.6 % reduced rate (food/supplements)
     * @param returnRate       base probability that a delivered line item is returned
     * @param popularity       relative share of demand
     */
    record Category(int id, int parentId, String name, String slug, int vatTenthsPercent,
                    int minPriceChf, int maxPriceChf, double returnRate, double popularity,
                    Season season, boolean bulky, double minKg, double maxKg, String productNoun,
                    ReturnProfile returnProfile) {
    }

    static final List<TopCategory> TOP_CATEGORIES = List.of(
            new TopCategory(1, "Electronics", "electronics", List.of("Voltera", "Nordlicht", "Kestrel", "Pixelberg", "Ostara", "Lumio")),
            new TopCategory(2, "Home Appliances", "home-appliances", List.of("Brühmeister", "Cafetto", "Alpenluft", "Kuchina", "Sauberkraft", "Mokarella")),
            new TopCategory(3, "Furniture", "furniture", List.of("Holzwerk", "Lémanique", "Casa Ticino", "Nordform", "Arvenholz", "Atelier Jura")),
            new TopCategory(4, "Beauty & Health", "beauty-health", List.of("Alpenrose", "Edelweiss Labs", "Belle Rive", "Glacier Skin", "Vitalpina", "Lago")),
            new TopCategory(5, "Sports & Outdoor", "sports-outdoor", List.of("Gipfelstürmer", "Rhône Outdoor", "Velotto", "Schneeflocke", "Trailblazer", "Pizzo")));

    static final List<Category> CATEGORIES = List.of(
            //           id  parent name                     slug                  VAT  min   max   return pop   season              bulky  kg min/max   noun                profile
            new Category(101, 1, "Smartphones", "smartphones", 81, 199, 1499, 0.06, 10.0, Season.TECH_DEALS, false, 0.15, 0.25, "Smartphone", ReturnProfile.ELECTRONICS),
            new Category(102, 1, "Laptops", "laptops", 81, 499, 2999, 0.07, 6.0, Season.TECH_DEALS, false, 1.1, 2.5, "Laptop", ReturnProfile.ELECTRONICS),
            new Category(103, 1, "Televisions", "televisions", 81, 299, 3499, 0.05, 4.0, Season.TECH_DEALS, false, 7, 30, "4K TV", ReturnProfile.ELECTRONICS),
            new Category(104, 1, "Headphones", "headphones", 81, 29, 449, 0.10, 9.0, Season.TECH_DEALS, false, 0.1, 0.4, "Headphones", ReturnProfile.ELECTRONICS),
            new Category(105, 1, "Smartwatches", "smartwatches", 81, 99, 899, 0.09, 5.0, Season.GIFT, false, 0.05, 0.1, "Smartwatch", ReturnProfile.ELECTRONICS),
            new Category(106, 1, "Gaming Consoles", "gaming-consoles", 81, 199, 699, 0.04, 3.0, Season.GIFT, false, 2.5, 4.5, "Gaming Console", ReturnProfile.ELECTRONICS),
            new Category(201, 2, "Coffee Machines", "coffee-machines", 81, 79, 1899, 0.05, 6.0, Season.GIFT, false, 3, 12, "Coffee Machine", ReturnProfile.ELECTRONICS),
            new Category(202, 2, "Vacuum Cleaners", "vacuum-cleaners", 81, 99, 899, 0.07, 4.0, Season.TECH_DEALS, false, 2, 7, "Vacuum Cleaner", ReturnProfile.ELECTRONICS),
            new Category(203, 2, "Washing Machines", "washing-machines", 81, 599, 2499, 0.03, 1.5, Season.NONE, true, 60, 85, "Washing Machine", ReturnProfile.FURNITURE),
            new Category(204, 2, "Kitchen Appliances", "kitchen-appliances", 81, 29, 599, 0.06, 6.0, Season.GIFT, false, 1, 8, "Kitchen Appliance", ReturnProfile.GENERAL),
            new Category(301, 3, "Sofas", "sofas", 81, 499, 3999, 0.16, 1.2, Season.NONE, true, 40, 110, "Sofa", ReturnProfile.FURNITURE),
            new Category(302, 3, "Office Chairs", "office-chairs", 81, 99, 1299, 0.14, 2.5, Season.NEW_YEAR, false, 12, 25, "Office Chair", ReturnProfile.FURNITURE),
            new Category(303, 3, "Tables", "tables", 81, 149, 1999, 0.11, 1.5, Season.NONE, true, 15, 60, "Table", ReturnProfile.FURNITURE),
            new Category(304, 3, "Beds & Mattresses", "beds-mattresses", 81, 299, 2999, 0.18, 1.5, Season.NONE, true, 20, 80, "Mattress", ReturnProfile.FURNITURE),
            new Category(401, 4, "Skincare", "skincare", 81, 9, 149, 0.04, 9.0, Season.GIFT, false, 0.05, 0.5, "Face Cream", ReturnProfile.CONSUMABLE),
            new Category(402, 4, "Fragrances", "fragrances", 81, 29, 249, 0.03, 5.0, Season.GIFT, false, 0.1, 0.4, "Eau de Parfum", ReturnProfile.CONSUMABLE),
            new Category(403, 4, "Hair Care Tools", "hair-care-tools", 81, 29, 499, 0.08, 3.0, Season.GIFT, false, 0.3, 1.2, "Hair Dryer", ReturnProfile.ELECTRONICS),
            new Category(404, 4, "Vitamins & Supplements", "vitamins-supplements", 26, 9, 79, 0.02, 7.0, Season.NEW_YEAR, false, 0.1, 1.0, "Supplement", ReturnProfile.CONSUMABLE),
            new Category(501, 5, "Bikes & E-Bikes", "bikes", 81, 399, 6999, 0.08, 2.0, Season.SUMMER, true, 12, 28, "Bike", ReturnProfile.GENERAL),
            new Category(502, 5, "Ski & Snowboard", "ski-snowboard", 81, 149, 1299, 0.10, 2.5, Season.WINTER, false, 2, 7, "Ski Set", ReturnProfile.FIT),
            new Category(503, 5, "Running Shoes", "running-shoes", 81, 79, 249, 0.22, 6.0, Season.SUMMER, false, 0.5, 1.0, "Running Shoe", ReturnProfile.FIT),
            new Category(504, 5, "Fitness Equipment", "fitness-equipment", 81, 19, 1999, 0.09, 4.0, Season.NEW_YEAR, false, 1, 60, "Fitness Set", ReturnProfile.GENERAL),
            new Category(505, 5, "Camping & Hiking", "camping-hiking", 81, 19, 699, 0.07, 3.0, Season.SUMMER, false, 0.3, 6, "Backpack", ReturnProfile.FIT));

    static TopCategory topCategory(int id) {
        for (TopCategory t : TOP_CATEGORIES) if (t.id == id) return t;
        throw new IllegalArgumentException("unknown top category " + id);
    }

    /** Synthetic regional taste differences; documented in docs/data-model.md. */
    static double regionalFactor(Category category, Canton canton) {
        String region = canton.languageRegion();
        return switch (category.slug()) {
            case "fragrances" -> region.equals("fr") ? 1.5 : region.equals("it") ? 1.3 : 1.0;
            case "skincare" -> region.equals("fr") ? 1.3 : region.equals("it") ? 1.2 : 1.0;
            case "coffee-machines" -> region.equals("it") ? 1.6 : region.equals("fr") ? 1.2 : 1.0;
            case "ski-snowboard" -> canton.alpine() ? 2.2 : 1.0;
            case "bikes" -> region.equals("de") ? 1.3 : 1.0;
            case "camping-hiking" -> (region.equals("de") ? 1.2 : 1.0) * (canton.alpine() ? 1.3 : 1.0);
            case "vitamins-supplements" -> region.equals("de") ? 1.2 : 1.0;
            default -> 1.0;
        };
    }

    static final String[] SERIES = {
            "Nova", "Pro", "Air", "Max", "Lite", "Edge", "Prime", "Flex", "Neo", "Pulse",
            "Aura", "Summit", "Classic", "Urban", "Alpine", "Vista", "Core", "Zen"};

    // ------------------------------------------------------------------ people (synthetic)

    static String[] firstNames(String language) {
        return switch (language) {
            case "fr" -> new String[]{"Louis", "Gabriel", "Arthur", "Hugo", "Nathan", "Théo", "Jules", "Léo", "Adrien", "Julien",
                    "Chloé", "Léa", "Camille", "Manon", "Zoé", "Inès", "Julie", "Margaux", "Élodie", "Sophie"};
            case "it" -> new String[]{"Luca", "Matteo", "Leonardo", "Alessandro", "Davide", "Andrea", "Lorenzo", "Marco", "Simone", "Fabio",
                    "Giulia", "Sofia", "Aurora", "Chiara", "Elena", "Martina", "Alessia", "Sara", "Francesca", "Valentina"};
            case "en" -> new String[]{"Oliver", "James", "Ethan", "Daniel", "Samuel", "Ryan",
                    "Emily", "Olivia", "Grace", "Hannah", "Charlotte", "Amelia"};
            default -> new String[]{"Lukas", "Noah", "Leon", "Elias", "Luca", "Jonas", "David", "Simon", "Fabian", "Matthias",
                    "Mia", "Emma", "Lina", "Sofia", "Anna", "Laura", "Lea", "Nina", "Sarah", "Julia"};
        };
    }

    static String[] lastNames(String language) {
        return switch (language) {
            case "fr" -> new String[]{"Favre", "Rochat", "Bonvin", "Morel", "Fontaine", "Rey", "Perrin", "Girard", "Dubois", "Bovet",
                    "Chevalley", "Jaquet", "Martin", "Mercier", "Pittet", "Monnier", "Python", "Cuendet"};
            case "it" -> new String[]{"Rossi", "Bernasconi", "Ferrari", "Colombo", "Pedrazzini", "Bianchi", "Galli", "Fontana",
                    "Lombardi", "Rezzonico", "Moretti", "Cattaneo", "Bernardi", "Pellandini", "Guidotti", "Crivelli"};
            case "en" -> new String[]{"Smith", "Taylor", "Brown", "Wilson", "Clarke", "Patel", "Walker", "Evans", "Hughes", "Wright"};
            default -> new String[]{"Müller", "Meier", "Schmid", "Keller", "Weber", "Huber", "Schneider", "Meyer", "Steiner", "Fischer",
                    "Gerber", "Brunner", "Baumann", "Frei", "Zimmermann", "Moser", "Widmer", "Wyss", "Graf", "Roth"};
        };
    }

    static String[] streets(String language) {
        return switch (language) {
            case "fr" -> new String[]{"Rue de la Gare", "Avenue de la Gare", "Rue du Lac", "Chemin des Vignes", "Rue du Marché",
                    "Route de Lausanne", "Avenue des Alpes", "Rue du Château", "Chemin du Bois", "Rue des Moulins"};
            case "it" -> new String[]{"Via San Gottardo", "Via Cantonale", "Via della Stazione", "Via Lugano", "Via Motta",
                    "Via ai Monti", "Via del Lago", "Via Nassa", "Via Ciseri", "Via Pretorio"};
            default -> new String[]{"Bahnhofstrasse", "Hauptstrasse", "Dorfstrasse", "Seestrasse", "Kirchweg", "Schulstrasse",
                    "Bergstrasse", "Gartenstrasse", "Lindenweg", "Rosenweg", "Industriestrasse", "Poststrasse"};
        };
    }

    static String[] sellerNameParts(String language) {
        return switch (language) {
            case "fr" -> new String[]{"Léman", "Jura", "Romandie", "Lavaux", "Salève", "Chasseral", "Gruyère", "Rhône"};
            case "it" -> new String[]{"Ticino", "Ceresio", "Verbano", "Gottardo", "Leventina", "Brissago"};
            default -> new String[]{"Alpen", "Helvetia", "Rhein", "Aare", "Säntis", "Pilatus", "Rigi", "Limmat", "Emme", "Reuss"};
        };
    }

    static final String[] SELLER_TRADES = {"Tech", "Home", "Sport", "Beauty", "Living", "Digital", "Outdoor", "Electro", "Möbel", "Trade"};

    static String legalForm(String language, int pick) {
        return switch (language) {
            case "fr" -> pick % 2 == 0 ? "SA" : "Sàrl";
            case "it" -> pick % 2 == 0 ? "SA" : "Sagl";
            default -> pick % 2 == 0 ? "AG" : "GmbH";
        };
    }
}
