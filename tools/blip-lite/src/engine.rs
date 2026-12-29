//! Measurement engine adapted from picogeeks/blip v0.12.0. See LICENSE.
use super::bufferbloat::{
    compute_loaded_stats, compute_loaded_stats_with_timeouts, median_sorted, LoadedLatencyStats,
};
use crate::routing::{body_is, Node};
use std::io::Read;
const USER_AGENT_BROWSER: &str = "TorliStats-Blip/0.1";
pub(crate) const PING: &str = "https://speed.cloudflare.com/__down?bytes=0";
pub(crate) const DOWNLOAD: &str = "https://speed.cloudflare.com/__down";
pub(crate) const UPLOAD: &str = "https://speed.cloudflare.com/__up";
use std::net::{IpAddr, SocketAddr, ToSocketAddrs, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, AtomicUsize, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde::Serialize;
const MAX_UPLOAD_RESP_DRAIN_BYTES: u64 = 256 * 1024;
pub const CLOUDFLARE_STUN_ADDR: &str = "stun.cloudflare.com:3478";
const STUN_MAGIC_COOKIE: [u8; 4] = [0x21, 0x12, 0xA4, 0x42];
static STUN_SALT_SEQ: AtomicU32 = AtomicU32::new(1);

#[derive(Debug, Clone, Copy)]
pub struct TestOptions {
    pub duration_secs: u64,
    pub streams: Option<usize>,
    pub max_down_bytes: u64,
    pub max_up_bytes: u64,
    pub download_only: bool,
    pub bufferbloat_mode: bool,
    pub plan_down_mbps: Option<f64>,
    pub plan_up_mbps: Option<f64>,
}

impl Default for TestOptions {
    fn default() -> Self {
        Self {
            duration_secs: 8,
            streams: None,
            max_down_bytes: 1_000_000_000,
            max_up_bytes: 500_000_000,
            download_only: false,
            bufferbloat_mode: false,
            plan_down_mbps: None,
            plan_up_mbps: None,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct SaturationReport {
    pub confident: bool,
    pub down_pct_of_plan: Option<f64>,
    pub up_pct_of_plan: Option<f64>,
    pub down_steady_secs: f64,
    pub up_steady_secs: f64,
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TestPhase {
    Idle,
    Selecting,
    Ping,
    Download,
    Upload,
    Done,
}

impl TestPhase {
    pub fn as_str(self) -> &'static str {
        match self {
            TestPhase::Selecting => "selecting",
            TestPhase::Idle => "idle",
            TestPhase::Ping => "ping",
            TestPhase::Download => "download",
            TestPhase::Upload => "upload",
            TestPhase::Done => "done",
        }
    }
}

#[derive(Debug, Clone)]
pub struct RunnerState {
    pub node: Option<Node>,
    pub phase: TestPhase,
    pub progress: f64,
    pub status: String,
    pub ping_val: String,
    pub jitter_val: String,
    pub loss_val: String,
    pub loss_source: String,
    pub down_latency_val: String,
    pub up_latency_val: String,
    pub down_val: String,
    pub up_val: String,
    pub live_down_samples: Vec<f64>,
    pub live_up_samples: Vec<f64>,
    pub live_ping_samples: Vec<f64>,
    pub live_loaded_lat_samples: Vec<f64>,
    pub live_run_loaded_samples: Vec<f64>,
    pub live_idle_ping_ms: Option<f64>,
    pub live_loaded_bloat_ms: Option<f64>,
    pub live_active_streams: usize,
    pub live_phase_mb: f64,
    pub live_phase_remaining_secs: f64,
    pub live_ping_done: usize,
    pub live_ping_total: usize,
}

impl Default for RunnerState {
    fn default() -> Self {
        Self {
            node: None,
            phase: TestPhase::Idle,
            progress: 0.0,
            status: "Ready".to_string(),
            ping_val: "--".to_string(),
            jitter_val: "--".to_string(),
            loss_val: "--".to_string(),
            loss_source: String::new(),
            down_latency_val: "--".to_string(),
            up_latency_val: "--".to_string(),
            down_val: "--".to_string(),
            up_val: "--".to_string(),
            live_down_samples: Vec::new(),
            live_up_samples: Vec::new(),
            live_ping_samples: Vec::new(),
            live_loaded_lat_samples: Vec::new(),
            live_run_loaded_samples: Vec::new(),
            live_idle_ping_ms: None,
            live_loaded_bloat_ms: None,
            live_active_streams: 0,
            live_phase_mb: 0.0,
            live_phase_remaining_secs: 0.0,
            live_ping_done: 0,
            live_ping_total: 16,
        }
    }
}

#[derive(Debug, Clone, Default, Serialize)]
pub struct PhaseTimings {
    pub ping_http_ms: u64,
    pub loss_probe_ms: u64,
    pub down_ms: u64,
    pub up_ms: u64,
    pub down_elapsed_s: f64,
    pub up_elapsed_s: f64,
    pub down_steady_secs: f64,
    pub up_steady_secs: f64,
}

#[derive(Debug, Clone, Serialize)]
pub struct TestResult {
    pub node: Node,
    pub ping_ms: f64,
    pub down_mbps: f64,
    pub down_peak_mbps: Option<f64>,
    pub down_ramping: bool,
    pub up_mbps: Option<f64>,
    pub down_min_mbps: Option<f64>,
    pub down_max_mbps: Option<f64>,
    pub up_min_mbps: Option<f64>,
    pub up_max_mbps: Option<f64>,
    pub actual_down_mb: f64,
    pub actual_up_mb: f64,
    pub jitter_ms: Option<f64>,
    pub packet_loss_pct: Option<f64>,
    pub down_loss_pct: Option<f64>,
    pub up_loss_pct: Option<f64>,
    pub ping_min_ms: Option<f64>,
    pub ping_max_ms: Option<f64>,
    pub loss_source: Option<String>,
    pub down_latency_ms: Option<f64>,
    pub up_latency_ms: Option<f64>,
    pub down_latency_stats: Option<LoadedLatencyStats>,
    pub up_latency_stats: Option<LoadedLatencyStats>,
    pub saturation: SaturationReport,
    pub down_streams: Option<usize>,
    pub up_streams: Option<usize>,
    pub download_only: bool,
    pub upload_skipped_reason: Option<String>,
    pub timings: PhaseTimings,
}

#[derive(Debug)]
pub enum TestError {
    Cancelled,
    Permission(String),
    Other(String),
}

impl std::fmt::Display for TestError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            TestError::Cancelled => write!(f, "Test cancelled"),
            TestError::Permission(s) | TestError::Other(s) => write!(f, "{s}"),
        }
    }
}

#[derive(Clone)]
pub struct SpeedTestRunner {
    pub state: Arc<Mutex<RunnerState>>,
    pub cancel_flag: Arc<AtomicBool>,
}

impl Default for SpeedTestRunner {
    fn default() -> Self {
        Self::new()
    }
}

pub(crate) struct IdleMeasurement {
    pub node: Node,
    pub ping_ms: f64,
    ping_min_ms: f64,
    ping_max_ms: f64,
    jitter_ms: f64,
    packet_loss_pct: f64,
    loss_source: String,
    ping_http_ms: u64,
    loss_probe_ms: u64,
}

impl SpeedTestRunner {
    pub fn new() -> Self {
        Self {
            state: Arc::new(Mutex::new(RunnerState::default())),
            cancel_flag: Arc::new(AtomicBool::new(false)),
        }
    }

    pub fn cancel(&self) {
        self.cancel_flag.store(true, Ordering::Relaxed);
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancel_flag.load(Ordering::Relaxed)
    }

    pub fn snapshot(&self) -> RunnerState {
        self.state.lock().unwrap().clone()
    }

    pub(crate) fn build_agent(timeout_secs: u64) -> ureq::Agent {
        let t = Duration::from_secs(timeout_secs);
        crate::agent_builder()
            .timeout_connect(t)
            .timeout_read(t)
            .timeout_write(t)
            .user_agent(USER_AGENT_BROWSER)
            .build()
    }

    fn download_streams(opts: TestOptions) -> usize {
        opts.streams
            .unwrap_or(if opts.bufferbloat_mode { 2 } else { 4 })
            .clamp(1, 16)
    }

    fn build_upload_agent() -> ureq::Agent {
        crate::agent_builder()
            .timeout_connect(Duration::from_secs(6))
            .timeout_write(Duration::from_secs(10))
            .timeout_read(Duration::from_secs(15))
            .user_agent(USER_AGENT_BROWSER)
            .build()
    }

    pub(crate) fn apply_browser_headers(req: ureq::Request) -> ureq::Request {
        req.set("Accept", "*/*")
            .set("Accept-Language", "en-US,en;q=0.9")
            .set("Origin", "https://speed.cloudflare.com")
            .set("Referer", "https://speed.cloudflare.com/")
            .set("Cache-Control", "no-cache")
    }

    fn push_live_sample(&self, is_upload: bool, mbps: f64) {
        let mut st = self.state.lock().unwrap();
        let samples = if is_upload {
            &mut st.live_up_samples
        } else {
            &mut st.live_down_samples
        };
        samples.push(mbps);
        if samples.len() > 64 {
            let drain = samples.len() - 64;
            samples.drain(0..drain);
        }
    }

    pub(crate) fn measure_idle(
        &self,
        opts: TestOptions,
        node: Node,
        agent: &ureq::Agent,
    ) -> Result<IdleMeasurement, TestError> {
        if self.is_cancelled() {
            return Err(TestError::Cancelled);
        }
        let probes = if opts.bufferbloat_mode { 16 } else { 5 };
        *self.state.lock().unwrap() = RunnerState {
            node: Some(node),
            phase: TestPhase::Ping,
            progress: 0.12,
            live_ping_total: probes,
            ..Default::default()
        };
        // Ranked mirrors already have a warm connection.
        if opts.bufferbloat_mode || node == Node::Singapore {
            node.ping(
                agent,
                if opts.bufferbloat_mode {
                    Duration::from_secs(8)
                } else {
                    Duration::from_millis(2500)
                },
            )?;
        }
        const IDLE_PING_PACE_MS: u64 = 50;

        let loss_t0 = Instant::now();

        let udp_handle = if opts.bufferbloat_mode && !self.is_cancelled() {
            let cancel = self.cancel_flag.clone();
            let count = if opts.bufferbloat_mode { 400 } else { 200 };
            let interval_ms = if opts.bufferbloat_mode { 15 } else { 20 };
            Some(std::thread::spawn(move || {
                measure_udp_stun_loss(CLOUDFLARE_STUN_ADDR, count, interval_ms, &cancel)
            }))
        } else {
            None
        };
        let ping_http_t0 = Instant::now();
        let mut pings: Vec<f64> = Vec::with_capacity(probes);
        let mut failed_probes: usize = 0;
        let mut last_ping_err: Option<TestError> = None;

        for i in 0..probes {
            if self.is_cancelled() {
                if let Some(h) = udp_handle {
                    let _ = h.join();
                }
                return Err(TestError::Cancelled);
            }
            let t0 = Instant::now();
            let mut timeout = Duration::from_secs(2);
            if !opts.bufferbloat_mode {
                let remaining = Duration::from_secs(5)
                    .checked_sub(ping_http_t0.elapsed())
                    .ok_or_else(|| TestError::Other("Probe window elapsed".into()))?;
                timeout = timeout.min(remaining);
            }
            match node.ping(agent, timeout) {
                Ok(server_ms) => {
                    let raw_ms = t0.elapsed().as_secs_f64() * 1000.0;
                    let ms = match server_ms {
                        Some(srv) if srv >= 0.0 && srv < raw_ms => (raw_ms - srv).max(0.1),
                        _ => raw_ms,
                    };
                    pings.push(ms);
                    if let Some((med, _min, _max, jit, loss)) =
                        compute_latency_stats(&pings, failed_probes)
                    {
                        let mut st = self.state.lock().unwrap();
                        st.ping_val = format!("{med:.1}");
                        st.jitter_val = format!("{jit:.1}");
                        st.loss_val = format!("{loss:.1}");
                        st.loss_source = "http".to_string();
                        st.live_idle_ping_ms = Some(med);
                        st.live_ping_done = i + 1;
                        st.live_ping_samples.push(ms);
                        if st.live_ping_samples.len() > 64 {
                            let drain = st.live_ping_samples.len() - 64;
                            st.live_ping_samples.drain(0..drain);
                        }
                        st.progress = 0.14 + (i as f64 + 1.0) * (0.14 / st.live_ping_total as f64);
                    }
                }
                Err(TestError::Permission(msg)) => {
                    if let Some(h) = udp_handle {
                        let _ = h.join();
                    }
                    return Err(TestError::Permission(msg));
                }
                Err(e) => {
                    if !opts.bufferbloat_mode {
                        return Err(e);
                    }
                    failed_probes += 1;
                    last_ping_err = Some(e);
                    if let Some((_med, _min, _max, _jit, loss)) =
                        compute_latency_stats(&pings, failed_probes)
                    {
                        let mut st = self.state.lock().unwrap();
                        st.loss_val = format!("{loss:.1}");
                        st.loss_source = "http".to_string();
                        st.live_ping_done = i + 1;
                        st.progress = 0.14 + (i as f64 + 1.0) * (0.14 / st.live_ping_total as f64);
                    }
                }
            }
            // Pace probes to >= 50ms cadence on fast links so probes sample ~800ms+ of
            // link behavior instead of collapsing into a 50ms burst (0ms extra wait when RTT >= 50ms).
            if i + 1 < probes {
                let probe_ms = t0.elapsed().as_millis() as u64;
                let mut rem = IDLE_PING_PACE_MS.saturating_sub(probe_ms);
                while rem > 0 {
                    if self.is_cancelled() {
                        break;
                    }
                    let step = rem.min(25);
                    std::thread::sleep(Duration::from_millis(step));
                    rem = rem.saturating_sub(step);
                }
            }
        }

        let Some((ping_ms, ping_min_ms, ping_max_ms, jitter_ms, http_loss_pct)) =
            compute_latency_stats(&pings, failed_probes)
        else {
            if let Some(h) = udp_handle {
                let _ = h.join();
            }
            return Err(last_ping_err
                .unwrap_or_else(|| TestError::Other("All latency probes failed".to_string())));
        };
        let ping_http_ms = ping_http_t0.elapsed().as_millis() as u64;

        let (packet_loss_pct, loss_source) = if self.is_cancelled() {
            if let Some(h) = udp_handle {
                let _ = h.join();
            }
            return Err(TestError::Cancelled);
        } else if let Some(h) = udp_handle {
            if !h.is_finished() {
                let mut st = self.state.lock().unwrap();
                st.status = "Measuring packet loss (UDP STUN)...".to_string();
                st.progress = 0.28;
            }
            let udp_loss = h.join().ok().flatten();
            if self.is_cancelled() {
                return Err(TestError::Cancelled);
            }

            resolve_idle_packet_loss(udp_loss, None, http_loss_pct)
        } else {
            (http_loss_pct, "http".to_string())
        };
        let loss_probe_ms = loss_t0.elapsed().as_millis() as u64;
        Ok(IdleMeasurement {
            node,
            ping_ms,
            ping_min_ms,
            ping_max_ms,
            jitter_ms,
            packet_loss_pct,
            loss_source,
            ping_http_ms,
            loss_probe_ms,
        })
    }

    pub(crate) fn run_at(
        &self,
        opts: TestOptions,
        idle: IdleMeasurement,
        budget: Arc<AtomicU64>,
    ) -> Result<TestResult, TestError> {
        let IdleMeasurement {
            node,
            ping_ms,
            ping_min_ms,
            ping_max_ms,
            jitter_ms,
            packet_loss_pct,
            loss_source,
            ping_http_ms,
            loss_probe_ms,
        } = idle;
        let use_loaded_udp_loss = loss_source == "udp";
        {
            let mut st = self.state.lock().unwrap();
            st.node = Some(node);
            st.ping_val = format!("{ping_ms:.1}");
            st.jitter_val = format!("{jitter_ms:.1}");
            st.loss_val = format!("{packet_loss_pct:.1}");
            st.loss_source = loss_source.clone();
            st.live_idle_ping_ms = Some(ping_ms);
            st.live_ping_done = st.live_ping_total;
            st.progress = 0.30;
        }

        if self.is_cancelled() {
            return Err(TestError::Cancelled);
        }

        // Download phase
        let duration_secs = opts.duration_secs.clamp(2, 60);
        let probe_interval_ms = if opts.bufferbloat_mode { 100 } else { 150 };
        {
            let mut st = self.state.lock().unwrap();
            st.phase = TestPhase::Download;
            st.live_loaded_lat_samples.clear();
            st.live_loaded_bloat_ms = None;
            st.live_active_streams = Self::download_streams(opts);
            st.live_phase_mb = 0.0;
            st.live_phase_remaining_secs = duration_secs as f64;
            st.status = if opts.bufferbloat_mode {
                format!("Bufferbloat download soak ({duration_secs}s)...")
            } else {
                format!("Testing download throughput ({duration_secs}s)...")
            };
        }

        let down_t0 = Instant::now();
        let down_phase_t0 = Arc::new(Mutex::new(None));
        let down_warmup_ms = Arc::new(AtomicU64::new(1200));
        let down_probe = opts.bufferbloat_mode.then(|| {
            LoadedLatencyProbe::start(
                self.clone(),
                true,
                probe_interval_ms,
                down_phase_t0.clone(),
                down_warmup_ms.clone(),
            )
        });
        let down_loss_probe = if use_loaded_udp_loss {
            Some(LoadedLossProbe::start(
                CLOUDFLARE_STUN_ADDR,
                25,
                self.cancel_flag.clone(),
                down_phase_t0.clone(),
                down_warmup_ms.clone(),
            ))
        } else {
            None
        };
        let down_res = self.run_download_phase(opts, node, budget, down_phase_t0, down_warmup_ms);
        if let Some(ref p) = down_probe {
            p.signal_stop();
        }
        if let Some(ref p) = down_loss_probe {
            p.signal_stop();
        }
        let down_latency_stats = down_probe.and_then(|p| p.stop_and_stats());
        let down_loss_pct = down_loss_probe.and_then(|p| p.stop_and_loss());
        let down_latency_ms = down_latency_stats.as_ref().map(|s| s.median_ms);
        let down_ms = down_t0.elapsed().as_millis() as u64;
        let down_phase = down_res?;
        let (down_mbps, actual_down_mb, down_streams) =
            (down_phase.mbps, down_phase.actual_mb, down_phase.streams);
        if let Some(ms) = down_latency_ms {
            let mut st = self.state.lock().unwrap();
            st.down_latency_val = format!("{ms:.1}");
        }

        // Upload phase (skipped in download-only mode)
        let duration_secs = if opts.bufferbloat_mode {
            duration_secs
        } else {
            5
        };
        if self.is_cancelled() {
            return Err(TestError::Cancelled);
        }
        let mut skip_upload_reason = if node == Node::Singapore {
            Some("download-only endpoint".to_owned())
        } else if opts.download_only {
            Some("download-only (--download-only)".to_string())
        } else {
            None
        };

        let (
            up_mbps,
            up_min_mbps,
            up_max_mbps,
            actual_up_mb,
            up_streams,
            up_latency_ms,
            up_latency_stats,
            up_loss_pct,
            up_ms,
            up_active_secs,
            up_steady_secs,
            up_ramp_ratio,
        ) = if skip_upload_reason.is_some() {
            {
                let mut st = self.state.lock().unwrap();
                st.up_val = "--".to_string();
                st.progress = 1.0;
                st.phase = TestPhase::Done;
            }
            (
                0.0, None, None, 0.0, None, None, None, None, 0, 0.0, 0.0, None,
            )
        } else {
            {
                let mut st = self.state.lock().unwrap();
                st.phase = TestPhase::Upload;
                st.live_loaded_lat_samples.clear();
                st.live_loaded_bloat_ms = None;
                st.live_active_streams =
                    opts.streams
                        .unwrap_or(if down_mbps >= 500.0 { 4 } else { 2 });
                st.live_phase_mb = 0.0;
                st.live_phase_remaining_secs = duration_secs as f64;
                st.status = if opts.bufferbloat_mode {
                    format!("Bufferbloat upload soak ({duration_secs}s)...")
                } else {
                    format!("Testing upload throughput ({duration_secs}s)...")
                };
            }

            let up_t0 = Instant::now();
            let up_phase_t0 = Arc::new(Mutex::new(None));
            let up_warmup_ms = Arc::new(AtomicU64::new(1200));
            let up_probe = opts.bufferbloat_mode.then(|| {
                LoadedLatencyProbe::start(
                    self.clone(),
                    false,
                    probe_interval_ms,
                    up_phase_t0.clone(),
                    up_warmup_ms.clone(),
                )
            });
            let up_loss_probe = if use_loaded_udp_loss {
                Some(LoadedLossProbe::start(
                    CLOUDFLARE_STUN_ADDR,
                    25,
                    self.cancel_flag.clone(),
                    up_phase_t0.clone(),
                    up_warmup_ms.clone(),
                ))
            } else {
                None
            };

            let up_res = self.run_upload_phase(
                TestOptions {
                    duration_secs,
                    ..opts
                },
                node,
                down_mbps,
                up_phase_t0,
                up_warmup_ms,
            );
            if let Some(ref p) = up_probe {
                p.signal_stop();
            }
            if let Some(ref p) = up_loss_probe {
                p.signal_stop();
            }
            let up_latency_stats = up_probe.and_then(|p| p.stop_and_stats());
            let up_loss_pct = up_loss_probe.and_then(|p| p.stop_and_loss());
            let up_latency_ms = up_latency_stats.as_ref().map(|s| s.median_ms);
            let up_ms = up_t0.elapsed().as_millis() as u64;
            let up_phase = match up_res {
                Ok(phase) => phase,
                Err(TestError::Cancelled) => return Err(TestError::Cancelled),
                Err(e) if opts.bufferbloat_mode => return Err(e),
                Err(_) => {
                    // Keep the download and its node. Never splice an upload from a different route.
                    skip_upload_reason = Some("upload unavailable".to_owned());
                    PhaseTransferResult::default()
                }
            };
            if let Some(ms) = up_latency_ms {
                let mut st = self.state.lock().unwrap();
                st.up_latency_val = format!("{ms:.1}");
            }
            (
                up_phase.mbps,
                up_phase.min_mbps,
                up_phase.max_mbps,
                up_phase.actual_mb,
                skip_upload_reason.is_none().then_some(up_phase.streams),
                up_latency_ms,
                up_latency_stats,
                up_loss_pct,
                up_ms,
                up_phase.active_secs,
                up_phase.steady_secs,
                up_phase.ramp_ratio,
            )
        };

        let download_only = skip_upload_reason.is_some();
        let saturation = evaluate_saturation(
            down_mbps,
            up_mbps,
            opts.plan_down_mbps,
            if download_only {
                None
            } else {
                opts.plan_up_mbps
            },
            down_phase.steady_secs,
            if download_only { 10.0 } else { up_steady_secs },
            down_phase.ramp_ratio,
            if download_only { None } else { up_ramp_ratio },
        );
        let saturation = if download_only {
            SaturationReport {
                up_steady_secs: 0.0,
                ..saturation
            }
        } else {
            saturation
        };

        Ok(TestResult {
            node,
            down_peak_mbps: down_phase.peak,
            down_ramping: down_phase.ramp_ratio.is_some_and(|ratio| ratio > 1.4),
            ping_ms,
            down_mbps,
            up_mbps: (!download_only).then_some(up_mbps),
            down_min_mbps: down_phase.min_mbps,
            down_max_mbps: down_phase.max_mbps,
            up_min_mbps,
            up_max_mbps,
            actual_down_mb,
            actual_up_mb,
            jitter_ms: Some(jitter_ms),
            packet_loss_pct: Some(packet_loss_pct),
            down_loss_pct,
            up_loss_pct,
            ping_min_ms: Some(ping_min_ms),
            ping_max_ms: Some(ping_max_ms),
            loss_source: Some(loss_source),
            down_latency_ms,
            up_latency_ms,
            down_latency_stats,
            up_latency_stats,
            saturation,
            down_streams: Some(down_streams),
            up_streams,
            download_only,
            upload_skipped_reason: skip_upload_reason,
            timings: PhaseTimings {
                ping_http_ms,
                loss_probe_ms,
                down_ms,
                up_ms,
                down_elapsed_s: (down_phase.active_secs * 100.0).round() / 100.0,
                up_elapsed_s: (up_active_secs * 100.0).round() / 100.0,
                down_steady_secs: (down_phase.steady_secs * 100.0).round() / 100.0,
                up_steady_secs: if download_only {
                    0.0
                } else {
                    (up_steady_secs * 100.0).round() / 100.0
                },
            },
        })
    }

    fn run_download_phase(
        &self,
        opts: TestOptions,
        node: Node,
        remaining: Arc<AtomicU64>,
        phase_t0_slot: Arc<Mutex<Option<Instant>>>,
        shared_warmup_ms: Arc<AtomicU64>,
    ) -> Result<PhaseTransferResult, TestError> {
        let duration = Duration::from_secs(opts.duration_secs.clamp(2, 60));
        let max_bytes = opts.max_down_bytes.max(1_000_000);

        let initial_streams = Self::download_streams(opts);

        let total_bytes = Arc::new(AtomicU64::new(0));
        let down_chunk_bytes = Arc::new(AtomicU64::new(50_000_000));
        let stop_flag = Arc::new(AtomicBool::new(false));
        let first_byte = Arc::new(AtomicBool::new(false));
        let active_workers = Arc::new(AtomicUsize::new(0));
        let first_err: Arc<Mutex<Option<TestError>>> = Arc::new(Mutex::new(None));

        let spawn_worker = |handles: &mut Vec<std::thread::JoinHandle<()>>| {
            let runner = self.clone();
            let total = total_bytes.clone();
            let budget = remaining.clone();
            let chunk_cfg = down_chunk_bytes.clone();
            let stop = stop_flag.clone();
            let fb = first_byte.clone();
            let active = active_workers.clone();
            let err_slot = first_err.clone();
            active.fetch_add(1, Ordering::Relaxed);
            handles.push(std::thread::spawn(move || {
                // Limit time without progress. A healthy slow transfer can span
                // the entire sampling window, including the extension to 8 s.
                let ag = SpeedTestRunner::build_agent(if opts.bufferbloat_mode { 6 } else { 4 });
                let mut buf = vec![0u8; 1_048_576];

                while !stop.load(Ordering::Relaxed) && !runner.is_cancelled() {
                    let cur = total.load(Ordering::Relaxed);
                    let cur_cap = max_bytes;
                    if cur >= cur_cap {
                        break;
                    }
                    let target = chunk_cfg
                        .load(Ordering::Relaxed)
                        .min((max_bytes / initial_streams as u64).max(1));
                    // Limited first reservations leave room to try a second host if refused.
                    let target = if opts.bufferbloat_mode {
                        target
                    } else {
                        target.min(8 << 20)
                    };
                    let request_bytes = node.download_size(reserve(&budget, target));
                    if request_bytes == 0 {
                        break;
                    }

                    let req = node.download(&ag, request_bytes);
                    match req.call() {
                        Ok(resp) if node.valid_download(&resp, request_bytes) => {
                            let mut reader = resp.into_reader().take(request_bytes);
                            loop {
                                if stop.load(Ordering::Relaxed)
                                    || runner.is_cancelled()
                                    || total.load(Ordering::Relaxed) >= max_bytes
                                {
                                    break;
                                }
                                match reader.read(&mut buf) {
                                    Ok(0) => break,
                                    Ok(n) => {
                                        fb.store(true, Ordering::Relaxed);
                                        total.fetch_add(n as u64, Ordering::Relaxed);
                                    }
                                    Err(e) => {
                                        if total.load(Ordering::Relaxed) == 0 {
                                            let mut slot = err_slot.lock().unwrap();
                                            if slot.is_none() {
                                                *slot = Some(TestError::Other(e.to_string()));
                                            }
                                        }
                                        break;
                                    }
                                }
                            }
                        }
                        Err(ureq::Error::Status(401, _)) => {
                            let mut slot = err_slot.lock().unwrap();
                            if slot.is_none() {
                                *slot = Some(TestError::Permission(
                                    "HTTP 401 Unauthorized".to_string(),
                                ));
                            }
                            break;
                        }
                        Err(ureq::Error::Status(403, _)) => {
                            let mut slot = err_slot.lock().unwrap();
                            if slot.is_none() {
                                *slot = Some(TestError::Permission("HTTP 403".to_string()));
                            }
                            break;
                        }
                        Ok(resp) => {
                            *err_slot.lock().unwrap() = Some(TestError::Other(format!(
                                "Unexpected HTTP {}",
                                resp.status()
                            )));
                            break;
                        }
                        Err(e) => {
                            if total.load(Ordering::Relaxed) == 0 {
                                let mut slot = err_slot.lock().unwrap();
                                if slot.is_none() {
                                    *slot = Some(TestError::Other(format!("Download failed: {e}")));
                                }
                            }
                            break;
                        }
                    }
                }
                active.fetch_sub(1, Ordering::Relaxed);
            }));
        };

        let mut handles = Vec::new();
        for _ in 0..initial_streams {
            spawn_worker(&mut handles);
        }

        // Bound connection setup separately from active sampling.
        let wait_t0 = Instant::now();
        while !first_byte.load(Ordering::Relaxed) {
            if self.is_cancelled() {
                stop_flag.store(true, Ordering::Relaxed);
                for h in handles {
                    let _ = h.join();
                }
                return Err(TestError::Cancelled);
            }
            if !opts.bufferbloat_mode && wait_t0.elapsed() >= Duration::from_secs(4) {
                stop_flag.store(true, Ordering::Relaxed);
                join_with_grace(&active_workers, handles, 350);
                return Err(TestError::Other("Download did not start".into()));
            }
            if active_workers.load(Ordering::Relaxed) == 0
                || wait_t0.elapsed() >= Duration::from_secs(8)
            {
                break;
            }
            std::thread::sleep(Duration::from_millis(5));
        }

        let phase_t0 = Instant::now();
        *phase_t0_slot.lock().unwrap() = Some(phase_t0);
        let start_bytes = total_bytes.load(Ordering::Relaxed);
        let mut last_tick = phase_t0;
        let mut last_bytes: u64 = start_bytes;
        let mut slices: Vec<(f64, f64)> = Vec::new();
        let mut samples = crate::quick::Samples::default();
        let mut warmup_secs: f64 = if opts.bufferbloat_mode { 1.2 } else { 0.25 };
        shared_warmup_ms.store((warmup_secs * 1000.0) as u64, Ordering::Relaxed);
        let mut scale_stage: u8 = if opts.streams.is_some() { 2 } else { 0 };

        let auto_max_streams = opts.streams.unwrap_or(16);

        loop {
            if self.is_cancelled() {
                stop_flag.store(true, Ordering::Relaxed);
                for h in handles {
                    let _ = h.join();
                }
                return Err(TestError::Cancelled);
            }
            let slice_deadline = Instant::now() + Duration::from_millis(100);
            while Instant::now() < slice_deadline {
                if self.is_cancelled() {
                    stop_flag.store(true, Ordering::Relaxed);
                    for h in handles {
                        let _ = h.join();
                    }
                    return Err(TestError::Cancelled);
                }
                let rem = slice_deadline.saturating_duration_since(Instant::now());
                std::thread::sleep(rem.min(Duration::from_millis(20)));
                let cur_sub = total_bytes.load(Ordering::Relaxed);
                if phase_t0.elapsed() >= duration
                    || cur_sub >= max_bytes
                    || active_workers.load(Ordering::Relaxed) == 0
                {
                    break;
                }
            }
            let now = Instant::now();
            let elapsed = now.duration_since(phase_t0);
            let elapsed_secs = elapsed.as_secs_f64();
            let dt = now.duration_since(last_tick).as_secs_f64().max(0.001);
            let cur_bytes = total_bytes.load(Ordering::Relaxed);
            let delta = cur_bytes.saturating_sub(last_bytes);
            let inst_mbps = (delta as f64 * 8.0) / (dt * 1_000_000.0);
            last_tick = now;
            last_bytes = cur_bytes;

            slices.push((elapsed_secs, inst_mbps));
            self.push_live_sample(false, inst_mbps);
            if !opts.bufferbloat_mode {
                samples.push(elapsed_secs, cur_bytes);
            }

            let active_so_far = cur_bytes.saturating_sub(start_bytes);
            let live_mbps = compute_steady_state_mbps_with_warmup(
                &slices,
                if active_so_far > 0 {
                    active_so_far
                } else {
                    cur_bytes
                },
                elapsed_secs,
                warmup_secs,
            );
            let frac = (elapsed_secs / duration.as_secs_f64()).min(1.0);
            let rem_secs = (duration.as_secs_f64() - elapsed_secs).max(0.0);
            {
                let mut st = self.state.lock().unwrap();
                st.down_val = format!("{live_mbps:.2}");
                st.progress = 0.30 + frac * 0.35;
                st.live_active_streams = handles.len();
                st.live_phase_mb = cur_bytes as f64 / 1_000_000.0;
                st.live_phase_remaining_secs = rem_secs;
            }

            if live_mbps >= 1500.0 {
                down_chunk_bytes.store(250_000_000, Ordering::Relaxed);
            } else if live_mbps >= 500.0 {
                down_chunk_bytes.store(100_000_000, Ordering::Relaxed);
            }

            if scale_stage == 0 && elapsed_secs >= 0.6 && remaining.load(Ordering::Relaxed) > 0 {
                scale_stage = 1;
                let target = adaptive_target_streams(live_mbps).min(auto_max_streams);
                if target > handles.len() {
                    for _ in handles.len()..target {
                        spawn_worker(&mut handles);
                    }
                    // Give newly spawned streams time for TCP+TLS+slow-start before steady window.
                    warmup_secs = if opts.bufferbloat_mode {
                        (elapsed_secs + 1.0)
                            .min(duration.as_secs_f64() * 0.45)
                            .max(1.2)
                    } else {
                        elapsed_secs + 0.4
                    };
                    shared_warmup_ms.store((warmup_secs * 1000.0) as u64, Ordering::Relaxed);
                }
            } else if scale_stage == 1 && elapsed_secs >= 1.6 {
                scale_stage = 2;
                if duration >= Duration::from_secs(6)
                    && (opts.bufferbloat_mode
                        || remaining.load(Ordering::Relaxed) as f64 > live_mbps * 125_000.0 * 1.5)
                {
                    let target = adaptive_target_streams(live_mbps).min(auto_max_streams);
                    if target > handles.len() {
                        for _ in handles.len()..target {
                            spawn_worker(&mut handles);
                        }
                        warmup_secs = 2.2;
                        shared_warmup_ms.store(2200, Ordering::Relaxed);
                    }
                }
            }

            if elapsed >= duration
                || (!opts.bufferbloat_mode && elapsed_secs >= 5.0 && samples.stable(warmup_secs))
                || cur_bytes >= max_bytes
                || active_workers.load(Ordering::Relaxed) == 0
            {
                break;
            }
        }

        // Snapshot elapsed time and transferred bytes BEFORE stop_flag + grace wait so dead
        // teardown time never depresses fallback throughput.
        let active_secs = phase_t0.elapsed().as_secs_f64().max(0.001);
        let pre_stop_bytes = total_bytes.load(Ordering::Relaxed);
        let active_bytes = pre_stop_bytes.saturating_sub(start_bytes);

        stop_flag.store(true, Ordering::Relaxed);
        let used_streams = handles.len();
        join_with_grace(&active_workers, handles, 350);

        if self.is_cancelled() {
            return Err(TestError::Cancelled);
        }

        let final_bytes = total_bytes.load(Ordering::Relaxed);
        if final_bytes == 0 {
            let err = first_err.lock().unwrap().take().unwrap_or_else(|| {
                TestError::Other("Download failed: 0 bytes received".to_string())
            });
            return Err(err);
        }

        let down_mbps = compute_steady_state_mbps_with_warmup(
            &slices,
            if active_bytes > 0 {
                active_bytes
            } else {
                pre_stop_bytes
            },
            active_secs,
            warmup_secs,
        );
        let actual_down_mb = final_bytes as f64 / 1_000_000.0;
        let steady_secs = (active_secs - warmup_secs).max(0.0);
        let ramp_ratio = compute_ramp_ratio(&slices, warmup_secs);
        let (min_mbps, max_mbps) = match compute_down_speed_range(&slices, warmup_secs, down_mbps) {
            Some((lo, hi)) => (Some(lo), Some(hi)),
            None => (None, None),
        };
        Ok(PhaseTransferResult {
            mbps: down_mbps,
            peak: samples.peak(warmup_secs).filter(|peak| *peak >= down_mbps),
            min_mbps,
            max_mbps,
            actual_mb: actual_down_mb,
            streams: used_streams,
            active_secs,
            steady_secs,
            ramp_ratio,
        })
    }

    fn run_upload_phase(
        &self,
        opts: TestOptions,
        node: Node,
        down_mbps_hint: f64,
        phase_t0_slot: Arc<Mutex<Option<Instant>>>,
        shared_warmup_ms: Arc<AtomicU64>,
    ) -> Result<PhaseTransferResult, TestError> {
        let duration = Duration::from_secs(opts.duration_secs.clamp(2, 60));
        let max_bytes = opts.max_up_bytes.max(1_000_000);
        let (hint_streams, initial_chunk) = initial_upload_hint(down_mbps_hint);
        let initial_streams = opts.streams.unwrap_or(hint_streams).clamp(1, 16);

        let total_bytes = Arc::new(AtomicU64::new(0));
        let remaining = Arc::new(AtomicU64::new(max_bytes));
        let acked_bytes = Arc::new(AtomicU64::new(0));
        // Monotonic cumulative server-ACKed bytes & (t_ack_secs, cum_acked) history on HTTP 200 OK.
        type AckLog = Arc<Mutex<(u64, Vec<(f64, u64)>)>>;
        let ack_log: AckLog = Arc::new(Mutex::new((0, Vec::with_capacity(128))));
        let min_chunk: u64 = 128_000;
        let shared_chunk_bytes = Arc::new(AtomicU64::new(initial_chunk));
        let stop_flag = Arc::new(AtomicBool::new(false));
        let first_byte = Arc::new(AtomicBool::new(false));
        let active_workers = Arc::new(AtomicUsize::new(0));
        let first_err: Arc<Mutex<Option<TestError>>> = Arc::new(Mutex::new(None));
        let fill_buf = Arc::new(generate_incompressible_buf(1_048_576));

        let spawn_worker = |handles: &mut Vec<std::thread::JoinHandle<()>>| {
            let worker_idx = handles.len();
            let runner = self.clone();
            let total = total_bytes.clone();
            let budget = remaining.clone();
            let acked = acked_bytes.clone();
            let ack_log_w = ack_log.clone();
            let t0_slot_w = phase_t0_slot.clone();
            let chunk_cfg = shared_chunk_bytes.clone();
            let stop = stop_flag.clone();
            let fb = first_byte.clone();
            let active = active_workers.clone();
            let err_slot = first_err.clone();
            let fbuf = fill_buf.clone();
            active.fetch_add(1, Ordering::Relaxed);
            handles.push(std::thread::spawn(move || {
                let ag = SpeedTestRunner::build_upload_agent();
                let mut first_req = true;
                while !stop.load(Ordering::Relaxed) && !runner.is_cancelled() {
                    let cur = total.load(Ordering::Relaxed);
                    let limit = max_bytes;
                    if cur >= limit {
                        break;
                    }
                    let mut target_chunk = chunk_cfg.load(Ordering::Relaxed).max(min_chunk);
                    // Stagger odd workers' very first chunk by half (down to 64 KB on slow links)
                    // so parallel streams interleave smoothly instead of convoy waves.
                    if first_req && worker_idx % 2 == 1 && target_chunk >= 128_000 {
                        target_chunk /= 2;
                    }
                    first_req = false;
                    let this_chunk = reserve(&budget, target_chunk);
                    if this_chunk == 0 {
                        break;
                    }
                    let reader = UploadStreamReader::new(
                        this_chunk,
                        runner.clone(),
                        total.clone(),
                        stop.clone(),
                        fb.clone(),
                        fbuf.clone(),
                    );

                    let req = node
                        .upload(&ag)
                        .set("Content-Type", "application/octet-stream")
                        .set("Content-Length", &this_chunk.to_string());

                    match req.send(reader) {
                        Ok(resp) if resp.status() == 200 => {
                            if node != Node::Cloudflare {
                                if !body_is(resp, 0) {
                                    break;
                                }
                            } else {
                                if resp.content_type() == "text/html" {
                                    break;
                                }
                                let _ = std::io::copy(
                                    &mut resp.into_reader().take(MAX_UPLOAD_RESP_DRAIN_BYTES),
                                    &mut std::io::sink(),
                                );
                            }
                            acked.fetch_add(this_chunk, Ordering::Relaxed);
                            let t_now = Instant::now();
                            let t_secs = t0_slot_w
                                .lock()
                                .unwrap()
                                .map(|t0| t_now.saturating_duration_since(t0).as_secs_f64())
                                .unwrap_or(0.0);
                            let mut log = ack_log_w.lock().unwrap();
                            log.0 += this_chunk;
                            let cum = log.0;
                            log.1.push((t_secs, cum));
                        }
                        Ok(resp) => {
                            *err_slot.lock().unwrap() = Some(TestError::Other(format!(
                                "Unexpected HTTP {}",
                                resp.status()
                            )));
                            break;
                        }
                        Err(e) => {
                            if total.load(Ordering::Relaxed) == 0 && !stop.load(Ordering::Relaxed) {
                                let mut slot = err_slot.lock().unwrap();
                                if slot.is_none() {
                                    *slot = Some(TestError::Other(format!("Upload failed: {e}")));
                                }
                            }
                            break;
                        }
                    }
                }
                active.fetch_sub(1, Ordering::Relaxed);
            }));
        };

        let mut handles = Vec::new();
        for _ in 0..initial_streams {
            spawn_worker(&mut handles);
        }

        let wait_t0 = Instant::now();
        while !first_byte.load(Ordering::Relaxed) {
            if self.is_cancelled() {
                stop_flag.store(true, Ordering::Relaxed);
                for h in handles {
                    let _ = h.join();
                }
                return Err(TestError::Cancelled);
            }
            if active_workers.load(Ordering::Relaxed) == 0
                || wait_t0.elapsed() >= Duration::from_secs(8)
            {
                break;
            }
            std::thread::sleep(Duration::from_millis(25));
        }

        let phase_t0 = Instant::now();
        *phase_t0_slot.lock().unwrap() = Some(phase_t0);
        let start_bytes = total_bytes.load(Ordering::Relaxed);
        let mut last_tick = phase_t0;
        let mut last_bytes: u64 = start_bytes;
        let mut slices: Vec<(f64, f64)> = Vec::new();
        let mut scale_base: Option<(f64, u64)> = None;
        let mut stage1_mark: Option<(f64, u64)> = None;
        let mut stage2_mark: Option<(f64, u64)> = None;
        let mut warmup_target_secs: f64 = if opts.bufferbloat_mode { 1.2 } else { 0.25 };
        shared_warmup_ms.store((warmup_target_secs * 1000.0) as u64, Ordering::Relaxed);
        let mut warmup_mark: Option<(f64, u64)> = None;
        let mut samples = crate::quick::Samples::default();
        let fixed_streams = opts.streams.is_some();
        let mut scale_stage: u8 = 0;

        loop {
            if self.is_cancelled() {
                stop_flag.store(true, Ordering::Relaxed);
                for h in handles {
                    let _ = h.join();
                }
                return Err(TestError::Cancelled);
            }
            std::thread::sleep(Duration::from_millis(100));
            let now = Instant::now();
            let elapsed = now.duration_since(phase_t0);
            let elapsed_secs = elapsed.as_secs_f64();
            let dt = now.duration_since(last_tick).as_secs_f64().max(0.001);
            let cur_bytes = total_bytes.load(Ordering::Relaxed);
            let delta = cur_bytes.saturating_sub(last_bytes);
            let inst_mbps = (delta as f64 * 8.0) / (dt * 1_000_000.0);
            last_tick = now;
            last_bytes = cur_bytes;

            slices.push((elapsed_secs, inst_mbps));
            self.push_live_sample(true, inst_mbps);

            if scale_base.is_none() && elapsed_secs >= 0.2 {
                scale_base = Some((elapsed_secs, cur_bytes));
            }
            if warmup_mark.is_none() && elapsed_secs >= warmup_target_secs {
                warmup_mark = Some((elapsed_secs, cur_bytes));
            }
            let acked_live = {
                let log = ack_log.lock().unwrap();
                compute_upload_acked_mbps(&log.1, warmup_target_secs)
            };
            let live_mbps = match acked_live {
                Some(m) => m,
                None => match warmup_mark {
                    Some((wt, wb)) if elapsed_secs - wt >= 0.5 => {
                        let s_bytes = cur_bytes.saturating_sub(wb);
                        let s_secs = (elapsed_secs - wt).max(0.001);
                        (s_bytes as f64 * 8.0) / (s_secs * 1_000_000.0)
                    }
                    _ => {
                        let active_so_far = cur_bytes.saturating_sub(start_bytes);
                        let used = if active_so_far > 0 {
                            active_so_far
                        } else {
                            cur_bytes
                        };
                        (used as f64 * 8.0) / (elapsed_secs.max(0.001) * 1_000_000.0)
                    }
                },
            };
            let frac = (elapsed_secs / duration.as_secs_f64()).min(1.0);
            let rem_secs = (duration.as_secs_f64() - elapsed_secs).max(0.0);
            let cur_acked = acked_bytes.load(Ordering::Relaxed);
            if !opts.bufferbloat_mode {
                samples.push(elapsed_secs, cur_acked);
            }
            let live_up_bytes = if cur_acked > 0 { cur_acked } else { cur_bytes };
            {
                let mut st = self.state.lock().unwrap();
                st.up_val = format!("{live_mbps:.2}");
                st.progress = 0.65 + frac * 0.33;
                st.live_active_streams = handles.len();
                st.live_phase_mb = live_up_bytes as f64 / 1_000_000.0;
                st.live_phase_remaining_secs = rem_secs;
            }

            // Evaluate true server-ACK or wire-drain rate after initial 0.2s SO_SNDBUF burst.
            if scale_stage == 0 && elapsed_secs >= 0.7 {
                scale_stage = 1;
                let acked_early = {
                    let log = ack_log.lock().unwrap();
                    compute_upload_acked_mbps(&log.1, 0.15)
                };
                let drain_mbps = acked_early.unwrap_or_else(|| match scale_base {
                    Some((st, sb)) if elapsed_secs > st + 0.1 => {
                        let d_bytes = cur_bytes.saturating_sub(sb);
                        (d_bytes as f64 * 8.0) / ((elapsed_secs - st) * 1_000_000.0)
                    }
                    _ => live_mbps,
                });
                shared_chunk_bytes
                    .store(adaptive_upload_chunk_bytes(drain_mbps), Ordering::Relaxed);
                // Avoid starting another warmup with less than a second of
                // unreserved payload. New streams cannot settle before the cap.
                let headroom = remaining.load(Ordering::Relaxed) as f64;
                if !fixed_streams && headroom > drain_mbps * 125_000.0 {
                    let target = adaptive_target_streams(drain_mbps);
                    if target > handles.len() {
                        for _ in handles.len()..target {
                            spawn_worker(&mut handles);
                        }
                        warmup_target_secs = (elapsed_secs + 0.8)
                            .min(duration.as_secs_f64() * 0.45)
                            .max(1.2);
                        shared_warmup_ms
                            .store((warmup_target_secs * 1000.0) as u64, Ordering::Relaxed);
                    }
                }
                stage1_mark = Some((elapsed_secs, cur_bytes));
            } else if scale_stage == 1 && elapsed_secs >= 1.8 {
                scale_stage = 2;
                // Use steady ACK rate if already available; otherwise use un-diluted wire-drain
                // since stage 1 (t=0.7..1.8s) rather than the slow t=0 cumulative average.
                let stage1_rate = acked_live.unwrap_or_else(|| match stage1_mark {
                    Some((st, sb)) if elapsed_secs > st + 0.2 => {
                        let d_bytes = cur_bytes.saturating_sub(sb);
                        (d_bytes as f64 * 8.0) / ((elapsed_secs - st) * 1_000_000.0)
                    }
                    _ => live_mbps,
                });
                shared_chunk_bytes
                    .store(adaptive_upload_chunk_bytes(stage1_rate), Ordering::Relaxed);
                if !fixed_streams && duration >= Duration::from_secs(6) {
                    let target = adaptive_target_streams(stage1_rate);
                    if target > handles.len() {
                        for _ in handles.len()..target {
                            spawn_worker(&mut handles);
                        }
                        warmup_mark = None;
                        warmup_target_secs = (elapsed_secs + 0.7)
                            .min(duration.as_secs_f64() * 0.45)
                            .max(1.2);
                        shared_warmup_ms
                            .store((warmup_target_secs * 1000.0) as u64, Ordering::Relaxed);
                    }
                }
                stage2_mark = Some((elapsed_secs, cur_bytes));
            } else if scale_stage == 2 && elapsed_secs >= 3.0 {
                scale_stage = 3;
                if duration >= Duration::from_secs(8) {
                    let stage2_rate = acked_live.unwrap_or_else(|| match stage2_mark {
                        Some((st, sb)) if elapsed_secs > st + 0.2 => {
                            let d_bytes = cur_bytes.saturating_sub(sb);
                            (d_bytes as f64 * 8.0) / ((elapsed_secs - st) * 1_000_000.0)
                        }
                        _ => live_mbps,
                    });
                    shared_chunk_bytes
                        .store(adaptive_upload_chunk_bytes(stage2_rate), Ordering::Relaxed);
                    if !fixed_streams {
                        let target = adaptive_target_streams(stage2_rate);
                        if target > handles.len() {
                            for _ in handles.len()..target {
                                spawn_worker(&mut handles);
                            }
                            warmup_mark = None;
                            warmup_target_secs = (elapsed_secs + 0.6)
                                .min(duration.as_secs_f64() * 0.45)
                                .max(1.2);
                            shared_warmup_ms
                                .store((warmup_target_secs * 1000.0) as u64, Ordering::Relaxed);
                        }
                    }
                }
            }

            if elapsed >= duration
                || (!opts.bufferbloat_mode
                    && elapsed_secs >= 3.0
                    && samples.stable(warmup_target_secs))
                || cur_bytes >= max_bytes
                || active_workers.load(Ordering::Relaxed) == 0
            {
                break;
            }
        }

        // Snapshot active duration, bytes, and server-ACK log BEFORE stop_flag + grace wait!
        let active_secs = phase_t0.elapsed().as_secs_f64().max(0.001);
        let active_bytes = total_bytes.load(Ordering::Relaxed);
        let active_acked = acked_bytes.load(Ordering::Relaxed);
        let ack_events_snapshot = ack_log.lock().unwrap().1.clone();

        stop_flag.store(true, Ordering::Relaxed);
        {
            let mut st = self.state.lock().unwrap();
            st.progress = 0.99;
        }
        let used_streams = handles.len();
        join_with_grace(&active_workers, handles, 350);

        if self.is_cancelled() {
            return Err(TestError::Cancelled);
        }

        let final_bytes = total_bytes.load(Ordering::Relaxed);
        if acked_bytes.load(Ordering::Relaxed) == 0 {
            let err = first_err.lock().unwrap().take().unwrap_or_else(|| {
                TestError::Other("Upload failed: no acknowledged bytes".to_string())
            });
            return Err(err);
        }

        // Prefer OLS linear regression on server-confirmed (HTTP 200 OK) cumulative bytes
        // after warmup: eliminates kernel SO_SNDBUF phantom-byte inflation & deflation!
        let up_mbps = compute_upload_acked_mbps(&ack_events_snapshot, warmup_target_secs)
            .or_else(|| {
                // Retry with a slightly shorter warmup cutoff if streams scaled late on short runs
                compute_upload_acked_mbps(&ack_events_snapshot, 0.8)
            })
            .unwrap_or_else(|| match warmup_mark {
                Some((wt, wb)) if active_secs - wt >= 1.5 && active_bytes > wb => {
                    let s_bytes = active_bytes - wb;
                    let s_secs = (active_secs - wt).max(0.001);
                    (s_bytes as f64 * 8.0) / (s_secs * 1_000_000.0)
                }
                _ if active_acked > 0 => (active_acked as f64 * 8.0) / (active_secs * 1_000_000.0),
                _ => {
                    let delta = active_bytes.saturating_sub(start_bytes);
                    let used = if delta > 0 { delta } else { active_bytes };
                    (used as f64 * 8.0) / (active_secs * 1_000_000.0)
                }
            });

        // Report honest wire-transferred MB rather than raw reader bytes stranded in SO_SNDBUF.
        let est_wire_bytes = ((up_mbps.max(0.0) * active_secs * 1_000_000.0) / 8.0) as u64;
        let reported_up_bytes = if active_acked > 0 {
            active_acked.max(est_wire_bytes).min(final_bytes)
        } else {
            est_wire_bytes.min(final_bytes)
        };
        let actual_up_mb = reported_up_bytes as f64 / 1_000_000.0;
        let steady_secs = (active_secs - warmup_target_secs).max(0.0);
        let ramp_ratio = compute_upload_ramp_ratio(&ack_events_snapshot, warmup_target_secs)
            .or_else(|| compute_ramp_ratio(&slices, warmup_target_secs));
        let (min_mbps, max_mbps) =
            match compute_up_speed_range(&ack_events_snapshot, warmup_target_secs, up_mbps) {
                Some((lo, hi)) => (Some(lo), Some(hi)),
                None => (None, None),
            };
        Ok(PhaseTransferResult {
            mbps: up_mbps,
            peak: None,
            min_mbps,
            max_mbps,
            actual_mb: actual_up_mb,
            streams: used_streams,
            active_secs,
            steady_secs,
            ramp_ratio,
        })
    }
}

#[derive(Default)]
struct PhaseTransferResult {
    peak: Option<f64>,
    mbps: f64,
    min_mbps: Option<f64>,
    max_mbps: Option<f64>,
    actual_mb: f64,
    streams: usize,
    active_secs: f64,
    steady_secs: f64,
    ramp_ratio: Option<f64>,
}

/// Wait briefly for worker threads to exit after `stop_flag` is set, then detach any
/// workers still blocked on synchronous kernel I/O so the UI never freezes at 98%.
fn join_with_grace(
    active_workers: &AtomicUsize,
    handles: Vec<std::thread::JoinHandle<()>>,
    grace_ms: u64,
) {
    let deadline = Instant::now() + Duration::from_millis(grace_ms);
    while active_workers.load(Ordering::Relaxed) > 0 && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(15));
    }
    for h in handles {
        if h.is_finished() {
            let _ = h.join();
        }
    }
}

/// Choose target parallel stream count based on observed throughput (Mbps).
pub fn adaptive_target_streams(mbps: f64) -> usize {
    if mbps >= 3000.0 {
        16
    } else if mbps >= 1500.0 {
        12
    } else if mbps >= 500.0 {
        8
    } else if mbps >= 100.0 {
        6
    } else if mbps >= 8.0 {
        4
    } else {
        2
    }
}

/// Compute the ratio between the final 25% median throughput and the earlier 75% steady-state
/// median throughput. Values noticeably above 1.40 indicate TCP was still ramping up and had
/// not yet settled onto a saturated plateau.
pub fn compute_ramp_ratio(slices: &[(f64, f64)], warmup_secs: f64) -> Option<f64> {
    let vals: Vec<f64> = slices
        .iter()
        .filter(|&&(t, m)| t >= warmup_secs && m.is_finite() && m > 0.0)
        .map(|&(_, m)| m)
        .collect();
    if vals.len() < 8 {
        return None;
    }
    let split = (vals.len() * 3) / 4;
    if split == 0 || split >= vals.len() {
        return None;
    }
    let mut early = vals[..split].to_vec();
    let mut late = vals[split..].to_vec();
    early.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    late.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let early_med = median_sorted(&early);
    if early_med < 1.0 {
        return None;
    }
    let late_med = median_sorted(&late);
    Some(late_med / early_med)
}

/// Compute upload ramp ratio from server-confirmed ACK milestones by comparing the OLS rate
/// of the first 60% of the steady window to the final 40% (avoids local `SO_SNDBUF` noise).
fn compute_upload_ramp_ratio(events: &[(f64, u64)], warmup_secs: f64) -> Option<f64> {
    let steady: Vec<(f64, u64)> = events
        .iter()
        .copied()
        .filter(|&(t, b)| t.is_finite() && t >= warmup_secs && b > 0)
        .collect();
    if steady.len() < 8 {
        return None;
    }
    let t_first = steady.first()?.0;
    let t_last = steady.last()?.0;
    let span = t_last - t_first;
    if span < 3.0 {
        return None;
    }
    let mid_t = t_first + span * 0.6;
    let early: Vec<(f64, u64)> = steady
        .iter()
        .copied()
        .filter(|&(t, _)| t <= mid_t)
        .collect();
    let late: Vec<(f64, u64)> = steady
        .iter()
        .copied()
        .filter(|&(t, _)| t >= mid_t)
        .collect();
    let early_mbps = compute_upload_acked_mbps(&early, t_first)?;
    let late_mbps = compute_upload_acked_mbps(&late, mid_t)?;
    if early_mbps < 1.0 {
        return None;
    }
    Some(late_mbps / early_mbps)
}

/// Evaluate whether the download and upload phases sufficiently saturated the link to trust
/// the resulting bufferbloat grade (inspired by Waveform's >=75% saturation guard).
#[allow(clippy::too_many_arguments)]
pub fn evaluate_saturation(
    down_mbps: f64,
    up_mbps: f64,
    plan_down_mbps: Option<f64>,
    plan_up_mbps: Option<f64>,
    down_steady_secs: f64,
    up_steady_secs: f64,
    down_ramp_ratio: Option<f64>,
    up_ramp_ratio: Option<f64>,
) -> SaturationReport {
    let round1 = |v: f64| (v * 10.0).round() / 10.0;
    let mut warnings = Vec::new();

    let down_pct_of_plan = plan_down_mbps.filter(|&p| p > 0.0).map(|plan| {
        let pct = (down_mbps / plan) * 100.0;
        if pct < 75.0 {
            warnings.push(format!(
                "Download reached {:.0}% of {:.0} Mbps plan (<75% — link may not be saturated; bufferbloat grade may be optimistic)",
                pct, plan
            ));
        }
        round1(pct)
    });

    let up_pct_of_plan = plan_up_mbps.filter(|&p| p > 0.0).map(|plan| {
        let pct = (up_mbps / plan) * 100.0;
        if pct < 75.0 {
            warnings.push(format!(
                "Upload reached {:.0}% of {:.0} Mbps plan (<75% — link may not be saturated; bufferbloat grade may be optimistic)",
                pct, plan
            ));
        }
        round1(pct)
    });

    if down_steady_secs < 2.5 {
        warnings.push(format!(
            "Download steady window was {:.1}s (<2.5s — increase --duration for higher bufferbloat confidence)",
            down_steady_secs
        ));
    }
    if up_steady_secs < 2.5 {
        warnings.push(format!(
            "Upload steady window was {:.1}s (<2.5s — increase --duration for higher bufferbloat confidence)",
            up_steady_secs
        ));
    }
    if down_ramp_ratio.is_some_and(|r| r > 1.40) {
        warnings.push(
            "Download throughput was still ramping late in the phase (TCP plateau not fully reached)"
                .to_string(),
        );
    }
    if up_ramp_ratio.is_some_and(|r| r > 1.40) {
        warnings.push(
            "Upload throughput was still ramping late in the phase (TCP plateau not fully reached)"
                .to_string(),
        );
    }

    SaturationReport {
        confident: warnings.is_empty(),
        down_pct_of_plan,
        up_pct_of_plan,
        down_steady_secs: round1(down_steady_secs),
        up_steady_secs: round1(up_steady_secs),
        warnings,
    }
}

/// Choose initial upload `(streams, chunk_bytes)` hinted safely by the just-completed
/// download phase. Slow/moderate links (`<500 Mbps`) stay at `2` streams / `128 KB` chunks;
/// multi-gigabit links start at `4` streams / `512 KB–1 MB` to avoid HTTP/1.1 per-chunk RTT
/// throttling during early ramp while remaining safe for asymmetric cable (`1000/20 Mbps`).
pub fn initial_upload_hint(down_mbps: f64) -> (usize, u64) {
    if down_mbps >= 2000.0 {
        (4, 1_000_000)
    } else if down_mbps >= 500.0 {
        (4, 512_000)
    } else {
        (2, 128_000)
    }
}

/// Choose adaptive HTTP POST chunk size (bytes) based on observed upload throughput
/// targeting ~0.4–0.8s per chunk per stream so parallel workers yield dense, evenly
/// interleaved server ACKs (`HTTP 200 OK`) without convoy waves or RTT stalls.
pub fn adaptive_upload_chunk_bytes(mbps: f64) -> u64 {
    if mbps >= 3000.0 {
        24_000_000
    } else if mbps >= 1500.0 {
        16_000_000
    } else if mbps >= 600.0 {
        8_000_000
    } else if mbps >= 200.0 {
        4_000_000
    } else if mbps >= 60.0 {
        1_000_000
    } else if mbps >= 20.0 {
        512_000
    } else if mbps >= 5.0 {
        256_000
    } else {
        128_000
    }
}

/// Compute steady-state upload throughput (Mbps) via Ordinary Least Squares (OLS)
/// slope over server-confirmed (`HTTP 200 OK`) cumulative `(t_ack_secs, acked_bytes)`
/// arrivals at or after `warmup_secs`.
///
/// Using only server-acknowledged bytes cancels out local kernel `SO_SNDBUF` buffering
/// bias, and fitting an OLS slope across all steady ACKs suppresses chunk-boundary jitter.
pub fn compute_upload_acked_mbps(events: &[(f64, u64)], warmup_secs: f64) -> Option<f64> {
    let steady: Vec<(f64, f64)> = events
        .iter()
        .filter(|&&(t, b)| t.is_finite() && t >= warmup_secs && b > 0)
        .map(|&(t, b)| (t, b as f64))
        .collect();
    if steady.len() < 2 {
        return None;
    }
    let t_first = steady.first()?.0;
    let t_last = steady.last()?.0;
    let span = t_last - t_first;
    // Need >= 3 ACKs over >= 1.2s (or 2 ACKs spanning >= 1.8s on slow links) for a stable slope.
    let enough = (steady.len() >= 3 && span >= 1.2) || (steady.len() == 2 && span >= 1.8);
    if !enough {
        return None;
    }
    let n = steady.len() as f64;
    let mean_t = steady.iter().map(|(t, _)| *t).sum::<f64>() / n;
    let mean_b = steady.iter().map(|(_, b)| *b).sum::<f64>() / n;
    let mut num = 0.0;
    let mut den = 0.0;
    for &(t, b) in &steady {
        let dt = t - mean_t;
        num += dt * (b - mean_b);
        den += dt * dt;
    }
    if den <= 1e-9 || num <= 0.0 {
        return None;
    }
    let bytes_per_sec = num / den;
    Some((bytes_per_sec * 8.0) / 1_000_000.0)
}

/// Fill a buffer with deterministic pseudo-random incompressible bytes (xorshift64)
/// so plain-HTTP proxies or compressed VPN tunnels cannot inflate upload speeds.
pub fn generate_incompressible_buf(len: usize) -> Vec<u8> {
    let mut out = vec![0u8; len];
    let mut state: u64 = 0x9E37_79B9_7F4A_7C15;
    let mut i = 0;
    while i < len {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        let bytes = state.to_le_bytes();
        let take = (len - i).min(8);
        out[i..i + take].copy_from_slice(&bytes[..take]);
        i += take;
    }
    out
}

/// Parse Cloudflare `Server-Timing` header (e.g. `cfRequestDuration;dur=1.42`)
/// and return the edge processing time in milliseconds.
pub fn parse_server_timing_ms(header: &str) -> Option<f64> {
    for entry in header.split(',') {
        let mut parts = entry.split(';').map(str::trim);
        let Some(name) = parts.next() else {
            continue;
        };
        if !name.eq_ignore_ascii_case("cfRequestDuration") {
            continue;
        }
        for param in parts {
            let Some((k, v)) = param.split_once('=') else {
                continue;
            };
            if k.trim().eq_ignore_ascii_case("dur") {
                let cleaned = v.trim().trim_matches('"');
                if let Ok(ms) = cleaned.parse::<f64>() {
                    if ms.is_finite() && ms >= 0.0 {
                        return Some(ms);
                    }
                }
            }
        }
    }
    None
}

/// Combine ICMP packet loss with HTTP probe fallback.
/// If ICMP returns 100% loss while HTTP probes reached the host (`http_loss_pct < 100%`),
/// ICMP Echo is firewalled/blocked by policy, so fall back to HTTP probe loss.
pub fn resolve_packet_loss(icmp_loss: Option<f64>, http_loss_pct: f64) -> (f64, String) {
    match icmp_loss {
        Some(loss) if !(loss >= 99.9 && http_loss_pct < 100.0) => (loss, "icmp".to_string()),
        _ => (http_loss_pct, "http".to_string()),
    }
}

/// Combine UDP STUN, OS ICMP, and HTTP idle packet-loss probes in priority order:
/// `UDP STUN -> OS ICMP -> HTTP`.
/// Any wire-level probe reporting >=99.9% loss while HTTP probes reached the server
/// (`http_loss_pct < 100%`) is treated as firewalled/blocked and falls through cleanly.
pub fn resolve_idle_packet_loss(
    udp_loss: Option<f64>,
    icmp_loss: Option<f64>,
    http_loss_pct: f64,
) -> (f64, String) {
    if let Some(loss) = udp_loss {
        if !(loss >= 99.9 && http_loss_pct < 100.0) {
            return (loss, "udp".to_string());
        }
    }
    resolve_packet_loss(icmp_loss, http_loss_pct)
}

/// Compute sustained steady-state Mbps from 100ms `(elapsed_secs, mbps)` slices.
/// Excludes the initial `1.2s` TCP slow-start warmup when >= 5 steady-state slices
/// exist, then applies a 10% trimmed mean (dropping top/bottom 10%).
/// Falls back gracefully for short or ultra-slow runs while still excluding ramp-up.
#[allow(dead_code)]
pub fn compute_steady_state_mbps(slices: &[(f64, f64)], total_bytes: u64, total_secs: f64) -> f64 {
    compute_steady_state_mbps_with_warmup(slices, total_bytes, total_secs, 1.2)
}

pub fn compute_steady_state_mbps_with_warmup(
    slices: &[(f64, f64)],
    total_bytes: u64,
    total_secs: f64,
    warmup_secs: f64,
) -> f64 {
    if total_bytes == 0 || total_secs <= 0.0 {
        return 0.0;
    }
    let steady: Vec<f64> = slices
        .iter()
        .filter(|&&(t, m)| t >= warmup_secs && m.is_finite() && m >= 0.0)
        .map(|&(_, m)| m)
        .collect();
    let mut vals = if steady.len() >= 5 {
        steady
    } else {
        let all_valid: Vec<f64> = slices
            .iter()
            .filter(|&&(_, m)| m.is_finite() && m >= 0.0)
            .map(|&(_, m)| m)
            .collect();
        if all_valid.len() >= 6 {
            let skip = (all_valid.len() * 3) / 10;
            all_valid[skip..].to_vec()
        } else {
            return (total_bytes as f64 * 8.0) / (total_secs.max(0.001) * 1_000_000.0);
        }
    };
    vals.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let trim = vals.len() / 10;
    let slice = &vals[trim..vals.len() - trim];
    if slice.is_empty() {
        return (total_bytes as f64 * 8.0) / (total_secs.max(0.001) * 1_000_000.0);
    }
    slice.iter().sum::<f64>() / slice.len() as f64
}

/// Compute honest steady-state download `(min_mbps, max_mbps)` by grouping post-warmup
/// 100 ms `(elapsed_secs, inst_mbps)` slices into `>= 500 ms` windows. Excludes TCP
/// slow-start warmup and 100 ms socket-buffer burst noise, and returns `None` if fewer
/// than 2 steady-state windows exist.
pub(crate) fn compute_down_speed_range(
    slices: &[(f64, f64)],
    warmup_secs: f64,
    headline_mbps: f64,
) -> Option<(f64, f64)> {
    let mut steady: Vec<(f64, f64)> = slices
        .iter()
        .copied()
        .filter(|&(t, m)| t >= warmup_secs && m.is_finite() && m >= 0.0)
        .collect();
    if steady.len() < 5 {
        let all_valid: Vec<(f64, f64)> = slices
            .iter()
            .copied()
            .filter(|&(_, m)| m.is_finite() && m >= 0.0)
            .collect();
        if all_valid.len() >= 6 {
            let skip = (all_valid.len() * 3) / 10;
            steady = all_valid[skip..].to_vec();
        } else {
            return None;
        }
    }
    if steady.len() < 4 {
        return None;
    }

    let mut buckets: Vec<f64> = Vec::new();
    let mut win_t0 = steady[0].0;
    let mut sum = 0.0;
    let mut count = 0usize;
    for &(t, m) in &steady {
        sum += m;
        count += 1;
        if (t - win_t0) >= 0.48 || count >= 5 {
            buckets.push(sum / count as f64);
            sum = 0.0;
            count = 0;
            win_t0 = t;
        }
    }
    if count >= 3 {
        buckets.push(sum / count as f64);
    }
    if buckets.len() < 2 {
        return None;
    }
    let mut lo = buckets.iter().copied().fold(f64::INFINITY, f64::min);
    let mut hi = buckets.iter().copied().fold(0.0_f64, f64::max);
    if headline_mbps.is_finite() && headline_mbps > 0.0 {
        lo = lo.min(headline_mbps);
        hi = hi.max(headline_mbps);
    }
    Some(((lo * 100.0).round() / 100.0, (hi * 100.0).round() / 100.0))
}

/// Compute honest steady-state upload `(min_mbps, max_mbps)` strictly from server-confirmed
/// (`HTTP 200 OK`) cumulative ACK timestamps grouped into `>= 500 ms` windows after warmup.
/// Never reads client-side socket buffer `write()` slices; returns `None` when fewer than
/// 2 steady-state server-ACK windows exist.
pub(crate) fn compute_up_speed_range(
    ack_events: &[(f64, u64)],
    warmup_secs: f64,
    headline_mbps: f64,
) -> Option<(f64, f64)> {
    let mut steady: Vec<(f64, u64)> = ack_events
        .iter()
        .copied()
        .filter(|&(t, _)| t >= warmup_secs)
        .collect();
    if steady.len() < 3 && warmup_secs > 0.8 {
        steady = ack_events
            .iter()
            .copied()
            .filter(|&(t, _)| t >= 0.8)
            .collect();
    }
    if steady.len() < 3 {
        return None;
    }
    steady.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));

    let mut windows: Vec<f64> = Vec::new();
    let mut anchor = steady[0];
    for &ev in &steady[1..] {
        let dt = ev.0 - anchor.0;
        if dt >= 0.5 && ev.1 > anchor.1 {
            let mbps = ((ev.1 - anchor.1) as f64 * 8.0) / (dt * 1_000_000.0);
            if mbps.is_finite() && mbps >= 0.0 {
                windows.push(mbps);
            }
            anchor = ev;
        }
    }
    if windows.len() < 2 {
        return None;
    }
    let mut lo = windows.iter().copied().fold(f64::INFINITY, f64::min);
    let mut hi = windows.iter().copied().fold(0.0_f64, f64::max);
    if headline_mbps.is_finite() && headline_mbps > 0.0 {
        lo = lo.min(headline_mbps);
        hi = hi.max(headline_mbps);
    }
    Some(((lo * 100.0).round() / 100.0, (hi * 100.0).round() / 100.0))
}

pub(crate) struct UploadStreamReader {
    total: u64,
    sent: u64,
    runner: SpeedTestRunner,
    shared_bytes: Arc<AtomicU64>,
    stop_flag: Arc<AtomicBool>,
    first_byte: Arc<AtomicBool>,
    fill_buf: Arc<Vec<u8>>,
}

impl UploadStreamReader {
    pub(crate) fn new(
        total: u64,
        runner: SpeedTestRunner,
        shared_bytes: Arc<AtomicU64>,
        stop_flag: Arc<AtomicBool>,
        first_byte: Arc<AtomicBool>,
        fill_buf: Arc<Vec<u8>>,
    ) -> Self {
        Self {
            total,
            sent: 0,
            runner,
            shared_bytes,
            stop_flag,
            first_byte,
            fill_buf,
        }
    }
}

impl Read for UploadStreamReader {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        if self.runner.is_cancelled() || self.stop_flag.load(Ordering::Relaxed) {
            return Err(std::io::Error::new(
                std::io::ErrorKind::ConnectionAborted,
                "stopped",
            ));
        }
        let rem = self.total.saturating_sub(self.sent);
        if rem == 0 {
            return Ok(0);
        }
        let n = (buf.len() as u64).min(rem).min(self.fill_buf.len() as u64) as usize;
        buf[..n].copy_from_slice(&self.fill_buf[..n]);
        self.sent += n as u64;
        self.first_byte.store(true, Ordering::Relaxed);
        self.shared_bytes.fetch_add(n as u64, Ordering::Relaxed);
        Ok(n)
    }
}

/// Compute (median_ms, min_ms, max_ms, jitter_ms, loss_pct) from ordered successful RTTs
/// and the count of failed/timed-out probes. Returns `None` if no probes succeeded.
pub fn compute_latency_stats(samples: &[f64], failed: usize) -> Option<(f64, f64, f64, f64, f64)> {
    if samples.is_empty() {
        return None;
    }
    let total = samples.len() + failed;
    let loss_pct = (failed as f64 / total as f64) * 100.0;
    let jitter = if samples.len() >= 2 {
        let sum: f64 = samples.windows(2).map(|w| (w[1] - w[0]).abs()).sum();
        sum / (samples.len() - 1) as f64
    } else {
        0.0
    };
    let mut sorted = samples.to_vec();
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let median = median_sorted(&sorted);
    let min = sorted[0];
    let max = sorted[sorted.len() - 1];
    Some((median, min, max, jitter, loss_pct))
}

fn next_stun_salt() -> u32 {
    let seq = STUN_SALT_SEQ.fetch_add(1, Ordering::Relaxed);
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.subsec_nanos())
        .unwrap_or(0xA5A5_5A5A);
    (nanos ^ seq.wrapping_mul(0x9E37_79B9)).max(1)
}

fn build_stun_binding_request(salt: u32, seq: u32) -> [u8; 20] {
    let mut pkt = [0u8; 20];
    pkt[0] = 0x00;
    pkt[1] = 0x01; // Binding Request
    pkt[2] = 0x00;
    pkt[3] = 0x00; // Message Length = 0
    pkt[4..8].copy_from_slice(&STUN_MAGIC_COOKIE);
    pkt[8..12].copy_from_slice(b"BLIP");
    pkt[12..16].copy_from_slice(&salt.to_be_bytes());
    pkt[16..20].copy_from_slice(&seq.to_be_bytes());
    pkt
}

fn parse_stun_binding_response(buf: &[u8], expected_salt: u32) -> Option<u32> {
    if buf.len() < 20 {
        return None;
    }
    // 0x0101 = Binding Success Response, magic cookie = 0x2112A442, marker = "BLIP"
    if buf[0] != 0x01 || buf[1] != 0x01 || buf[4..8] != STUN_MAGIC_COOKIE || buf[8..12] != *b"BLIP"
    {
        return None;
    }
    let salt = u32::from_be_bytes([buf[12], buf[13], buf[14], buf[15]]);
    if salt != expected_salt {
        return None;
    }
    Some(u32::from_be_bytes([buf[16], buf[17], buf[18], buf[19]]))
}

fn resolve_udp_addr(host_port: &str) -> Option<SocketAddr> {
    let addrs: Vec<SocketAddr> = host_port.to_socket_addrs().ok()?.collect();
    if let Some(v4) = addrs.iter().find(|a| matches!(a.ip(), IpAddr::V4(_))) {
        return Some(*v4);
    }
    addrs.into_iter().next()
}

fn bind_connected_udp(addr: SocketAddr) -> Option<UdpSocket> {
    let bind_addr = match addr {
        SocketAddr::V4(_) => "0.0.0.0:0",
        SocketAddr::V6(_) => "[::]:0",
    };
    let sock = UdpSocket::bind(bind_addr).ok()?;
    sock.connect(addr).ok()?;
    sock.set_nonblocking(true).ok()?;
    Some(sock)
}

/// Send `count` paced RFC 5389 UDP STUN Binding Requests to `addr` at `interval_ms` spacing
/// and return `(loss_pct, sent, received)`. Zero external dependencies, cross-platform.
pub fn measure_udp_stun_loss_addr(
    addr: SocketAddr,
    count: usize,
    interval_ms: u64,
    cancel: &AtomicBool,
    stop: Option<&AtomicBool>,
) -> Option<(f64, usize, usize)> {
    if count == 0 {
        return None;
    }
    let sock = bind_connected_udp(addr)?;
    let salt = next_stun_salt();
    let mut acked = vec![false; count];
    let mut sent: usize = 0;
    let mut received: usize = 0;
    let mut rbuf = [0u8; 512];
    let cadence = Duration::from_millis(interval_ms.max(1));
    let start = Instant::now();

    let drain_replies =
        |sock: &UdpSocket, acked: &mut [bool], received: &mut usize, rbuf: &mut [u8]| loop {
            match sock.recv(rbuf) {
                Ok(n) => {
                    if let Some(seq) = parse_stun_binding_response(&rbuf[..n], salt) {
                        let idx = seq as usize;
                        if idx < acked.len() && !acked[idx] {
                            acked[idx] = true;
                            *received += 1;
                        }
                    }
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                Err(_) => break,
            }
        };

    for seq in 0..count {
        if cancel.load(Ordering::Relaxed) || stop.is_some_and(|s| s.load(Ordering::Relaxed)) {
            break;
        }
        let pkt = build_stun_binding_request(salt, seq as u32);
        if sock.send(&pkt).is_ok() {
            sent += 1;
        }
        drain_replies(&sock, &mut acked, &mut received, &mut rbuf);

        if seq + 1 < count {
            let next_target = start + cadence * (seq as u32 + 1);
            loop {
                if cancel.load(Ordering::Relaxed) || stop.is_some_and(|s| s.load(Ordering::Relaxed))
                {
                    break;
                }
                drain_replies(&sock, &mut acked, &mut received, &mut rbuf);
                let now = Instant::now();
                if now >= next_target {
                    break;
                }
                let wait = next_target
                    .duration_since(now)
                    .min(Duration::from_millis(10));
                std::thread::sleep(wait);
            }
        }
    }

    // Drain in-flight replies for up to 1000ms (exiting immediately once all replies arrive).
    let drain_deadline = Instant::now() + Duration::from_millis(1000);
    while received < sent && Instant::now() < drain_deadline && !cancel.load(Ordering::Relaxed) {
        drain_replies(&sock, &mut acked, &mut received, &mut rbuf);
        if received >= sent {
            break;
        }
        std::thread::sleep(Duration::from_millis(10));
    }

    if cancel.load(Ordering::Relaxed) || sent == 0 {
        return None;
    }
    let loss_pct = ((sent.saturating_sub(received)) as f64 / sent as f64) * 100.0;
    Some((loss_pct, sent, received))
}

/// Resolve `host_port` (e.g. `"stun.cloudflare.com:3478"`) and measure UDP STUN packet loss.
pub fn measure_udp_stun_loss(
    host_port: &str,
    count: usize,
    interval_ms: u64,
    cancel: &AtomicBool,
) -> Option<f64> {
    let addr = resolve_udp_addr(host_port)?;
    measure_udp_stun_loss_addr(addr, count, interval_ms, cancel, None).map(|(loss, _, _)| loss)
}

/// Lightweight background UDP STUN prober measuring loaded packet loss during an active
/// Download or Upload phase, synchronized to `phase_t0` and `warmup_ms`.
struct LoadedLossProbe {
    stop_flag: Arc<AtomicBool>,
    done_flag: Arc<AtomicBool>,
    sent_times: Arc<Mutex<Vec<Instant>>>,
    acked_flags: Arc<Mutex<Vec<bool>>>,
    phase_t0_slot: Arc<Mutex<Option<Instant>>>,
    fallback_t0: Instant,
    warmup_ms: Arc<AtomicU64>,
    handle: Option<std::thread::JoinHandle<()>>,
}

impl LoadedLossProbe {
    fn start(
        host_port: &str,
        interval_ms: u64,
        cancel: Arc<AtomicBool>,
        phase_t0_slot: Arc<Mutex<Option<Instant>>>,
        warmup_ms: Arc<AtomicU64>,
    ) -> Self {
        let stop_flag = Arc::new(AtomicBool::new(false));
        let done_flag = Arc::new(AtomicBool::new(false));
        let sent_times = Arc::new(Mutex::new(Vec::with_capacity(512)));
        let acked_flags = Arc::new(Mutex::new(Vec::with_capacity(512)));
        let fallback_t0 = Instant::now();

        let stop_bg = stop_flag.clone();
        let done_bg = done_flag.clone();
        let sent_bg = sent_times.clone();
        let acked_bg = acked_flags.clone();
        let target = host_port.to_string();
        let cadence = Duration::from_millis(interval_ms.max(10));

        let handle = std::thread::spawn(move || {
            if let Some(addr) = resolve_udp_addr(&target) {
                if let Some(sock) = bind_connected_udp(addr) {
                    let salt = next_stun_salt();
                    let mut rbuf = [0u8; 512];
                    let mut next_tick = Instant::now();
                    let mut seq: u32 = 0;

                    let drain = |sock: &UdpSocket,
                                 acked_bg: &Arc<Mutex<Vec<bool>>>,
                                 rbuf: &mut [u8]| {
                        loop {
                            match sock.recv(rbuf) {
                                Ok(n) => {
                                    if let Some(s) = parse_stun_binding_response(&rbuf[..n], salt) {
                                        let mut guard = acked_bg.lock().unwrap();
                                        if let Some(slot) = guard.get_mut(s as usize) {
                                            *slot = true;
                                        }
                                    }
                                }
                                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                                Err(_) => break,
                            }
                        }
                    };

                    while !stop_bg.load(Ordering::Relaxed) && !cancel.load(Ordering::Relaxed) {
                        let now = Instant::now();
                        if now >= next_tick {
                            let pkt = build_stun_binding_request(salt, seq);
                            if sock.send(&pkt).is_ok() {
                                sent_bg.lock().unwrap().push(now);
                                acked_bg.lock().unwrap().push(false);
                                seq = seq.wrapping_add(1);
                            }
                            next_tick += cadence;
                            if next_tick < now {
                                next_tick = now + cadence;
                            }
                        }
                        drain(&sock, &acked_bg, &mut rbuf);
                        let sleep_dur = next_tick
                            .saturating_duration_since(Instant::now())
                            .min(Duration::from_millis(10));
                        if !sleep_dur.is_zero() {
                            std::thread::sleep(sleep_dur);
                        }
                    }

                    // Drain replies for in-flight packets sent near the end of the phase.
                    let deadline = Instant::now() + Duration::from_millis(500);
                    while Instant::now() < deadline && !cancel.load(Ordering::Relaxed) {
                        drain(&sock, &acked_bg, &mut rbuf);
                        let all_acked = acked_bg.lock().unwrap().iter().all(|&a| a);
                        if all_acked {
                            break;
                        }
                        std::thread::sleep(Duration::from_millis(10));
                    }
                }
            }
            done_bg.store(true, Ordering::Relaxed);
        });

        Self {
            stop_flag,
            done_flag,
            sent_times,
            acked_flags,
            phase_t0_slot,
            fallback_t0,
            warmup_ms,
            handle: Some(handle),
        }
    }

    fn signal_stop(&self) {
        self.stop_flag.store(true, Ordering::Relaxed);
    }

    fn stop_and_loss(mut self) -> Option<f64> {
        self.stop_flag.store(true, Ordering::Relaxed);
        let deadline = Instant::now() + Duration::from_millis(550);
        while !self.done_flag.load(Ordering::Relaxed) && Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(10));
        }
        if let Some(h) = self.handle.take() {
            if h.is_finished() {
                let _ = h.join();
            }
        }
        let drain_end = Instant::now();
        // Only score packets that had >= 1000ms to complete a round-trip before drain ended,
        // so packets still in flight under severe (500-900ms) bufferbloat aren't miscounted as lost.
        let safe_cutoff = drain_end.checked_sub(Duration::from_millis(1000));

        let base_t0 = self
            .phase_t0_slot
            .lock()
            .unwrap()
            .unwrap_or(self.fallback_t0);
        let warmup_secs = self.warmup_ms.load(Ordering::Relaxed) as f64 / 1000.0;
        let times = self.sent_times.lock().unwrap();
        let acked = self.acked_flags.lock().unwrap();
        let n = times.len().min(acked.len());
        if n == 0 {
            return None;
        }

        let mut steady_sent = 0usize;
        let mut steady_recv = 0usize;
        let mut phase_sent = 0usize;
        let mut phase_recv = 0usize;

        for i in 0..n {
            if let Some(cutoff) = safe_cutoff {
                if times[i] > cutoff {
                    continue;
                }
            }
            if times[i] >= base_t0 {
                phase_sent += 1;
                if acked[i] {
                    phase_recv += 1;
                }
                if times[i].duration_since(base_t0).as_secs_f64() >= warmup_secs {
                    steady_sent += 1;
                    if acked[i] {
                        steady_recv += 1;
                    }
                }
            }
        }

        let (sent, recv) = if steady_sent >= 10 {
            (steady_sent, steady_recv)
        } else if phase_sent >= 10 {
            (phase_sent, phase_recv)
        } else {
            return None;
        };
        Some(((sent - recv) as f64 / sent as f64) * 100.0)
    }
}
/// Fixed-cadence overlapped loaded-latency prober.
///
/// Uses a pool of 6 pre-warmed keep-alive HTTP workers dispatched on a strict wall-clock
/// cadence (`interval_ms`). Unlike a single sequential loop, probes continue launching on
/// schedule even while an earlier probe is stalled inside a heavy bufferbloat spike —
/// eliminating length-biased under-sampling of spikes — and results are ordered by launch
/// timestamp against the transfer phase's synchronized `phase_t0` and `warmup_ms`.
struct LoadedLatencyProbe {
    stop_flag: Arc<AtomicBool>,
    active_threads: Arc<AtomicUsize>,
    samples: Arc<Mutex<Vec<(Instant, f64)>>>,
    timeout_count: Arc<AtomicUsize>,
    phase_t0_slot: Arc<Mutex<Option<Instant>>>,
    fallback_t0: Instant,
    warmup_ms: Arc<AtomicU64>,
    handles: Vec<std::thread::JoinHandle<()>>,
}

impl LoadedLatencyProbe {
    fn start(
        runner: SpeedTestRunner,
        is_download: bool,
        interval_ms: u64,
        phase_t0_slot: Arc<Mutex<Option<Instant>>>,
        warmup_ms: Arc<AtomicU64>,
    ) -> Self {
        const PROBE_WORKERS: usize = 6;

        let stop_flag = Arc::new(AtomicBool::new(false));
        let active_threads = Arc::new(AtomicUsize::new(0));
        let samples = Arc::new(Mutex::new(Vec::new()));
        let timeout_count = Arc::new(AtomicUsize::new(0));
        let fallback_t0 = Instant::now();

        // Zero-capacity rendezvous channel: `try_send` delivers a tick immediately ONLY when an
        // idle worker is waiting, so ticks never queue up during spikes to fire later in calm lulls.
        let (tx, rx) = mpsc::sync_channel::<Instant>(0);
        let shared_rx = Arc::new(Mutex::new(rx));
        let mut handles = Vec::with_capacity(PROBE_WORKERS + 1);

        // Spawn fixed-cadence pool of pre-warmed keep-alive probe workers.
        for _ in 0..PROBE_WORKERS {
            let stop_bg = stop_flag.clone();
            let active_bg = active_threads.clone();
            let samples_bg = samples.clone();
            let timeouts_bg = timeout_count.clone();
            let t0_slot_bg = phase_t0_slot.clone();
            let warmup_bg = warmup_ms.clone();
            let rx_bg = shared_rx.clone();
            let runner_bg = runner.clone();

            active_bg.fetch_add(1, Ordering::Relaxed);
            handles.push(std::thread::spawn(move || {
                // 5s timeout captures severe Grade-F spikes (2-4.5s) instead of silently dropping them.
                let ag = SpeedTestRunner::build_agent(5);

                let call_probe = || {
                    SpeedTestRunner::apply_browser_headers(ag.get(PING))
                        .call()
                        .ok()
                        .filter(|r| r.status() == 200)
                        .ok_or(())
                };
                let warmed = match call_probe() {
                    Ok(resp) if resp.status() == 200 => {
                        let _ =
                            std::io::copy(&mut resp.into_reader().take(4096), &mut std::io::sink());
                        true
                    }
                    _ => false,
                };

                loop {
                    let launch_inst = {
                        let guard = rx_bg.lock().unwrap();
                        match guard.recv() {
                            Ok(ts) => ts,
                            Err(_) => break,
                        }
                    };
                    if stop_bg.load(Ordering::Relaxed) || runner_bg.is_cancelled() {
                        break;
                    }
                    let t0 = Instant::now();
                    let sample_ms = match call_probe() {
                        Ok(resp) if resp.status() == 200 => {
                            let server_ms = resp
                                .header("server-timing")
                                .and_then(parse_server_timing_ms);
                            let _ = std::io::copy(
                                &mut resp.into_reader().take(4096),
                                &mut std::io::sink(),
                            );
                            let raw_ms = t0.elapsed().as_secs_f64() * 1000.0;
                            let ms = match server_ms {
                                Some(srv) if srv >= 0.0 && srv < raw_ms => (raw_ms - srv).max(0.1),
                                _ => raw_ms,
                            };
                            Some(ms)
                        }
                        _ => {
                            let probe_dur = t0.elapsed();
                            if warmed
                                && probe_dur >= Duration::from_millis(4500)
                                && !stop_bg.load(Ordering::Relaxed)
                                && !runner_bg.is_cancelled()
                            {
                                timeouts_bg.fetch_add(1, Ordering::Relaxed);
                                Some(probe_dur.as_secs_f64() * 1000.0)
                            } else {
                                None
                            }
                        }
                    };

                    if let Some(ms) = sample_ms {
                        let base_t0 = t0_slot_bg.lock().unwrap().unwrap_or(fallback_t0);
                        let warmup_secs = warmup_bg.load(Ordering::Relaxed) as f64 / 1000.0;
                        let med = {
                            let mut guard = samples_bg.lock().unwrap();
                            guard.push((launch_inst, ms));
                            let mut rel: Vec<(f64, f64)> = guard
                                .iter()
                                .filter(|&&(inst, _)| inst >= base_t0)
                                .map(|&(inst, v)| (inst.duration_since(base_t0).as_secs_f64(), v))
                                .collect();
                            rel.sort_by(|a, b| {
                                a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal)
                            });
                            compute_loaded_stats(&rel, warmup_secs)
                                .map(|s| s.median_ms)
                                .unwrap_or(ms)
                        };
                        let mut st = runner_bg.state.lock().unwrap();
                        if is_download {
                            st.down_latency_val = format!("{med:.1}");
                        } else {
                            st.up_latency_val = format!("{med:.1}");
                        }
                        st.live_loaded_lat_samples.push(ms);
                        if st.live_loaded_lat_samples.len() > 64 {
                            let drain = st.live_loaded_lat_samples.len() - 64;
                            st.live_loaded_lat_samples.drain(0..drain);
                        }
                        st.live_run_loaded_samples.push(ms);
                        if st.live_run_loaded_samples.len() > 128 {
                            let drain = st.live_run_loaded_samples.len() - 128;
                            st.live_run_loaded_samples.drain(0..drain);
                        }
                        if let Some(idle) = st.live_idle_ping_ms {
                            st.live_loaded_bloat_ms = Some((med - idle).max(0.0));
                        }
                    }
                }
                active_bg.fetch_sub(1, Ordering::Relaxed);
            }));
        }

        // Fixed-cadence ticker thread dispatches a probe launch strictly every `interval_ms`.
        let stop_tick = stop_flag.clone();
        let active_tick = active_threads.clone();
        let runner_tick = runner;
        let cadence = Duration::from_millis(interval_ms.max(50));
        active_tick.fetch_add(1, Ordering::Relaxed);
        handles.push(std::thread::spawn(move || {
            let mut next_tick = Instant::now();
            while !stop_tick.load(Ordering::Relaxed) && !runner_tick.is_cancelled() {
                let now = Instant::now();
                if now >= next_tick {
                    if let Err(mpsc::TrySendError::Disconnected(_)) = tx.try_send(now) {
                        break;
                    }
                    next_tick += cadence;
                    if next_tick < now {
                        next_tick = now + cadence;
                    }
                } else {
                    let wait = next_tick.duration_since(now).min(Duration::from_millis(20));
                    std::thread::sleep(wait);
                }
            }
            drop(tx);
            active_tick.fetch_sub(1, Ordering::Relaxed);
        }));

        Self {
            stop_flag,
            active_threads,
            samples,
            timeout_count,
            phase_t0_slot,
            fallback_t0,
            warmup_ms,
            handles,
        }
    }

    fn signal_stop(&self) {
        self.stop_flag.store(true, Ordering::Relaxed);
    }

    fn stop_and_stats(mut self) -> Option<LoadedLatencyStats> {
        self.stop_flag.store(true, Ordering::Relaxed);
        let handles = std::mem::take(&mut self.handles);
        join_with_grace(&self.active_threads, handles, 350);

        let base_t0 = self
            .phase_t0_slot
            .lock()
            .unwrap()
            .unwrap_or(self.fallback_t0);
        let warmup_secs = self.warmup_ms.load(Ordering::Relaxed) as f64 / 1000.0;
        let guard = self.samples.lock().unwrap();
        let mut ordered: Vec<(f64, f64)> = guard
            .iter()
            .filter(|&&(inst, _)| inst >= base_t0)
            .map(|&(inst, ms)| (inst.duration_since(base_t0).as_secs_f64(), ms))
            .collect();
        if ordered.is_empty() {
            ordered = guard
                .iter()
                .map(|&(inst, ms)| {
                    (
                        inst.saturating_duration_since(self.fallback_t0)
                            .as_secs_f64(),
                        ms,
                    )
                })
                .collect();
        }
        ordered.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        compute_loaded_stats_with_timeouts(
            &ordered,
            warmup_secs,
            self.timeout_count.load(Ordering::Relaxed),
        )
    }
}

// Reserve before making a request. Parallel transfers share a fixed payload
// budget. A failed or interrupted request never gets an automatic retry.
pub(crate) fn reserve(remaining: &AtomicU64, requested: u64) -> u64 {
    let previous = remaining
        .fetch_update(Ordering::Relaxed, Ordering::Relaxed, |n| {
            Some(n.saturating_sub(requested))
        })
        .unwrap();
    previous.min(requested)
}
