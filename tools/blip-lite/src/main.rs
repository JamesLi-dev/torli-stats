mod bufferbloat;
mod engine;
mod quick;
mod routing;

use engine::{SpeedTestRunner, TestOptions};
use serde::Serialize;
use std::{
    process::ExitCode,
    sync::Arc,
    time::{Duration, Instant},
};

fn agent_builder() -> ureq::AgentBuilder {
    let connector = ureq::native_tls::TlsConnector::new().expect("system TLS unavailable");
    ureq::builder()
        .https_only(true)
        .redirects(0)
        .tls_connector(Arc::new(connector))
}

fn options(args: &[String]) -> Option<TestOptions> {
    let mut opts = TestOptions {
        duration_secs: 8,
        max_down_bytes: 250_000_000,
        max_up_bytes: 50_000_000,
        ..TestOptions::default()
    };
    match args {
        [flag] if flag == "--quick" => Some(opts),
        [flag, duration, mb, streams, direction] if flag == "--full" => {
            let duration = duration.parse::<u64>().ok()?;
            let mb = mb.parse::<u64>().ok()?;
            let streams = streams.parse::<usize>().ok()?;
            if !(2..=60).contains(&duration) || !(50..=10000).contains(&mb) || streams > 16 {
                return None;
            }
            opts.download_only = match direction.as_str() {
                "down" => true,
                "both" => false,
                _ => return None,
            };
            opts.bufferbloat_mode = true;
            opts.duration_secs = duration;
            opts.max_down_bytes = mb * 1_000_000;
            opts.max_up_bytes = opts.max_down_bytes;
            opts.streams = (streams > 0).then_some(streams);
            Some(opts)
        }
        _ => None,
    }
}

#[derive(Serialize)]
struct Sample {
    event: &'static str,
    phase: &'static str,
    node: Option<routing::Node>,
    elapsed_ms: u128,
    mbps: Option<f64>,
}
#[derive(Serialize)]
struct ResultEvent {
    event: &'static str,
    elapsed_ms: u128,
    score: Option<bufferbloat::BlipScore>,
    result: engine::TestResult,
}
#[derive(Serialize)]
struct Envelope<'a, T> {
    version: u8,
    id: &'a str,
    #[serde(flatten)]
    body: T,
}

fn emit(id: &str, body: impl Serialize) {
    let event = Envelope {
        version: 1,
        id,
        body,
    };
    println!("{}", serde_json::to_string(&event).expect("invalid event"));
}

fn error(id: &str, code: &str) -> ExitCode {
    emit(id, serde_json::json!({"event":"error", "code":code}));
    ExitCode::FAILURE
}

fn main() -> ExitCode {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let (id, flags) = match args.as_slice() {
        [flag, id, rest @ ..]
            if flag == "--id" && id.len() == 32 && id.bytes().all(|c| c.is_ascii_hexdigit()) =>
        {
            (id.as_str(), rest)
        }
        _ => ("standalone", args.as_slice()),
    };
    let Some(opts) = options(flags) else {
        error(id, "arguments");
        eprintln!("torli-blip --quick | --full SECONDS MB_PER_DIRECTION STREAMS_OR_0 both|down");
        return ExitCode::from(2);
    };
    let start = Instant::now();
    let runner = SpeedTestRunner::new();
    // Only the app owns an input pipe. EOF also stops work if the parent exits.
    if id != "standalone" {
        let control = runner.clone();
        std::thread::spawn(move || {
            use std::io::Read;
            let _ = std::io::stdin().read(&mut [0; 1]);
            control.cancel();
        });
    }
    let worker = runner.clone();
    let job = std::thread::spawn(move || worker.run(opts));
    let deadline = if opts.bufferbloat_mode {
        opts.duration_secs * 2 + 40
    } else {
        30
    };
    while !job.is_finished() {
        if start.elapsed() >= Duration::from_secs(deadline) {
            runner.cancel();
            return error(id, "timeout");
        }
        let st = runner.snapshot();
        let mbps = match st.phase {
            engine::TestPhase::Download => st.live_down_samples.last().copied(),
            engine::TestPhase::Upload => st.live_up_samples.last().copied(),
            _ => None,
        };
        emit(
            id,
            Sample {
                event: "sample",
                phase: st.phase.as_str(),
                node: st.node,
                elapsed_ms: start.elapsed().as_millis(),
                mbps,
            },
        );
        std::thread::sleep(Duration::from_millis(200));
    }
    match job.join() {
        Ok(Ok(result)) => {
            let score = bufferbloat::compute_blip_score(
                result.ping_ms,
                result.down_latency_ms,
                result.up_latency_ms,
                result.down_latency_stats.as_ref().map(|s| s.p95_ms),
                result.up_latency_stats.as_ref().map(|s| s.p95_ms),
            );
            emit(
                id,
                ResultEvent {
                    event: "result",
                    elapsed_ms: start.elapsed().as_millis(),
                    score,
                    result,
                },
            );
            ExitCode::SUCCESS
        }
        Ok(Err(engine::TestError::Cancelled)) => error(id, "cancelled"),
        Ok(Err(engine::TestError::Permission(_))) => error(id, "denied"),
        Ok(Err(_)) => error(id, "network"),
        Err(_) => error(id, "engine"),
    }
}

#[cfg(test)]
mod tests;
