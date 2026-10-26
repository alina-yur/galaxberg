package ch.galaxberg.generator;

import ch.galaxberg.generator.CatalogGenerator.Catalog;
import ch.galaxberg.generator.Model.Customer;
import ch.galaxberg.generator.Model.Product;
import ch.galaxberg.generator.ReferenceData.Canton;
import ch.galaxberg.generator.ReferenceData.Category;
import ch.galaxberg.generator.ReferenceData.Season;
import ch.galaxberg.generator.ReferenceData.Town;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.OffsetDateTime;
import java.time.format.DateTimeFormatter;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.SplittableRandom;

/**
 * Generates orders in chronological order (so order IDs increase with time, as in a real OLTP system),
 * together with their line items, payments and returns.
 */
final class OrderGenerator {

    static final DateTimeFormatter TS = DateTimeFormatter.ISO_OFFSET_DATE_TIME;

    private static final double[] ITEM_COUNT_WEIGHTS = {0.55, 0.25, 0.12, 0.05, 0.02, 0.01};
    private static final String[] METHODS = {"twint", "credit_card", "postfinance", "invoice"};
    private static final double CANCEL_RATE = 0.025;
    private static final long FREE_SHIPPING_FROM = 50_00;
    private static final long STANDARD_SHIPPING = 6_90;
    private static final long BULKY_DELIVERY = 39_00;
    private static final int SHIPPING_VAT = 81;

    private final GeneratorConfig config;
    private final Catalog catalog;
    private final List<Customer> customers;
    private final SplittableRandom rng;
    private final SalesCalendar calendar;
    private final OffsetDateTime asOf;

    private final long[] customerCreatedEpoch;
    private final WeightedIndex customerIndex;
    private final int[] ordersPerCustomer;
    private final WeightedIndex townIndex;
    private final Map<String, Canton> cantons = new HashMap<>();

    private long nextItemId = 1, nextPaymentId = 1, nextReturnId = 1;

    OrderGenerator(GeneratorConfig config, Catalog catalog, List<Customer> customers, SplittableRandom rng) {
        this.config = config;
        this.catalog = catalog;
        this.customers = customers;
        this.rng = rng;
        this.calendar = new SalesCalendar(config.startDate(), config.endDate());
        this.asOf = config.endDate().atTime(23, 59, 59).atZone(CatalogGenerator.ZURICH).toOffsetDateTime();

        customerCreatedEpoch = new long[customers.size()];
        double[] activity = new double[customers.size()];
        for (int i = 0; i < customers.size(); i++) {
            customerCreatedEpoch[i] = customers.get(i).createdAt().toEpochSecond();
            activity[i] = customers.get(i).activity();
        }
        customerIndex = new WeightedIndex(activity);
        ordersPerCustomer = new int[customers.size()];

        double[] townWeights = new double[ReferenceData.TOWNS.size()];
        for (Canton c : ReferenceData.CANTONS) cantons.put(c.code(), c);
        for (int i = 0; i < townWeights.length; i++) {
            Town t = ReferenceData.TOWNS.get(i);
            long townsInCanton = ReferenceData.TOWNS.stream().filter(x -> x.cantonCode().equals(t.cantonCode())).count();
            townWeights[i] = cantons.get(t.cantonCode()).populationK() / (double) townsInCanton;
        }
        townIndex = new WeightedIndex(townWeights);
    }

    void generate(CsvWriter orders, CsvWriter items, CsvWriter payments, CsvWriter returns) {
        List<LocalDate> days = config.startDate().datesUntil(config.endDate().plusDays(1)).toList();
        double[] weights = new double[days.size()];
        for (int i = 0; i < weights.length; i++) weights[i] = calendar.dayWeight(days.get(i));
        int[] perDay = CatalogGenerator.allocate(config.orders(), weights);

        long orderId = 1;
        for (int d = 0; d < days.size(); d++) {
            LocalDate day = days.get(d);
            WeightedIndex hours = new WeightedIndex(calendar.hourWeights(day));
            int[] seconds = new int[perDay[d]];
            for (int i = 0; i < seconds.length; i++) seconds[i] = hours.sample(rng) * 3600 + rng.nextInt(3600);
            Arrays.sort(seconds);
            for (int s : seconds) {
                OffsetDateTime ts = day.atTime(LocalTime.ofSecondOfDay(s)).atZone(CatalogGenerator.ZURICH).toOffsetDateTime();
                createOrder(orderId++, ts, orders, items, payments, returns);
            }
        }
    }

    private record Line(int lineNumber, Product product, int quantity, long discount, long total, long vat) {
    }

    private void createOrder(long orderId, OffsetDateTime ts, CsvWriter orders, CsvWriter items,
                             CsvWriter payments, CsvWriter returns) {
        LocalDate date = ts.toLocalDate();
        boolean blackWeek = SalesCalendar.inBlackWeek(date);

        // Customer: only those who had signed up by now; frequent buyers are picked more often.
        int eligible = Math.max(1, upperBound(customerCreatedEpoch, ts.toEpochSecond()));
        int ci = customerIndex.samplePrefix(rng, eligible);
        Customer customer = customers.get(ci);
        boolean firstOrder = ordersPerCustomer[ci]++ == 0;

        // 5 % ship elsewhere (gifts, office address).
        Town shipTown = customer.town();
        String shipStreet = customer.street();
        if (rng.nextDouble() < 0.05) {
            shipTown = ReferenceData.TOWNS.get(townIndex.sample(rng));
            String[] streets = ReferenceData.streets(shipTown.language());
            shipStreet = streets[rng.nextInt(streets.length)] + " " + (1 + rng.nextInt(120));
        }
        Canton shipCanton = cantons.get(shipTown.cantonCode());

        // Line items.
        List<Category> categories = ReferenceData.CATEGORIES;
        double[] categoryWeights = new double[categories.size()];
        for (int i = 0; i < categoryWeights.length; i++) {
            Category c = categories.get(i);
            double deal = !blackWeek ? 1.0 : c.season() == Season.TECH_DEALS ? 2.5 : c.season() == Season.GIFT ? 1.5 : 1.0;
            categoryWeights[i] = c.popularity() * SalesCalendar.seasonFactor(c.season(), date)
                    * ReferenceData.regionalFactor(c, shipCanton) * deal;
        }
        boolean welcome = firstOrder && rng.nextDouble() < 0.30;
        int itemCount = 1 + WeightedIndex.sampleOnce(ITEM_COUNT_WEIGHTS, rng);
        List<Line> lines = new ArrayList<>(itemCount);
        long subtotal = 0, discounts = 0, vat = 0;
        boolean bulky = false, anyDeal = false;
        double minSellerQuality = 1.0;
        for (int n = 0; n < itemCount; n++) {
            Product p = null;
            for (int attempt = 0; attempt < 5 && p == null; attempt++) {
                Product candidate = catalog.sample(WeightedIndex.sampleOnce(categoryWeights, rng), rng);
                if (lines.stream().noneMatch(l -> l.product().id() == candidate.id())) p = candidate;
            }
            if (p == null) continue;
            int qty = quantity(p.listPriceRappen());
            long gross = p.listPriceRappen() * qty;
            int pct = 0;
            if (blackWeek) {
                boolean tech = p.category().season() == Season.TECH_DEALS;
                if (rng.nextDouble() < (tech ? 0.75 : 0.45)) pct = tech ? 12 + rng.nextInt(24) : 8 + rng.nextInt(18);
            } else if (rng.nextDouble() < 0.06) {
                pct = 5 + rng.nextInt(11);
            }
            if (pct > 0) anyDeal = true;
            if (welcome) pct = Math.max(pct, 10);
            long discount = Money.roundTo5Rappen(gross * pct / 100);
            long total = gross - discount;
            long lineVat = Money.vatIncluded(total, p.category().vatTenthsPercent());
            lines.add(new Line(lines.size() + 1, p, qty, discount, total, lineVat));
            subtotal += total;
            discounts += discount;
            vat += lineVat;
            bulky |= p.category().bulky();
            minSellerQuality = Math.min(minSellerQuality, p.seller().quality());
        }

        long shipping = bulky ? BULKY_DELIVERY : subtotal < FREE_SHIPPING_FROM ? STANDARD_SHIPPING : 0;
        vat += Money.vatIncluded(shipping, SHIPPING_VAT);
        long orderTotal = subtotal + shipping;
        String promo = welcome ? "WELCOME10" : blackWeek && anyDeal ? "BLACKWEEK" + (date.getYear() % 100) : null;

        double progress = ChronoUnit.DAYS.between(config.startDate(), date) / (double) ChronoUnit.DAYS.between(config.startDate(), config.endDate());
        double appShare = 0.35 + 0.15 * progress + (customer.birthYear() >= 1990 ? 0.15 : customer.birthYear() < 1960 ? -0.15 : 0);
        String channel = rng.nextDouble() < appShare ? "app" : "web";
        String method = paymentMethod(shipCanton, customer.birthYear());

        // Fulfilment timeline, cut off at the "as of" date.
        boolean cancelled = rng.nextDouble() < CANCEL_RATE;
        OffsetDateTime shippedAt = null, deliveredAt = null;
        String status;
        if (cancelled) {
            status = "cancelled";
        } else {
            long processingMinutes = (long) ((4 + rng.nextDouble() * 30 + (1 - minSellerQuality) * 72) * 60);
            shippedAt = ts.plusMinutes(processingMinutes);
            long transitHours = bulky ? 24L * (3 + rng.nextInt(8)) + rng.nextInt(8) : 14 + rng.nextInt(34);
            deliveredAt = shippedAt.plusHours(transitHours);
            if (deliveredAt.atZoneSameInstant(CatalogGenerator.ZURICH).getDayOfWeek() == DayOfWeek.SUNDAY) {
                deliveredAt = deliveredAt.plusDays(1); // no Sunday deliveries
            }
            if (shippedAt.isAfter(asOf)) {
                status = method.equals("invoice") ? "placed" : "paid";
                shippedAt = null;
                deliveredAt = null;
            } else if (deliveredAt.isAfter(asOf)) {
                status = "shipped";
                deliveredAt = null;
            } else {
                status = "delivered";
            }
        }
        OffsetDateTime updatedAt = deliveredAt != null ? deliveredAt : shippedAt != null ? shippedAt : ts;
        if (cancelled) updatedAt = ts.plusMinutes(10 + rng.nextInt(600));
        if (updatedAt.isAfter(asOf)) updatedAt = asOf;

        orders.row(orderId, customer.id(), fmt(ts), status, channel, promo,
                shipStreet, shipTown.postalCode(), shipTown.city(), shipCanton.code(),
                Money.format(subtotal), Money.format(discounts), Money.format(shipping), Money.format(vat),
                Money.format(orderTotal), "CHF", fmt(shippedAt), fmt(deliveredAt), fmt(updatedAt));

        long[] itemIds = new long[lines.size()];
        for (int i = 0; i < lines.size(); i++) {
            Line l = lines.get(i);
            itemIds[i] = nextItemId++;
            items.row(itemIds[i], orderId, l.lineNumber(), l.product().id(), l.product().seller().id(), l.quantity(),
                    Money.format(l.product().listPriceRappen()), Money.format(l.discount()), Money.format(l.total()),
                    Money.formatVatRate(l.product().category().vatTenthsPercent()), Money.format(l.vat()));
        }

        writePayments(orderId, ts, orderTotal, method, cancelled, deliveredAt, payments);

        if (deliveredAt != null) {
            for (int i = 0; i < lines.size(); i++) {
                maybeReturn(orderId, itemIds[i], lines.get(i), deliveredAt, blackWeek, firstOrder, returns);
            }
        }
    }

    private void writePayments(long orderId, OffsetDateTime ts, long total, String method, boolean cancelled,
                               OffsetDateTime deliveredAt, CsvWriter payments) {
        long remaining = total;
        // 3 % of larger orders are partly paid with a gift card: a 1:N order-to-payment relationship.
        if (total > 20_00 && rng.nextDouble() < 0.03) {
            long gift = Math.min(total - 10_00, (1 + rng.nextInt(10)) * 10_00L);
            OffsetDateTime capturedAt = cancelled ? null : ts.plusSeconds(3 + rng.nextInt(30));
            payments.row(nextPaymentId++, orderId, "gift_card", Money.format(gift), cancelled ? "voided" : "captured",
                    fmt(ts), fmt(capturedAt), fmt(capturedAt != null ? capturedAt : ts));
            remaining -= gift;
        }
        String status;
        OffsetDateTime capturedAt = null;
        if (cancelled) {
            status = "voided";
        } else if (method.equals("invoice")) {
            // Invoices are paid some days after delivery.
            OffsetDateTime paidAt = deliveredAt == null ? null : deliveredAt.plusDays(5 + rng.nextInt(26)).plusMinutes(rng.nextInt(1440));
            if (paidAt != null && !paidAt.isAfter(asOf)) {
                status = "captured";
                capturedAt = paidAt;
            } else {
                status = "authorized";
            }
        } else {
            status = "captured";
            capturedAt = ts.plusSeconds(5 + rng.nextInt(120));
        }
        OffsetDateTime updatedAt = capturedAt != null ? capturedAt : ts;
        payments.row(nextPaymentId++, orderId, method, Money.format(remaining), status, fmt(ts), fmt(capturedAt), fmt(updatedAt));
    }

    private void maybeReturn(long orderId, long itemId, Line line, OffsetDateTime deliveredAt, boolean blackWeek,
                             boolean firstOrder, CsvWriter returns) {
        Product p = line.product();
        double probability = p.category().returnRate()
                * (0.7 + (1 - p.seller().quality()) * 2)   // poor sellers -> more returns
                * (blackWeek ? 1.25 : 1.0)                   // impulse purchases
                * (firstOrder ? 1.1 : 1.0);
        if (rng.nextDouble() >= Math.min(probability, 0.6)) return;

        int qty = line.quantity();
        int returnedQty = qty == 1 ? 1 : rng.nextDouble() < 0.6 ? qty : 1 + rng.nextInt(qty);
        long minutesAfterDelivery = (long) (1440 * (1 + 29 * StrictMath.pow(rng.nextDouble(), 2)));
        OffsetDateTime requestedAt = deliveredAt.plusMinutes(minutesAfterDelivery);
        if (requestedAt.isAfter(asOf)) return;

        String reason = ReferenceData.RETURN_REASONS[
                WeightedIndex.sampleOnce(ReferenceData.returnReasonWeights(p.category().returnProfile()), rng)];
        OffsetDateTime receivedAt = requestedAt.plusDays(2 + rng.nextInt(5));
        OffsetDateTime resolvedAt = receivedAt.plusDays(1 + rng.nextInt(3));
        boolean carrierOrDefect = reason.equals("defective") || reason.equals("damaged_in_transit");
        boolean rejected = rng.nextDouble() < (carrierOrDefect ? 0.02 : 0.06);

        String status;
        OffsetDateTime updatedAt;
        if (receivedAt.isAfter(asOf)) {
            status = "requested";
            updatedAt = requestedAt;
        } else if (resolvedAt.isAfter(asOf)) {
            status = "received";
            updatedAt = receivedAt;
        } else {
            status = rejected ? "rejected" : "refunded";
            updatedAt = resolvedAt;
        }
        boolean refunded = status.equals("refunded");
        long refund = refunded ? (line.total() * returnedQty + qty / 2) / qty : 0;
        returns.row(nextReturnId++, itemId, orderId, fmt(requestedAt), returnedQty, reason, status,
                refunded ? Money.format(refund) : null, refunded ? fmt(resolvedAt) : null, fmt(updatedAt));
    }

    private int quantity(long unitPriceRappen) {
        double r = rng.nextDouble();
        if (unitPriceRappen < 30_00) return r < 0.60 ? 1 : r < 0.85 ? 2 : r < 0.95 ? 3 : 4;
        if (unitPriceRappen < 100_00) return r < 0.85 ? 1 : 2;
        return r < 0.97 ? 1 : 2;
    }

    /** TWINT is the Swiss mobile payment app; invoice ("Rechnung") is popular in German-speaking regions. */
    private String paymentMethod(Canton canton, int birthYear) {
        double[] w = switch (canton.languageRegion()) {
            case "fr" -> new double[]{0.25, 0.40, 0.12, 0.15};
            case "it" -> new double[]{0.25, 0.42, 0.10, 0.15};
            default -> new double[]{0.30, 0.30, 0.15, 0.20};
        };
        if (birthYear >= 1990) w[0] *= 1.6;
        if (birthYear < 1965) {
            w[0] *= 0.6;
            w[3] *= 1.5;
        }
        return METHODS[WeightedIndex.sampleOnce(w, rng)];
    }

    /** Number of entries in the sorted array that are {@code <= key}. */
    private static int upperBound(long[] sorted, long key) {
        int lo = 0, hi = sorted.length;
        while (lo < hi) {
            int mid = (lo + hi) >>> 1;
            if (sorted[mid] <= key) lo = mid + 1; else hi = mid;
        }
        return lo;
    }

    /** Timestamps are written in Swiss local time with an explicit offset (+01:00 / +02:00). */
    static String fmt(OffsetDateTime t) {
        return t == null ? null : t.atZoneSameInstant(CatalogGenerator.ZURICH).toOffsetDateTime().format(TS);
    }
}
