//! Fixed endpoints only. A quick run may switch until it has a download.
use crate::engine::{
    parse_server_timing_ms, IdleMeasurement, RunnerState, SpeedTestRunner, TestError, TestOptions,
    TestPhase, TestResult, DOWNLOAD, PING, UPLOAD,
};
use std::{
    io::Read,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc,
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};

const TOKYO: &str = "https://librespeed.a573.net/backend";
const AMSTERDAM: &str = "https://ams.speedtest.clouvider.net/backend";
const SINGAPORE: &str = "https://sin-speed.hetzner.com/1GB.bin";
const MIB: u64 = 1 << 20;
const PROBE: Duration = Duration::from_millis(2500);

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub enum Node {
    #[serde(rename = "cloudflare")]
    Cloudflare,
    #[serde(rename = "libre-tokyo")]
    Tokyo,
    #[serde(rename = "libre-amsterdam")]
    Amsterdam,
    #[serde(rename = "hetzner-sin")]
    Singapore,
}

impl Node {
    fn libre_base(self) -> &'static str {
        match self {
            Self::Tokyo => TOKYO,
            Self::Amsterdam => AMSTERDAM,
            _ => unreachable!(),
        }
    }

    fn headers(self, req: ureq::Request) -> ureq::Request {
        if self == Self::Cloudflare {
            SpeedTestRunner::apply_browser_headers(req)
        } else {
            req.set("Cache-Control", "no-cache")
        }
    }

    pub fn ping(self, ag: &ureq::Agent, timeout: Duration) -> Result<Option<f64>, TestError> {
        let req = match self {
            Self::Cloudflare => ag.get(PING),
            Self::Singapore => ag.get(SINGAPORE).set("Range", "bytes=0-0"),
            _ => ag.get(&format!("{}/empty.php", self.libre_base())),
        };
        let resp = self
            .headers(req)
            .timeout(timeout)
            .call()
            .map_err(|e| match e {
                ureq::Error::Status(401 | 403, _) => TestError::Permission(e.to_string()),
                _ => TestError::Other(e.to_string()),
            })?;
        let size = u64::from(self == Self::Singapore);
        if (size == 1 && !self.valid_download(&resp, 1)) || (size == 0 && resp.status() != 200) {
            return Err(TestError::Other("Unexpected probe status".into()));
        }
        let timing = resp
            .header("server-timing")
            .and_then(parse_server_timing_ms);
        // empty.php returns text/html even for a valid zero-length response.
        if !body_is(resp, size) {
            return Err(TestError::Other("Unexpected probe body".into()));
        }
        Ok(timing)
    }

    pub fn download_size(self, reserved: u64) -> u64 {
        match self {
            Self::Tokyo | Self::Amsterdam => reserved / MIB * MIB,
            _ => reserved,
        }
    }

    pub fn download(self, ag: &ureq::Agent, bytes: u64) -> ureq::Request {
        self.headers(match self {
            Self::Cloudflare => ag.get(&format!("{DOWNLOAD}?bytes={bytes}")),
            Self::Singapore => ag
                .get(SINGAPORE)
                .set("Range", &format!("bytes=0-{}", bytes - 1)),
            _ => {
                let nonce = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_nanos();
                ag.get(&format!(
                    "{}/garbage.php?ckSize={}&r={nonce}",
                    self.libre_base(),
                    bytes / MIB
                ))
            }
        })
    }

    pub fn valid_download(self, resp: &ureq::Response, bytes: u64) -> bool {
        if let Some(len) = resp.header("content-length") {
            if len.parse::<u64>() != Ok(bytes) {
                return false;
            }
        }
        let mime = resp.content_type();
        match self {
            Self::Cloudflare => resp.status() == 200 && mime != "text/html",
            Self::Singapore => {
                resp.status() == 206
                    && resp.header("content-range")
                        == Some(format!("bytes 0-{}/1073741824", bytes - 1).as_str())
            }
            _ => resp.status() == 200 && mime == "application/octet-stream",
        }
    }

    pub fn upload(self, ag: &ureq::Agent) -> ureq::Request {
        self.headers(match self {
            Self::Cloudflare => ag.post(UPLOAD),
            Self::Singapore => unreachable!(),
            _ => ag.post(&format!("{}/empty.php", self.libre_base())),
        })
    }
}

pub fn body_is(resp: ureq::Response, size: u64) -> bool {
    std::io::copy(&mut resp.into_reader().take(size + 1), &mut std::io::sink()).ok() == Some(size)
}

const HIGH_LATENCY_MS: f64 = 300.0;

struct Candidate {
    idle: IdleMeasurement,
    agent: ureq::Agent,
}

impl SpeedTestRunner {
    // Share cancellation, but never publish progress from competing servers.
    fn probe_nodes(
        &self,
        opts: TestOptions,
        nodes: Vec<(Node, ureq::Agent)>,
        warm: bool,
    ) -> Vec<Candidate> {
        *self.state.lock().unwrap() = RunnerState {
            phase: TestPhase::Selecting,
            ..Default::default()
        };
        std::thread::scope(|scope| {
            let handles: Vec<_> = nodes
                .into_iter()
                .map(|(node, agent)| {
                    let probe = SpeedTestRunner {
                        cancel_flag: self.cancel_flag.clone(),
                        ..SpeedTestRunner::new()
                    };
                    scope.spawn(move || {
                        if probe.is_cancelled() {
                            return None;
                        }
                        if !warm {
                            node.ping(&agent, PROBE).ok()?;
                        }
                        let idle = probe.measure_idle(opts, node, &agent).ok()?;
                        Some(Candidate { idle, agent })
                    })
                })
                .collect();
            handles
                .into_iter()
                .filter_map(|h| h.join().ok().flatten())
                .collect()
        })
    }

    pub fn run(&self, opts: TestOptions) -> Result<TestResult, TestError> {
        let budget = Arc::new(AtomicU64::new(opts.max_down_bytes));
        if opts.bufferbloat_mode {
            let idle = self.measure_idle(opts, Node::Cloudflare, &Self::build_agent(8))?;
            return self.run_at(opts, idle, budget);
        }
        let nodes = [Node::Cloudflare, Node::Tokyo, Node::Amsterdam]
            .into_iter()
            .map(|node| (node, Self::build_agent(3)))
            .collect();
        let mut candidates = self.probe_nodes(opts, nodes, false);
        let priority = |c: &Candidate| {
            let ms = c.idle.ping_ms;
            if c.idle.node == Node::Cloudflare && ms <= HIGH_LATENCY_MS {
                ms - 15.0
            } else {
                ms
            }
        };
        candidates.sort_by(|a, b| priority(a).total_cmp(&priority(b)));

        // Confirm the winner immediately before transferring data. If it slowed
        // down, compare fresh medians once, keeping its own samples as a fallback.
        let mut confirmed = false;
        while !candidates.is_empty() && budget.load(Ordering::Relaxed) >= MIB {
            if self.is_cancelled() {
                return Err(TestError::Cancelled);
            }
            let mut winner = candidates.remove(0);
            if !confirmed {
                let Ok(idle) = self.measure_idle(opts, winner.idle.node, &winner.agent) else {
                    continue;
                };
                winner.idle = idle;
                if winner.idle.ping_ms > HIGH_LATENCY_MS && !candidates.is_empty() {
                    let remaining = candidates
                        .into_iter()
                        .map(|c| (c.idle.node, c.agent))
                        .collect();
                    candidates = self.probe_nodes(opts, remaining, true);
                    candidates.push(winner);
                    candidates.sort_by(|a, b| a.idle.ping_ms.total_cmp(&b.idle.ping_ms));
                    confirmed = true;
                    continue;
                }
            }
            let attempt = self.run_at(opts, winner.idle, budget.clone());
            if attempt.is_ok() || self.is_cancelled() {
                return attempt;
            }
        }
        if self.is_cancelled() {
            return Err(TestError::Cancelled);
        }
        if budget.load(Ordering::Relaxed) < MIB {
            return Err(TestError::Other("Budget exhausted".into()));
        }
        let idle = self.measure_idle(opts, Node::Singapore, &Self::build_agent(3))?;
        self.run_at(
            TestOptions {
                download_only: true,
                ..opts
            },
            idle,
            budget,
        )
    }
}
