package ch.galaxberg.generator;

import java.util.SplittableRandom;

/** Samples an index with probability proportional to its weight (cumulative sums + binary search). */
final class WeightedIndex {

    private final double[] cumulative;

    WeightedIndex(double[] weights) {
        cumulative = new double[weights.length];
        double sum = 0;
        for (int i = 0; i < weights.length; i++) {
            if (weights[i] < 0) throw new IllegalArgumentException("negative weight at " + i);
            sum += weights[i];
            cumulative[i] = sum;
        }
        if (sum <= 0) throw new IllegalArgumentException("weights must not all be zero");
    }

    int sample(SplittableRandom rng) {
        return samplePrefix(rng, cumulative.length);
    }

    /** Samples only among the first {@code prefixLength} entries. */
    int samplePrefix(SplittableRandom rng, int prefixLength) {
        double r = rng.nextDouble() * cumulative[prefixLength - 1];
        int lo = 0, hi = prefixLength - 1;
        while (lo < hi) {
            int mid = (lo + hi) >>> 1;
            if (cumulative[mid] > r) hi = mid; else lo = mid + 1;
        }
        return lo;
    }

    /** One-off linear sampling for small, frequently changing weight arrays. */
    static int sampleOnce(double[] weights, SplittableRandom rng) {
        double total = 0;
        for (double w : weights) total += w;
        double r = rng.nextDouble() * total;
        for (int i = 0; i < weights.length; i++) {
            r -= weights[i];
            if (r < 0) return i;
        }
        return weights.length - 1;
    }
}
