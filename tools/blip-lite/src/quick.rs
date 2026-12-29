//! Quick-mode decisions use measured elapsed time and cumulative bytes, not
//! nominal timer ticks. Upload samples count only server-acknowledged bytes.
#[derive(Default)]
pub struct Samples(Vec<(f64, u64)>);

impl Samples {
    pub fn push(&mut self, elapsed: f64, bytes: u64) {
        self.0.push((elapsed, bytes));
    }

    // Three independent windows. A ramp or a pause must not look like a plateau.
    pub fn stable(&self, warmup: f64) -> bool {
        let Some(mut end) = self.0.last().copied() else {
            return false;
        };
        let mut min = f64::INFINITY;
        let mut max = 0.0_f64;
        let mut windows = 0;
        for &start in self.0.iter().rev().skip(1) {
            if start.0 < warmup {
                break;
            }
            let span = end.0 - start.0;
            if span < 0.65 {
                continue;
            }
            let rate = end.1.saturating_sub(start.1) as f64 / span;
            min = min.min(rate);
            max = max.max(rate);
            windows += 1;
            if windows == 3 {
                return min > 0.0 && max <= min * 1.15;
            }
            end = start;
        }
        false
    }

    // Rolling half-second throughput. Discard windows dominated by one socket
    // flush or a long timer stall, instead of promoting a 100 ms spike.
    pub fn peak(&self, warmup: f64) -> Option<f64> {
        let mut peak: Option<f64> = None;
        for (i, &(start, bytes)) in self.0.iter().enumerate() {
            if start < warmup {
                continue;
            }
            let mut previous = bytes;
            let mut largest = 0;
            let mut nonempty = 0;
            for &(end, total) in &self.0[i + 1..] {
                let delta = total.saturating_sub(previous);
                previous = total;
                largest = largest.max(delta);
                if delta > 0 {
                    nonempty += 1;
                }
                let span = end - start;
                if span < 0.5 {
                    continue;
                }
                let transferred = total.saturating_sub(bytes);
                if span <= 1.0 && nonempty >= 4 && largest * 2 <= transferred {
                    let rate = transferred as f64 * 8.0 / (span * 1e6);
                    peak = Some(peak.unwrap_or(0.0).max(rate));
                }
                break;
            }
        }
        peak
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn series(rates: &[u64]) -> Samples {
        let mut samples = Samples::default();
        let mut bytes = 0;
        samples.push(0.0, 0);
        for (i, rate) in rates.iter().enumerate() {
            bytes += rate * 12500;
            samples.push((i + 1) as f64 / 10.0, bytes);
        }
        samples
    }

    #[test]
    fn plateau_requires_consistent_nonzero_windows_after_warmup() {
        assert!(series(&[80; 30]).stable(0.5));
        assert!(!series(&[80; 30]).stable(1.6));
        assert!(!series(&[0; 40]).stable(0.25));
        let ramp: Vec<_> = (1..=40).map(|i| i * 5).collect();
        assert!(!series(&ramp).stable(0.25));
    }

    #[test]
    fn peak_excludes_warmup_short_samples_and_isolated_bursts() {
        assert!(series(&[100; 4]).peak(0.0).is_none());
        assert!(series(&[10, 10, 2000, 10, 10]).peak(0.0).is_none());
        let mut rates = vec![2000; 5];
        rates.extend([100; 10]);
        rates.extend([500; 8]);
        rates.extend([100; 10]);
        assert!((series(&rates).peak(0.5).unwrap() - 500.0).abs() < 0.01);
    }
}
