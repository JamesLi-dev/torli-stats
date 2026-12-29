use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct LoadedLatencyStats {
    pub min_ms: f64,
    pub median_ms: f64,
    pub mean_ms: f64,
    pub p95_ms: f64,
    pub max_ms: f64,
    pub jitter_ms: f64,
    pub sample_count: usize,
    #[serde(skip_serializing_if = "is_zero_usize")]
    pub timeout_count: usize,
}

fn is_zero_usize(v: &usize) -> bool {
    *v == 0
}

fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}

/// True statistical median of a non-empty ascending-sorted slice.
pub fn median_sorted(sorted: &[f64]) -> f64 {
    let n = sorted.len();
    debug_assert!(n > 0);
    let mid = n / 2;
    if n % 2 == 1 {
        sorted[mid]
    } else {
        (sorted[mid - 1] + sorted[mid]) / 2.0
    }
}

/// Hyndman & Fan Type 7 linear-interpolated percentile (matching R / NumPy / Cloudflare)
/// on a non-empty ascending-sorted slice. Avoids collapsing to `max` when `n < 20`.
pub fn percentile_sorted(sorted: &[f64], p: f64) -> f64 {
    let n = sorted.len();
    debug_assert!(n > 0);
    if n == 1 {
        return sorted[0];
    }
    let pos = p.clamp(0.0, 1.0) * (n - 1) as f64;
    let lo = (pos.floor() as usize).min(n - 1);
    let hi = (pos.ceil() as usize).min(n - 1);
    let frac = pos - lo as f64;
    sorted[lo] + frac * (sorted[hi] - sorted[lo])
}

/// Compute rich loaded-latency stats from ordered `(elapsed_secs, rtt_ms)` samples.
/// Excludes samples during the initial `warmup_secs` (1.2s) when >= 4 steady-state
/// samples remain afterward (preventing severely bloated links from re-including
/// pre-saturation warmup samples); otherwise uses all valid samples.
pub fn compute_loaded_stats(
    samples: &[(f64, f64)],
    warmup_secs: f64,
) -> Option<LoadedLatencyStats> {
    compute_loaded_stats_with_timeouts(samples, warmup_secs, 0)
}

pub fn compute_loaded_stats_with_timeouts(
    samples: &[(f64, f64)],
    warmup_secs: f64,
    timeout_count: usize,
) -> Option<LoadedLatencyStats> {
    let valid: Vec<(f64, f64)> = samples
        .iter()
        .copied()
        .filter(|&(t, ms)| t.is_finite() && ms.is_finite() && ms >= 0.0)
        .collect();
    if valid.is_empty() {
        return None;
    }

    let steady: Vec<f64> = valid
        .iter()
        .filter(|&&(t, _)| t >= warmup_secs)
        .map(|&(_, ms)| ms)
        .collect();
    let ordered: Vec<f64> = if steady.len() >= 4 {
        steady
    } else {
        valid.iter().map(|&(_, ms)| ms).collect()
    };

    let n = ordered.len();
    let mean_ms = ordered.iter().sum::<f64>() / n as f64;
    let jitter_ms = if n >= 2 {
        let sum: f64 = ordered.windows(2).map(|w| (w[1] - w[0]).abs()).sum();
        sum / (n - 1) as f64
    } else {
        0.0
    };

    let mut sorted = ordered;
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let min_ms = sorted[0];
    let max_ms = sorted[n - 1];
    let median_ms = median_sorted(&sorted);
    let p95_ms = percentile_sorted(&sorted, 0.95);

    Some(LoadedLatencyStats {
        min_ms: round1(min_ms),
        median_ms: round1(median_ms),
        mean_ms: round1(mean_ms),
        p95_ms: round1(p95_ms),
        max_ms: round1(max_ms),
        jitter_ms: round1(jitter_ms),
        sample_count: n,
        timeout_count,
    })
}

#[derive(Debug, Clone, Serialize)]
pub struct BlipScore {
    pub grade: &'static str,
    pub basis_ms: f64,
    pub down_bloat_ms: Option<f64>,
    pub up_bloat_ms: Option<f64>,
    pub p95_basis_ms: Option<f64>,
    pub tail_spike: bool,
    pub summary: &'static str,
}

pub fn grade_for_bloat(bloat_ms: f64) -> (&'static str, &'static str) {
    if bloat_ms < 5.0 {
        (
            "A+",
            "Rock-solid under load — virtually zero queueing delay",
        )
    } else if bloat_ms < 30.0 {
        ("A", "Excellent — smooth gaming, calls, and remote work")
    } else if bloat_ms < 60.0 {
        ("B", "Good — minor spikes possible under full saturation")
    } else if bloat_ms < 200.0 {
        ("C", "Fair — noticeable lag during big downloads/uploads")
    } else if bloat_ms < 400.0 {
        ("D", "Poor — calls and games likely stutter under load")
    } else {
        ("F", "Severe bufferbloat — heavy queueing delay under load")
    }
}

/// Compute `blip Score` (A+ to F, using Waveform's latency-increase thresholds on
/// median loaded delta + p95 tail-spike detection).
/// Returns `None` if neither download nor upload loaded latency is available.
pub fn compute_blip_score(
    idle_ms: f64,
    down_loaded_ms: Option<f64>,
    up_loaded_ms: Option<f64>,
    down_p95_ms: Option<f64>,
    up_p95_ms: Option<f64>,
) -> Option<BlipScore> {
    let idle = round1(idle_ms);
    let down_bloat = down_loaded_ms.map(|d| round1((round1(d) - idle).max(0.0)));
    let up_bloat = up_loaded_ms.map(|u| round1((round1(u) - idle).max(0.0)));
    let basis = match (down_bloat, up_bloat) {
        (Some(d), Some(u)) => d.max(u),
        (Some(d), None) => d,
        (None, Some(u)) => u,
        (None, None) => return None,
    };

    let (grade, summary) = grade_for_bloat(basis);

    let down_p95_bloat = down_p95_ms.map(|d| round1((round1(d) - idle).max(0.0)));
    let up_p95_bloat = up_p95_ms.map(|u| round1((round1(u) - idle).max(0.0)));
    let p95_basis = match (down_p95_bloat, up_p95_bloat) {
        (Some(d), Some(u)) => Some(d.max(u)),
        (Some(d), None) => Some(d),
        (None, Some(u)) => Some(u),
        (None, None) => None,
    };

    let tail_spike = match p95_basis {
        Some(p95) => {
            let (p95_grade, _) = grade_for_bloat(p95);
            grade_rank(p95_grade) > grade_rank(grade)
        }
        None => false,
    };

    Some(BlipScore {
        grade,
        basis_ms: basis,
        down_bloat_ms: down_bloat,
        up_bloat_ms: up_bloat,
        p95_basis_ms: p95_basis,
        tail_spike,
        summary,
    })
}
fn grade_rank(grade: &str) -> u8 {
    match grade {
        "A+" => 0,
        "A" => 1,
        "B" => 2,
        "C" => 3,
        "D" => 4,
        _ => 5,
    }
}
