use std::io::{BufRead, Read, Write};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use idevice::core_device::hid::{
    TOUCHSCREEN_STATE_CONTACT, TOUCHSCREEN_STATE_RELEASE, UniversalHidServiceClient,
    build_touchscreen_report,
};
use idevice::core_device::{
    CallInfoBlob, DisplayServiceClient, HevcDepacketizer, ReportBlock, RtpPacket, SenderReport,
    build_frame_ack, build_keyframe_request, build_liveness, build_rctl, build_screen_audio_offer,
    build_screen_video_offer, build_start_audio_parameters, build_start_video_parameters, is_rtcp,
};
use idevice::core_device_proxy::CoreDeviceProxy;
use idevice::heartbeat::HeartbeatClient;
use idevice::lockdown::LockdownClient;
use idevice::pairing_file::PairingFile;
use idevice::provider::{IdeviceProvider, TcpProvider};
use idevice::rsd::RsdHandshake;
use idevice::tcp::handle::AdapterHandle;
use idevice::usbmuxd::{Connection, UsbmuxdAddr, UsbmuxdConnection};
use idevice::{IdeviceService, RsdService};
use std::net::IpAddr;
use tokio::sync::mpsc;

const LABEL: &str = "xtool-mirror";
const TOUCH_SURFACE: u64 = 0x101;

enum HidCmd {
    Down(u16, u16),
    Move(u16, u16),
    Up(u16, u16),
    Tap(u16, u16),
}

fn norm_to_u16(v: f64) -> u16 {
    (v.clamp(0.0, 1.0) * 65535.0).round() as u16
}

struct Args {
    udid: String,
    ffmpeg: String,
    width: u32,
    address: Option<String>,
    transport: String,
}

fn parse_args() -> Args {
    let mut transport = String::from("auto");
    let mut udid = String::new();
    let mut address: Option<String> = None;
    let mut ffmpeg = String::from("ffmpeg");
    let mut scale_w: u32 = 585;

    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "-u" | "--udid" if i + 1 < args.len() => {
                udid = args[i + 1].clone();
                i += 2;
            }
            "--ffmpeg" if i + 1 < args.len() => {
                ffmpeg = args[i + 1].clone();
                i += 2;
            }
            "--width" if i + 1 < args.len() => {
                scale_w = args[i + 1].parse().unwrap_or(585);
                i += 2;
            }
            "--transport" if i + 1 < args.len() => {
                transport = args[i + 1].clone();
                i += 2;
            }
            "--address" if i + 1 < args.len() => {
                address = Some(args[i + 1].clone());
                i += 2;
            }
            _ => i += 1,
        }
    }
    Args { transport, udid, ffmpeg, width: scale_w, address }
}

/// `C:\ProgramData\Apple\Lockdown\<udid>.plist`: the pairing Apple Mobile Device Service already
/// holds, so Wi-Fi needs no PIN and no extra pairing step.
fn lockdown_record_path(udid: &str) -> String {
    let base = std::env::var("ProgramData").unwrap_or_else(|_| "C:/ProgramData".to_string());
    format!("{base}/Apple/Lockdown/{udid}.plist")
}

/// Wi-Fi tunnel straight to lockdown (TCP 62078) with the computer's lockdown pairing record.
/// Same flow as swift-idevice's `lockdown_tcp_tunnel`: heartbeat + lockdown stay open for the
/// whole session, otherwise iOS drops the started service over Wi-Fi.
async fn lockdown_tcp_tunnel(
    address: &str,
    record: &str,
) -> Result<(AdapterHandle, RsdHandshake, tokio::task::JoinHandle<()>), String> {
    let addr: IpAddr = address.parse().map_err(|e| format!("bad address {address}: {e}"))?;
    let pairing_file = PairingFile::read_from_file(record)
        .map_err(|e| format!("reading the lockdown pairing record ({record}): {e}"))?;
    let provider = TcpProvider {
        addr,
        scope_id: None,
        pairing_file: pairing_file.clone(),
        label: LABEL.to_string(),
    };

    let mut heartbeat = HeartbeatClient::connect(&provider)
        .await
        .map_err(|e| format!("starting the heartbeat: {e}"))?;
    let mut lockdown = LockdownClient::connect(&provider)
        .await
        .map_err(|e| format!("connecting to lockdown: {e}"))?;
    lockdown
        .start_session(&pairing_file)
        .await
        .map_err(|e| format!("lockdown session: {e}"))?;
    let (port, ssl) = lockdown
        .start_service(CoreDeviceProxy::service_name())
        .await
        .map_err(|e| format!("starting CoreDeviceProxy: {e}"))?;
    let mut device = provider
        .connect(port)
        .await
        .map_err(|e| format!("connecting to CoreDeviceProxy: {e}"))?;
    if ssl {
        device
            .start_session(&pairing_file, false)
            .await
            .map_err(|e| format!("CoreDeviceProxy TLS: {e}"))?;
    }
    let keepalive = tokio::spawn(async move {
        let _lockdown = lockdown;
        let mut timeout = 60;
        while let Ok(interval) = heartbeat.get_marco(timeout).await {
            timeout = interval.clamp(15, 120) + 10;
            if heartbeat.send_polo().await.is_err() {
                break;
            }
        }
        eprintln!("Wi-Fi heartbeat ended");
    });

    let proxy = CoreDeviceProxy::new(device)
        .await
        .map_err(|e| format!("CoreDeviceProxy handshake: {e}"))?;
    let rsd_port = proxy.tunnel_info().server_rsd_port;
    let mut adapter = proxy
        .create_software_tunnel()
        .map_err(|e| format!("tunnel: {e}"))?
        .to_async_handle();
    let stream = adapter
        .connect(rsd_port)
        .await
        .map_err(|e| format!("RSD connect: {e}"))?;
    let handshake = RsdHandshake::new(stream)
        .await
        .map_err(|e| format!("RSD handshake: {e}"))?;
    Ok((adapter, handshake, keepalive))
}

/// USB first (fastest, most reliable); otherwise Wi-Fi at the address usbmuxd reports for the
/// device (or `--address`), with the existing lockdown pairing and no PIN.
async fn open_tunnel(
    udid: &str,
    address: Option<&str>,
    transport: &str,
) -> Result<(AdapterHandle, RsdHandshake, Option<tokio::task::JoinHandle<()>>), String> {
    let listed = match UsbmuxdConnection::default().await {
        Ok(mut usbmuxd) => usbmuxd.get_devices().await.map_err(|e| format!("list devices: {e}"))?,
        Err(e) => {
            if address.is_none() {
                return Err(format!("usbmuxd: {e}"));
            }
            Vec::new()
        }
    };

    let mut usb_device = None;
    let mut network: Option<(String, String)> = None;
    for d in listed {
        if !udid.is_empty() && d.udid != udid {
            continue;
        }
        match &d.connection_type {
            Connection::Usb if transport != "wifi" => {
                if usb_device.is_none() {
                    usb_device = Some(d);
                }
            }
            Connection::Network(ip) => {
                if network.is_none() {
                    network = Some((d.udid.clone(), ip.to_string()));
                }
            }
            _ => {}
        }
    }

    if let Some(device) = usb_device {
        let provider = device.to_provider(UsbmuxdAddr::default(), LABEL);
        let proxy = CoreDeviceProxy::connect(&provider)
            .await
            .map_err(|e| format!("CoreDeviceProxy: {e}"))?;
        let rsd_port = proxy.tunnel_info().server_rsd_port;
        let mut adapter = proxy
            .create_software_tunnel()
            .map_err(|e| format!("tunnel: {e}"))?
            .to_async_handle();
        let stream = adapter
            .connect(rsd_port)
            .await
            .map_err(|e| format!("RSD connect: {e}"))?;
        let handshake = RsdHandshake::new(stream)
            .await
            .map_err(|e| format!("RSD handshake: {e}"))?;
        eprintln!("TRANSPORT USB");
        return Ok((adapter, handshake, None));
    }

    if transport == "usb" {
        return Err("USB unavailable. Connect the cable or select Auto.".into());
    }
    let (wifi_udid, wifi_ip) = match (network, address) {
        (Some(found), _) => found,
        (None, Some(ip)) if !udid.is_empty() => (udid.to_string(), ip.to_string()),
        _ => return Err("Wi-Fi unavailable. Enable Wi-Fi sync or connect via USB and select Auto.".to_string()),
    };
    let (adapter, handshake, keepalive) =
        lockdown_tcp_tunnel(&wifi_ip, &lockdown_record_path(&wifi_udid)).await?;
    eprintln!("TRANSPORT Wi-Fi");
    Ok((adapter, handshake, Some(keepalive)))
}

/// Reads continuous JPEG stream from ffmpeg stdout (`FFD8 ... FFD9`) and emits
/// `[4-byte big-endian length][JPEG bytes]` frames to process stdout with zero base64 overhead.
fn spawn_jpeg_framer(mut ffmpeg_out: impl Read + Send + 'static) {
    std::thread::spawn(move || {
        let stdout = std::io::stdout();
        let mut out = std::io::BufWriter::with_capacity(128 * 1024, stdout.lock());
        let mut buf = Vec::with_capacity(256 * 1024);
        let mut chunk = [0u8; 32768];
        let mut emitted_ready = false;

        while let Ok(n) = ffmpeg_out.read(&mut chunk) {
            if n == 0 {
                break;
            }
            buf.extend_from_slice(&chunk[..n]);

            loop {
                // Find SOI (FF D8)
                let Some(soi) = buf.windows(2).position(|w| w == [0xFF, 0xD8]) else {
                    buf.clear();
                    break;
                };
                if soi > 0 {
                    buf.drain(..soi);
                }
                if buf.len() < 4 {
                    break;
                }
                // Find EOI (FF D9) after SOI
                let Some(rel_eoi) = buf[2..].windows(2).position(|w| w == [0xFF, 0xD9]) else {
                    break;
                };
                let frame_end = 2 + rel_eoi + 2;
                let len = frame_end as u32;
                if out.write_all(&len.to_be_bytes()).is_err()
                    || out.write_all(&buf[..frame_end]).is_err()
                    || out.flush().is_err()
                {
                    std::process::exit(0);
                }
                buf.drain(..frame_end);

                if !emitted_ready {
                    emitted_ready = true;
                    eprintln!("READY");
                }
            }
        }
        std::process::exit(0);
    });
}

fn spawn_stdin_reader(tx: mpsc::UnboundedSender<HidCmd>) {
    std::thread::spawn(move || {
        let stdin = std::io::stdin();
        for line in stdin.lock().lines() {
            let Ok(raw) = line else { break };
            let parts: Vec<&str> = raw.split_whitespace().collect();
            if parts.len() >= 3 {
                let Ok(x) = parts[1].parse::<f64>() else { continue };
                let Ok(y) = parts[2].parse::<f64>() else { continue };
                let ux = norm_to_u16(x);
                let uy = norm_to_u16(y);
                let cmd = match parts[0] {
                    "down" => Some(HidCmd::Down(ux, uy)),
                    "move" => Some(HidCmd::Move(ux, uy)),
                    "up" => Some(HidCmd::Up(ux, uy)),
                    "tap" => Some(HidCmd::Tap(ux, uy)),
                    _ => None,
                };
                if let Some(c) = cmd {
                    let _ = tx.send(c);
                }
            }
        }
        std::process::exit(0);
    });
}

#[tokio::main]
async fn main() {
    let args = parse_args();
    if let Err(err) =
        run_mirror(&args.udid, &args.ffmpeg, args.width, args.address.as_deref(), &args.transport).await
    {
        eprintln!("ERROR: {err}");
        std::process::exit(1);
    }
}

async fn run_mirror(
    udid: &str,
    ffmpeg_bin: &str,
    scale_w: u32,
    address: Option<&str>,
    transport: &str,
) -> Result<(), String> {
    // 1. USB (or Wi-Fi without a PIN) -> CoreDeviceProxy -> userspace TCP/UDP tunnel -> RSD
    let (mut adapter, mut handshake, _keepalive) = open_tunnel(udid, address, transport).await?;

    if let Some(model) = handshake.properties.get("ProductType").and_then(plist::Value::as_string) {
        eprintln!("MODEL {model}");
    }

    // 2. Negotiate 60 FPS DisplayService HEVC stream
    const FEATURES: u64 = 140;
    let mut display = DisplayServiceClient::connect_rsd(&mut adapter, &mut handshake)
        .await
        .map_err(|e| format!("DisplayService: {e}"))?;
    let _audio_sock = adapter
        .bind_udp(0)
        .await
        .map_err(|e| format!("bind audio UDP: {e}"))?;
    let video_sock = adapter
        .bind_udp(0)
        .await
        .map_err(|e| format!("bind video UDP: {e}"))?;

    let receiver_ip = adapter.host_ip().to_string();
    let sender_ip = adapter.peer_ip().to_string();
    let info = CallInfoBlob {
        call_id: 0,
        client_version: 1,
        device_type: "Mac17,7".into(),
        framework_version: "2205.3.1".into(),
        os_version: "25F71".into(),
        device_name: None,
        audio_device_uid: None,
    };

    let session_id = uuid::Uuid::new_v4();
    let audio_call = uuid::Uuid::new_v4().to_string().to_uppercase();
    let audio_offer =
        build_screen_audio_offer(&audio_call, &info).map_err(|e| format!("audio offer: {e:?}"))?;
    display
        .start_media_stream(build_start_audio_parameters(
            &receiver_ip,
            _audio_sock.local_port(),
            &sender_ip,
            50000,
            audio_offer,
            FEATURES,
            session_id,
        ))
        .await
        .map_err(|e| format!("start audio stream: {e}"))?;

    let video_call = uuid::Uuid::new_v4().to_string().to_uppercase();
    let our_ssrc = (uuid::Uuid::new_v4().as_u128() as u32) | 1;
    let video_offer = build_screen_video_offer(&video_call, &info, our_ssrc)
        .map_err(|e| format!("video offer: {e:?}"))?;
    display
        .start_media_stream(build_start_video_parameters(
            &receiver_ip,
            video_sock.local_port(),
            &sender_ip,
            50001,
            video_offer,
            FEATURES,
            1,
            session_id,
        ))
        .await
        .map_err(|e| format!("start video stream: {e}"))?;

    // Give backboardd 300ms to bind HID surfaces against the authenticated media stream
    tokio::time::sleep(Duration::from_millis(300)).await;

    // Open persistent UniversalHidServiceClient on the authenticated media stream!
    let mut hid = UniversalHidServiceClient::connect_rsd(&mut adapter, &mut handshake)
        .await
        .map_err(|e| format!("UniversalHidService: {e}"))?;

    // 3. Spawn ultra-low-latency FFmpeg HEVC -> MJPEG pipe decoder
    let scale_filter = if scale_w == 0 {
        String::from("null")
    } else {
        format!("scale={scale_w}:-2:flags=lanczos")
    };
    let mut ffmpeg = Command::new(ffmpeg_bin)
        .args([
            "-hide_banner",
            "-loglevel",
            "error",
            "-flags",
            "low_delay",
            "-flags2",
            "fast",
            "-fflags",
            // Keep the first keyframe consumed during probing.
            "discardcorrupt",
            "-probesize",
            "32",
            "-analyzeduration",
            "0",
            "-threads",
            "4",
            "-f",
            "hevc",
            "-i",
            "pipe:0",
            "-vf",
            &scale_filter,
            "-c:v",
            "mjpeg",
            "-q:v",
            "2",
            "-f",
            "image2pipe",
            "pipe:1",
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|e| format!("spawn ffmpeg ({ffmpeg_bin}): {e}"))?;

    let mut ffmpeg_in = ffmpeg.stdin.take().ok_or("ffmpeg stdin")?;
    let ffmpeg_out = ffmpeg.stdout.take().ok_or("ffmpeg stdout")?;
    spawn_jpeg_framer(ffmpeg_out);

    let (hid_tx, mut hid_rx) = mpsc::unbounded_channel::<HidCmd>();
    spawn_stdin_reader(hid_tx);

    // 4. Main async 60 FPS RTP/RTCP + 60Hz HID event loop
    let mut depack = HevcDepacketizer::new();
    let mut remote_port: u16 = 50001;
    let mut media_ssrc: u32 = 0;
    let mut base_seq: Option<u16> = None;
    let mut highest_seq: u16 = 0;
    let mut frame_count: u16 = 0;
    let mut fir_seq: u8 = 1;
    let mut last_sr_ntp: u32 = 0;
    let start_instant = Instant::now();

    let mut last_packet = Instant::now();
    let mut last_frame = Instant::now();
    let mut rctl_tick = tokio::time::interval(Duration::from_millis(50));
    let mut liveness_tick = tokio::time::interval(Duration::from_millis(450));

    loop {
        tokio::select! {


            Some(cmd) = hid_rx.recv() => {
                match cmd {
                    HidCmd::Down(x, y) | HidCmd::Move(x, y) => {
                        let _ = hid.send_report(
                            TOUCH_SURFACE,
                            build_touchscreen_report(TOUCHSCREEN_STATE_CONTACT, x, y, None),
                        ).await;
                    }
                    HidCmd::Up(x, y) => {
                        let _ = hid.send_report(
                            TOUCH_SURFACE,
                            build_touchscreen_report(TOUCHSCREEN_STATE_RELEASE, x, y, None),
                        ).await;
                    }
                    HidCmd::Tap(x, y) => {
                        let _ = hid.send_report(
                            TOUCH_SURFACE,
                            build_touchscreen_report(TOUCHSCREEN_STATE_CONTACT, x, y, None),
                        ).await;
                        tokio::time::sleep(Duration::from_millis(120)).await;
                        let _ = hid.send_report(
                            TOUCH_SURFACE,
                            build_touchscreen_report(TOUCHSCREEN_STATE_RELEASE, x, y, None),
                        ).await;
                    }
                }
            }

            dg_res = video_sock.recv() => {
                let dg = match dg_res {
                    Ok(d) => d,
                    Err(e) => return Err(format!("video UDP recv: {e}")),
                };
                last_packet = Instant::now();
                remote_port = dg.source_port;

                if is_rtcp(&dg.data) {
                    if let Some(sr) = SenderReport::parse_first(&dg.data) {
                        media_ssrc = sr.ssrc;
                        last_sr_ntp = sr.ntp_middle;
                    }
                    continue;
                }

                let Some(pkt) = RtpPacket::parse(&dg.data) else { continue };
                if media_ssrc == 0 {
                    media_ssrc = pkt.ssrc;
                }
                if base_seq.is_none() {
                    base_seq = Some(pkt.sequence_number);
                }
                highest_seq = pkt.sequence_number;

                depack.push(pkt.sequence_number, pkt.timestamp, pkt.payload);

                if pkt.marker {
                    last_frame = Instant::now();
                    frame_count = frame_count.wrapping_add(1);
                    let ack = build_frame_ack(our_ssrc, pkt.timestamp);
                    let _ = video_sock.send_to(remote_port, ack).await;

                    let annexb = depack.take_output();
                    if !annexb.is_empty() && depack.has_parameter_sets() {
                        // Append trailing HEVC AUD NAL so ffmpeg flushes this frame immediately with 0-frame delay
                        const AUD_DELIMITER: [u8; 7] = [0x00, 0x00, 0x00, 0x01, 0x46, 0x01, 0x50];
                        if ffmpeg_in.write_all(&annexb).is_err()
                            || ffmpeg_in.write_all(&AUD_DELIMITER).is_err()
                            || ffmpeg_in.flush().is_err()
                        {
                            break;
                        }
                    }
                }
            }

            _ = rctl_tick.tick() => {
                if base_seq.is_some() {
                    let clock_ms = (start_instant.elapsed().as_millis() & 0xFFFF) as u16;
                    let rel_seq = highest_seq.wrapping_sub(base_seq.unwrap_or(0));
                    let rctl = build_rctl(our_ssrc, clock_ms, frame_count, rel_seq);
                    let _ = video_sock.send_to(remote_port, rctl).await;
                }
            }

            _ = liveness_tick.tick() => {
                if last_packet.elapsed() > Duration::from_secs(15) {
                    let _ = ffmpeg.kill();
                    return Err("Video tunnel stopped responding".into());
                }
                let blocks = if media_ssrc != 0 {
                    vec![ReportBlock {
                        source_ssrc: media_ssrc,
                        highest_seq: highest_seq as u32,
                        lsr: last_sr_ntp,
                        ..Default::default()
                    }]
                } else {
                    vec![]
                };
                let pkt = if (!depack.has_parameter_sets() || last_frame.elapsed() > Duration::from_secs(3)) && media_ssrc != 0 {
                    fir_seq = fir_seq.wrapping_add(1);
                    build_keyframe_request(our_ssrc, "xtool@windows", media_ssrc, &blocks, fir_seq)
                } else {
                    build_liveness(our_ssrc, "xtool@windows", &blocks)
                };
                let _ = video_sock.send_to(remote_port, pkt).await;
            }
        }
    }

    let _ = display.stop_media_stream().await;
    let _ = ffmpeg.kill();
    Ok(())
}
