// Adapted from picogeeks/blip v0.12.0, plus tests specific to this build.

#[test]
fn test_compute_latency_stats() {
    use crate::engine::compute_latency_stats;

    assert!(compute_latency_stats(&[], 5).is_none());

    let (med, min, max, jit, loss) = compute_latency_stats(&[10.0], 0).unwrap();
    assert!((med - 10.0).abs() < 1e-6);
    assert!((min - 10.0).abs() < 1e-6);
    assert!((max - 10.0).abs() < 1e-6);
    assert!((jit - 0.0).abs() < 1e-6);
    assert!((loss - 0.0).abs() < 1e-6);

    // Consecutive diffs: |20-10|=10, |15-20|=5, |25-15|=10 -> avg = 25/3
    // Sorted: [10, 15, 20, 25] -> even-length median = (15 + 20) / 2 = 17.5
    let (med, min, max, jit, loss) = compute_latency_stats(&[10.0, 20.0, 15.0, 25.0], 1).unwrap();
    assert!((med - 17.5).abs() < 1e-6);
    assert!((min - 10.0).abs() < 1e-6);
    assert!((max - 25.0).abs() < 1e-6);
    assert!((jit - (25.0 / 3.0)).abs() < 1e-6);
    assert!((loss - 20.0).abs() < 1e-6);
}

#[test]
fn test_adaptive_target_streams_and_steady_state_mbps() {
    use crate::engine::{adaptive_target_streams, compute_steady_state_mbps};

    assert_eq!(adaptive_target_streams(1.5), 2);
    assert_eq!(adaptive_target_streams(7.9), 2);
    assert_eq!(adaptive_target_streams(10.0), 4);
    assert_eq!(adaptive_target_streams(20.0), 4);
    assert_eq!(adaptive_target_streams(150.0), 6);
    assert_eq!(adaptive_target_streams(750.0), 8);

    // Zero bytes always returns 0.0
    assert_eq!(compute_steady_state_mbps(&[], 0, 5.0), 0.0);

    // Warmup (<1.2s) + outlier spike/dip are trimmed out of steady-state mean
    let mut slices = vec![(0.2, 50.0), (0.5, 150.0), (0.9, 400.0), (1.1, 600.0)];
    // 20 steady-state slices: 18 at 900.0 Mbps, 1 low outlier (100.0), 1 high outlier (1800.0)
    slices.push((1.3, 100.0));
    for i in 0..18 {
        slices.push((1.4 + i as f64 * 0.1, 900.0));
    }
    slices.push((3.5, 1800.0));

    let mbps = compute_steady_state_mbps(&slices, 300_000_000, 3.6);
    assert!((mbps - 900.0).abs() < 1e-6, "expected 900.0, got {mbps}");

    // Short/ultra-slow fallback when < 6 slices exist
    let short_slices = vec![(0.5, 1.0), (1.0, 2.0)];
    let fallback_mbps = compute_steady_state_mbps(&short_slices, 500_000, 2.0);
    assert!(
        (fallback_mbps - 2.0).abs() < 1e-6,
        "expected 2.0, got {fallback_mbps}"
    );

    // Zero-byte draining ticks between bursts must NOT be discarded
    let mut bursty = Vec::new();
    for i in 0..20 {
        let t = 1.3 + i as f64 * 0.1;
        // Alternating 100.0 Mbps and 0.0 Mbps -> true average is 50.0 Mbps
        bursty.push((t, if i % 2 == 0 { 100.0 } else { 0.0 }));
    }
    let bursty_mbps = compute_steady_state_mbps(&bursty, 12_500_000, 3.3);
    assert!(
        (bursty_mbps - 50.0).abs() < 1e-6,
        "expected 50.0, got {bursty_mbps}"
    );
}

#[test]
fn test_upload_reader_stop_aborts_std_io_copy_immediately() {
    use crate::engine::{SpeedTestRunner, UploadStreamReader};
    use std::sync::atomic::{AtomicBool, AtomicU64};
    use std::sync::Arc;

    let runner = SpeedTestRunner::new();
    let total = Arc::new(AtomicU64::new(0));
    let stop = Arc::new(AtomicBool::new(true));
    let fb = Arc::new(AtomicBool::new(false));
    let fill = Arc::new(vec![b'0'; 4096]);

    let mut reader = UploadStreamReader::new(100_000, runner, total, stop, fb, fill);
    // std::io::copy retries ErrorKind::Interrupted forever; verify we exit immediately.
    let err = std::io::copy(&mut reader, &mut std::io::sink()).unwrap_err();
    assert_eq!(err.kind(), std::io::ErrorKind::ConnectionAborted);
}

#[test]
fn test_compute_loaded_stats_warmup_and_p95() {
    use crate::bufferbloat::compute_loaded_stats;

    assert!(compute_loaded_stats(&[], 1.2).is_none());

    // 3 warmup samples (huge handshake spikes) + 20 steady-state samples
    let mut samples = vec![(0.1, 900.0), (0.4, 800.0), (0.9, 700.0)];
    for i in 0..19 {
        samples.push((1.3 + i as f64 * 0.1, 20.0));
    }
    samples.push((3.5, 200.0)); // 95th/max spike

    let st = compute_loaded_stats(&samples, 1.2).unwrap();
    assert_eq!(st.sample_count, 20);
    assert_eq!(st.timeout_count, 0);
    assert_eq!(st.min_ms, 20.0);
    assert_eq!(st.median_ms, 20.0);
    assert_eq!(st.max_ms, 200.0);
    assert_eq!(st.mean_ms, 29.0);
    // Hyndman & Fan Type 7 linear interpolation: pos = 0.95 * 19 = 18.05
    // -> 20.0 + 0.05 * (200.0 - 20.0) = 29.0
    assert_eq!(st.p95_ms, 29.0);

    // Bloated link with only 6 steady samples (>= 4) must NOT fall back to warmup!
    let bloated = vec![
        (0.2, 12.0),
        (0.6, 14.0),
        (1.5, 400.0),
        (2.0, 420.0),
        (2.5, 450.0),
        (3.0, 410.0),
        (3.5, 430.0),
        (4.0, 460.0),
    ];
    let st_bloated = compute_loaded_stats(&bloated, 1.2).unwrap();
    assert_eq!(st_bloated.sample_count, 6);
    assert!(st_bloated.median_ms >= 400.0);

    // Fallback when < 4 steady-state samples exist
    let small = vec![(0.2, 10.0), (0.5, 30.0), (0.8, 50.0)];
    let st_small = compute_loaded_stats(&small, 1.2).unwrap();
    assert_eq!(st_small.sample_count, 3);
    assert_eq!(st_small.mean_ms, 30.0);
}

#[test]
fn test_early_cap_steady_state_excludes_warmup() {
    use crate::engine::compute_steady_state_mbps_with_warmup;

    // Simulate a multi-gigabit link hitting safety cap at t = 1.9s:
    // 10 slow-start slices (t < 1.2s at 200 Mbps) + 7 steady slices (t >= 1.2s at 2000 Mbps).
    let mut slices = Vec::new();
    for i in 1..=10 {
        slices.push((i as f64 * 0.1, 200.0));
    }
    for i in 0..7 {
        slices.push((1.2 + i as f64 * 0.1, 2000.0));
    }
    let mbps = compute_steady_state_mbps_with_warmup(&slices, 200_000_000, 1.9, 1.2);
    assert!(
        (mbps - 2000.0).abs() < 1e-6,
        "expected steady-state 2000 Mbps without slow-start dilution, got {mbps}"
    );

    // Very short capped run (< 1.2s total): skip initial 30% slow-start ramp-up
    let short_slices = vec![
        (0.1, 100.0),
        (0.2, 200.0),
        (0.3, 1000.0),
        (0.4, 1000.0),
        (0.5, 1000.0),
        (0.6, 1000.0),
        (0.7, 1000.0),
        (0.8, 1000.0),
    ];
    let short_mbps = compute_steady_state_mbps_with_warmup(&short_slices, 80_000_000, 0.8, 1.2);
    assert!(
        (short_mbps - 1000.0).abs() < 1e-6,
        "expected 30% ramp-up skip to yield 1000 Mbps, got {short_mbps}"
    );
}

#[test]
fn test_upload_helpers_incompressible_and_chunk_sizing() {
    use crate::engine::{
        adaptive_upload_chunk_bytes, compute_upload_acked_mbps, generate_incompressible_buf,
    };
    use std::collections::HashSet;

    let buf = generate_incompressible_buf(65_536);
    assert_eq!(buf.len(), 65_536);
    let distinct: HashSet<u8> = buf.iter().copied().collect();
    assert!(
        distinct.len() > 240,
        "expected near-uniform byte distribution, got {} distinct bytes",
        distinct.len()
    );
    // Ensure not trivially repeating every 256 bytes
    assert_ne!(&buf[0..32], &buf[256..288]);

    // Throughput-scaled upload chunk sizes (decimal SI bytes, M3 ladder)
    assert_eq!(adaptive_upload_chunk_bytes(2.0), 128_000);
    assert_eq!(adaptive_upload_chunk_bytes(10.0), 256_000);
    assert_eq!(adaptive_upload_chunk_bytes(35.0), 512_000);
    assert_eq!(adaptive_upload_chunk_bytes(100.0), 1_000_000);
    assert_eq!(adaptive_upload_chunk_bytes(300.0), 4_000_000);
    assert_eq!(adaptive_upload_chunk_bytes(800.0), 8_000_000);
    assert_eq!(adaptive_upload_chunk_bytes(2000.0), 16_000_000);
    assert_eq!(adaptive_upload_chunk_bytes(4000.0), 24_000_000);

    // OLS Server-ACK upload slope: constant 50 Mbps (6.25 MB/s) after 1.2s warmup,
    // ignoring noisy slow-start points prior to 1.2s.
    let acks = vec![
        (0.2, 128_000),
        (0.6, 512_000),
        (1.5, 5_000_000),
        (2.3, 10_000_000),
        (3.1, 15_000_000),
        (3.9, 20_000_000),
        (4.7, 25_000_000),
    ];
    let mbps = compute_upload_acked_mbps(&acks, 1.2).expect("OLS slope should succeed");
    assert!(
        (mbps - 50.0).abs() < 1e-6,
        "expected exact 50.0 Mbps OLS slope, got {mbps}"
    );
    // Too few steady ACKs -> None (triggers steady-state fallback)
    assert!(compute_upload_acked_mbps(&[(0.5, 100_000), (1.5, 200_000)], 1.2).is_none());
}

#[test]
fn test_udp_stun_packet_loss_mock_zero_and_ten_percent() {
    use crate::engine::measure_udp_stun_loss_addr;
    use std::net::UdpSocket;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::time::Duration;

    let spawn_mock_stun = |drop_every_nth: Option<usize>| {
        let srv = UdpSocket::bind("127.0.0.1:0").unwrap();
        let addr = srv.local_addr().unwrap();
        srv.set_read_timeout(Some(Duration::from_millis(50)))
            .unwrap();
        let stop = Arc::new(AtomicBool::new(false));
        let stop_bg = stop.clone();
        let handle = std::thread::spawn(move || {
            let mut buf = [0u8; 256];
            let mut seen = 0usize;
            while !stop_bg.load(Ordering::Relaxed) {
                match srv.recv_from(&mut buf) {
                    Ok((n, peer)) if n >= 20 && buf[0] == 0x00 && buf[1] == 0x01 => {
                        seen += 1;
                        if drop_every_nth.is_some_and(|k| seen.is_multiple_of(k)) {
                            continue;
                        }
                        // Send a valid RFC 5389 Binding Success Response echoing cookie + TxID.
                        let mut resp = [0u8; 20];
                        resp[0] = 0x01;
                        resp[1] = 0x01;
                        resp[4..20].copy_from_slice(&buf[4..20]);
                        let _ = srv.send_to(&resp, peer);
                    }
                    _ => {}
                }
            }
        });
        (addr, stop, handle)
    };

    let cancel = AtomicBool::new(false);

    // 0% loss mock
    let (addr0, stop0, h0) = spawn_mock_stun(None);
    let (loss0, sent0, recv0) = measure_udp_stun_loss_addr(addr0, 20, 2, &cancel, None).unwrap();
    stop0.store(true, Ordering::Relaxed);
    let _ = h0.join();
    assert_eq!(sent0, 20);
    assert_eq!(recv0, 20);
    assert!((loss0 - 0.0).abs() < 1e-6, "expected 0% loss, got {loss0}");

    // Exact 10% simulated packet drop (drops 2 out of 20 packets)
    let (addr10, stop10, h10) = spawn_mock_stun(Some(10));
    let (loss10, sent10, recv10) =
        measure_udp_stun_loss_addr(addr10, 20, 2, &cancel, None).unwrap();
    stop10.store(true, Ordering::Relaxed);
    let _ = h10.join();
    assert_eq!(sent10, 20);
    assert_eq!(recv10, 18);
    assert!(
        (loss10 - 10.0).abs() < 1e-6,
        "expected 10% loss, got {loss10}"
    );
}

#[test]
fn test_resolve_idle_packet_loss_chain() {
    use crate::engine::resolve_idle_packet_loss;

    // Healthy UDP takes top priority
    assert_eq!(
        resolve_idle_packet_loss(Some(0.5), Some(2.0), 0.0),
        (0.5, "udp".to_string())
    );
    // Firewalled UDP (100% loss while HTTP succeeded) falls through to ICMP
    assert_eq!(
        resolve_idle_packet_loss(Some(100.0), Some(2.0), 0.0),
        (2.0, "icmp".to_string())
    );
    // Both UDP and ICMP firewalled -> falls through to HTTP
    assert_eq!(
        resolve_idle_packet_loss(Some(100.0), Some(100.0), 0.0),
        (0.0, "http".to_string())
    );
    // No UDP -> ICMP -> HTTP
    assert_eq!(
        resolve_idle_packet_loss(None, Some(4.0), 0.0),
        (4.0, "icmp".to_string())
    );
    assert_eq!(
        resolve_idle_packet_loss(None, None, 6.25),
        (6.25, "http".to_string())
    );
    // Genuine total outage (UDP + HTTP both 100%) preserves UDP
    assert_eq!(
        resolve_idle_packet_loss(Some(100.0), Some(100.0), 100.0),
        (100.0, "udp".to_string())
    );
}

#[test]
fn fixed_quick_and_bounded_full() {
    let parse =
        |s: &str| crate::options(&s.split_whitespace().map(String::from).collect::<Vec<_>>());
    let opts = parse("--quick").unwrap();
    assert_eq!(
        (opts.max_down_bytes, opts.max_up_bytes),
        (250_000_000, 50_000_000)
    );
    assert_eq!(opts.duration_secs, 8);
    assert!(!opts.bufferbloat_mode);
    assert!(parse("--full 8 500 0 down").unwrap().download_only);
    for args in [
        "",
        "--quick --update",
        "--full 1 50 2 both",
        "--full 8 10001 2 both",
        "--full 8 500 17 both",
        "--full 8 500 0 other",
    ] {
        assert!(parse(args).is_none());
    }
}

#[test]
fn transfers_share_a_single_budget() {
    use std::sync::atomic::{AtomicU64, Ordering};
    let budget = AtomicU64::new(50000000);
    let total = std::thread::scope(|scope| {
        let workers: Vec<_> = (0..16)
            .map(|_| {
                scope.spawn(|| {
                    (0..20)
                        .map(|_| crate::engine::reserve(&budget, 512000))
                        .sum::<u64>()
                })
            })
            .collect();
        workers.into_iter().map(|w| w.join().unwrap()).sum::<u64>()
    });
    assert_eq!(total, 50000000);
    assert_eq!(budget.load(Ordering::Relaxed), 0);
}

#[test]
fn grade_requires_loaded_samples() {
    use crate::bufferbloat::compute_blip_score;
    assert!(compute_blip_score(20., None, None, None, None).is_none());
    let score = compute_blip_score(20., Some(21.), Some(22.), None, None).unwrap();
    assert_eq!(score.grade, "A+");
}

#[test]
#[ignore = "Explicit connectivity check only, transfers 1 KiB per direction"]
fn cloudflare_tls() {
    use std::io::Read;
    let agent = crate::agent_builder()
        .user_agent("TorliStats-Blip/0.1")
        .timeout(std::time::Duration::from_secs(8))
        .build();
    let response = agent
        .get("https://speed.cloudflare.com/__down?bytes=1024")
        .set("Accept", "*/*")
        .set("Accept-Language", "en-US,en;q=0.9")
        .set("Origin", "https://speed.cloudflare.com")
        .set("Referer", "https://speed.cloudflare.com/")
        .set("Cache-Control", "no-cache")
        .call()
        .unwrap();
    assert_eq!(response.status(), 200);
    let bytes =
        std::io::copy(&mut response.into_reader().take(1025), &mut std::io::sink()).unwrap();
    assert_eq!(bytes, 1024);
    let response = agent
        .post("https://speed.cloudflare.com/__up")
        .set("Accept", "*/*")
        .set("Accept-Language", "en-US,en;q=0.9")
        .set("Origin", "https://speed.cloudflare.com")
        .set("Referer", "https://speed.cloudflare.com/")
        .set("Cache-Control", "no-cache")
        .send_bytes(&[0; 1024])
        .unwrap();
    assert_eq!(response.status(), 200);
}
