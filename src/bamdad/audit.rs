use hbb_common::{log, tokio};
use serde_json::{json, Value};
use std::{collections::VecDeque, sync::{atomic::{AtomicBool, Ordering}, Mutex, OnceLock}, time::{Duration, SystemTime, UNIX_EPOCH}};

static ENABLED: AtomicBool = AtomicBool::new(false);
static EVENTS: Mutex<VecDeque<Value>> = Mutex::new(VecDeque::new());
static PROCESS_ID: OnceLock<String> = OnceLock::new();
const CAPACITY: usize = 512;

fn bounded(value: &str, maximum: usize) -> String {
    value.chars().take(maximum).collect()
}

pub fn connection(id: i32, peer_id: &str, peer_name: &str, ip: &str, event: &Value) {
    if !ENABLED.load(Ordering::Relaxed) { return; }
    let kind = match event.get("action").and_then(Value::as_str) {
        Some("new") => "opened",
        Some("close") => "closed",
        _ if event.get("peer").is_some() => "authorized",
        _ => return,
    };
    let Ok(now) = SystemTime::now().duration_since(UNIX_EPOCH) else { return; };
    let mut events = EVENTS.lock().unwrap();
    if events.len() >= CAPACITY {
        hbb_common::throttled_log!(Duration::from_secs(60), warn, "BamdadDesk connection audit buffer is full; some events were not recorded");
        return;
    }
    let process = PROCESS_ID.get_or_init(|| uuid::Uuid::new_v4().to_string());
    events.push_back(json!({
        "event_id": uuid::Uuid::new_v4().to_string(), "session_id": format!("{}-{}", process, id),
        "kind": kind, "occurred": now.as_secs(), "peer_id": bounded(peer_id, 100),
        "peer_name": bounded(peer_name, 100), "peer_ip": bounded(ip, 64),
        "connection_type": event.get("type").and_then(Value::as_u64).unwrap_or(0).min(4),
    }));
}

pub fn start(url: String, token: String, client: reqwest::Client) {
    if ENABLED.swap(true, Ordering::SeqCst) { return; }
    tokio::spawn(async move {
        let mut pending = Vec::new();
        loop {
            if pending.is_empty() {
                let mut events = EVENTS.lock().unwrap();
                for _ in 0..32 {
                    if let Some(event) = events.pop_front() { pending.push(event); } else { break; }
                }
            }
            if !pending.is_empty() {
                    let url = match super::management::current_management_url() {
                        Ok(current) => current,
                        Err(err) => {
                            log::trace!("BamdadDesk audit address refresh failed: {}", err);
                            url.clone()
                        }
                    };
                let result = client.post(format!("{}/api/agent/events", url)).bearer_auth(&token)
                    .timeout(Duration::from_secs(20)).json(&json!({"events": pending})).send().await;
                match result {
                    Ok(response) if response.status().is_success() => pending.clear(),
                    Ok(response) => {
                        hbb_common::throttled_log!(Duration::from_secs(60), warn, "BamdadDesk audit delivery returned {}", response.status());
                        // Invalid/too-old batches must not permanently block newer events.
                        if response.status().as_u16() == 422 { pending.clear(); }
                    }
                    Err(_) => hbb_common::throttled_log!(Duration::from_secs(60), warn, "BamdadDesk audit delivery unavailable"),
                }
            }
            tokio::time::sleep(Duration::from_secs(5)).await;
        }
    });
}

#[cfg(test)]
mod tests {
    #[test]
    fn peer_text_is_limited_without_splitting_unicode() {
        assert_eq!(super::bounded("بامداد", 3), "بام");
    }
}
