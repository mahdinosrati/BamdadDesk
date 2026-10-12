use base::config::keys;
use hbb_common::{
    anyhow::{anyhow, Context},
    bail,
    base64::{engine::general_purpose::STANDARD, Engine as _},
    config::{self, Config},
    log,
    sodiumoxide::crypto::sign,
    tokio::{self, time::sleep},
    ResultType,
};
use serde_derive::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs,
    path::PathBuf,
    sync::Mutex,
    time::Duration,
};

const VERSION: &str = "1.7.0";
const MAX_JSON: usize = 64 * 1024;
static MANAGED_SALT: Mutex<Option<String>> = Mutex::new(None);

#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Identity {
    url: String,
    public_key: String,
    device_id: String,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Credentials {
    token: String,
    device_id: String,
    public_key: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Bootstrap {
    url: String,
    public_key: String,
    token: String,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Envelope {
    payload: String,
    signature: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Preset {
    storage: String,
    salt: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Policy {
    schema: u32,
    device_id: String,
    revision: u64,
    options: HashMap<String, String>,
    password: Option<Preset>,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Release {
    id: String,
    version: String,
    sha256: String,
    size: u64,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Manifest {
    schema: u32,
    device_id: String,
    release: Option<Release>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ManagementAddress {
    schema: u32,
    device_id: String,
    api_url: String,
}

fn validate_management_address(envelope: &Envelope, identity: &Identity) -> ResultType<String> {
    let address: ManagementAddress = decode(envelope, identity)?;
    if address.schema != 1 || address.device_id != identity.device_id {
        bail!("Management address identity or schema rejected");
    }
    validate_url(&address.api_url)?;
    Ok(address.api_url.trim_end_matches('/').to_owned())
}

pub(super) fn current_management_url() -> ResultType<String> {
    let identity: Identity = read_json("identity.json")?;
    let credentials: Credentials = read_json("private/credentials.json")?;
    if identity.device_id != credentials.device_id || identity.public_key != credentials.public_key {
        bail!("Management identity does not match credentials");
    }
    validate_url(&identity.url)?;
    Ok(identity.url)
}

async fn migrate_management_address(client: &reqwest::Client, identity: &mut Identity, credentials: &Credentials) -> ResultType<()> {
    let response = client.get(format!("{}/api/agent/management", identity.url))
        .bearer_auth(&credentials.token).send().await?;
    if response.status() == reqwest::StatusCode::NOT_FOUND { return Ok(()); }
    let envelope: Envelope = json_response(response).await?;
    let destination = validate_management_address(&envelope, identity)?;
    if destination == identity.url { return Ok(()); }
    // The old panel authorizes the destination; the new panel must prove the same signing identity.
    let response = client.get(format!("{}/api/agent/management", destination))
        .bearer_auth(&credentials.token).send().await?;
    let proof: Envelope = json_response(response).await?;
    if validate_management_address(&proof, identity)? != destination {
        bail!("Destination panel does not confirm the migration address");
    }
    let migrated = Identity { url: destination, ..identity.clone() };
    write_json("identity.json", &migrated)?;
    *identity = migrated;
    Ok(())
}

#[derive(Deserialize)]
struct OptionSpec {
    key: String,
    values: Option<Vec<String>>,
}

fn directory() -> ResultType<PathBuf> {
    let path = PathBuf::from(std::env::var("ProgramData")?).join("BamdadDeskManagement");
    if path.exists() { crate::platform::verify_bamdad_management_path(&path, false)?; }
    Ok(path)
}

fn read_json<T: serde::de::DeserializeOwned>(name: &str) -> ResultType<T> {
    let dir = directory()?;
    let file = dir.join(name);
    let private = name.starts_with("private/");
    if private { crate::platform::verify_bamdad_management_path(&dir.join("private"), true)?; }
    crate::platform::verify_bamdad_management_path(&file, private)?;
    if fs::metadata(&file)?.len() > MAX_JSON as u64 {
        bail!("Management file is too large");
    }
    Ok(serde_json::from_slice(&fs::read(file)?)?)
}

fn write_json<T: serde::Serialize>(name: &str, value: &T) -> ResultType<()> {
    let dir = directory()?;
    if name.starts_with("private/") { crate::platform::verify_bamdad_management_path(&dir.join("private"), true)?; }
    let temporary = dir.join(format!("{}.new", name));
    fs::write(&temporary, serde_json::to_vec(value)?)?;
    fs::rename(temporary, dir.join(name))?;
    Ok(())
}

fn decode<T: serde::de::DeserializeOwned>(envelope: &Envelope, identity: &Identity) -> ResultType<T> {
    if envelope.payload.len() > MAX_JSON || envelope.signature.len() > 128 {
        bail!("Oversized signed payload");
    }
    let public_key = STANDARD.decode(&identity.public_key)?;
    let key = sign::PublicKey::from_slice(&public_key).ok_or_else(|| anyhow!("Invalid policy key"))?;
    let signature = sign::Signature::from_bytes(&STANDARD.decode(&envelope.signature)?)
        .map_err(|_| anyhow!("Invalid signature format"))?;
    let payload = STANDARD.decode(&envelope.payload)?;
    if !sign::verify_detached(&signature, &payload, &key) {
        bail!("Invalid policy signature");
    }
    Ok(serde_json::from_slice(&payload)?)
}

fn schema() -> ResultType<Vec<OptionSpec>> {
    Ok(serde_json::from_str(include_str!("../../bamdad-control/policy-schema.json"))?)
}

fn validate_policy(envelope: &Envelope, identity: &Identity, previous: u64) -> ResultType<Policy> {
    let policy: Policy = decode(envelope, identity)?;
    if policy.schema != 1 || policy.device_id != identity.device_id || policy.revision < previous || policy.revision == 0 {
        bail!("Policy identity, schema or revision rejected");
    }
    let specs = schema()?;
    for (key, value) in &policy.options {
        let spec = specs.iter().find(|s| &s.key == key).ok_or_else(|| anyhow!("Unsupported policy option"))?;
        if value.len() > 2048 || value.chars().any(|c| c.is_control()) {
            bail!("Invalid policy option value");
        }
        if let Some(values) = &spec.values {
            if !values.contains(value) {
                bail!("Unsupported policy option value");
            }
        }
        if key == keys::OPTION_CUSTOM_RENDEZVOUS_SERVER || key == keys::OPTION_RELAY_SERVER {
            if value.is_empty() || value.len() > 253 || !value.bytes().all(|c| c.is_ascii_alphanumeric() || b".-[]:".contains(&c)) {
                bail!("Invalid server address");
            }
        }
        if key == keys::OPTION_KEY && STANDARD.decode(value)?.len() != 32 {
            bail!("Invalid server key");
        }
        if key == keys::OPTION_AUTO_DISCONNECT_TIMEOUT || key == keys::OPTION_DIRECT_ACCESS_PORT {
            let number: u16 = value.parse()?;
            if number == 0 { bail!("Invalid numeric option"); }
        }
    }
    if let Some(preset) = &policy.password {
        let hash = preset.storage.strip_prefix("00").ok_or_else(|| anyhow!("Invalid password preset"))?;
        if STANDARD.decode(hash)?.len() != 32 || preset.salt.len() != 32 || !preset.salt.bytes().all(|c| c.is_ascii_hexdigit()) {
            bail!("Invalid password preset");
        }
    }
    Ok(policy)
}

fn apply(policy: &Policy) -> ResultType<()> {
    let specs = schema()?;
    let old_server = Config::get_option(keys::OPTION_CUSTOM_RENDEZVOUS_SERVER);
    let old_relay = Config::get_option(keys::OPTION_RELAY_SERVER);
    let old_key = Config::get_option(keys::OPTION_KEY);
    let old_length = Config::get_option(keys::OPTION_TEMPORARY_PASSWORD_LENGTH);
    {
        let mut settings = config::OVERWRITE_SETTINGS.write().unwrap();
        let mut builtin = config::BUILTIN_SETTINGS.write().unwrap();
        for spec in &specs {
            let target = if keys::KEYS_BUILDIN_SETTINGS.contains(&spec.key.as_str()) { &mut *builtin } else { &mut *settings };
            if let Some(value) = policy.options.get(&spec.key) {
                target.insert(spec.key.to_owned(), value.to_owned());
            } else {
                target.remove(&spec.key);
            }
        }
    }
    if let Some(preset) = &policy.password {
        // The preset becomes authoritative only for explicitly managed passwords.
        *MANAGED_SALT.lock().unwrap() = Some(preset.salt.to_owned());
        {
            let mut hard = config::HARD_SETTINGS.write().unwrap();
            hard.insert("password".to_owned(), preset.storage.to_owned());
            hard.insert("salt".to_owned(), preset.salt.to_owned());
        }
        config::BUILTIN_SETTINGS.write().unwrap().insert(keys::OPTION_DISABLE_CHANGE_PERMANENT_PASSWORD.to_owned(), "Y".to_owned());
        Config::set_permanent_password_storage_for_sync("", &preset.salt)?;
    } else if MANAGED_SALT.lock().unwrap().take().is_some() {
        config::BUILTIN_SETTINGS.write().unwrap().remove(keys::OPTION_DISABLE_CHANGE_PERMANENT_PASSWORD);
        super::configure_preset();
    }
    if crate::is_server() {
        if old_length != Config::get_option(keys::OPTION_TEMPORARY_PASSWORD_LENGTH) {
            hbb_common::password_security::update_temporary_password();
        }
        if old_server != Config::get_option(keys::OPTION_CUSTOM_RENDEZVOUS_SERVER)
            || old_relay != Config::get_option(keys::OPTION_RELAY_SERVER)
            || old_key != Config::get_option(keys::OPTION_KEY)
        {
            crate::RendezvousMediator::restart();
        }
    }
    Ok(())
}

pub fn protect_synced_config(incoming: Config) -> Config {
    if let Some(salt) = &*MANAGED_SALT.lock().unwrap() {
        let sanitized = (|| -> ResultType<Config> {
            // Config's IPC representation exposes these otherwise private fields.
            let mut value = serde_json::to_value(&incoming)?;
            value["password"] = serde_json::Value::String(String::new());
            value["salt"] = serde_json::Value::String(salt.to_owned());
            Ok(serde_json::from_value(value)?)
        })();
        return match sanitized {
            Ok(config) => config,
            Err(error) => {
                hbb_common::throttled_log!(Duration::from_secs(60), warn, "BamdadDesk refused unsafe configuration sync: {}", error);
                Config::get()
            }
        };
    }
    incoming
}

pub fn load_cached_policy() {
    let result = (|| -> ResultType<()> {
        let path = directory()?.join("policy.json");
        if !path.exists() { return Ok(()); }
        let identity: Identity = read_json("identity.json")?;
        let envelope: Envelope = read_json("policy.json")?;
        apply(&validate_policy(&envelope, &identity, 0)?)
    })();
    if let Err(error) = result {
        log::warn!("BamdadDesk cached policy rejected: {}", error);
    }
}

pub fn refresh_ui_policy() {
    if crate::is_server() { return; }
    // A dedicated file watcher needs no Tokio runtime in the UI process.
    std::thread::spawn(|| {
        let mut last = Vec::new();
        loop {
            std::thread::sleep(Duration::from_secs(30));
            if let Ok(path) = directory() {
                if let Ok(content) = fs::read(path.join("policy.json")) {
                    if content != last && content.len() <= MAX_JSON {
                        load_cached_policy();
                        last = content;
                    }
                }
            }
        }
    });
}

async fn json_response<T: serde::de::DeserializeOwned>(response: reqwest::Response) -> ResultType<T> {
    let mut response = response.error_for_status()?;
    let mut bytes = Vec::new();
    while let Some(chunk) = response.chunk().await? {
        if bytes.len() + chunk.len() > MAX_JSON { bail!("Oversized management response"); }
        bytes.extend_from_slice(&chunk);
    }
    Ok(serde_json::from_slice(&bytes)?)
}

fn validate_url(url: &str) -> ResultType<()> {
    let parsed = reqwest::Url::parse(url)?;
    if parsed.scheme() != "https" || parsed.host_str().is_none() || !parsed.username().is_empty()
        || parsed.password().is_some() || parsed.query().is_some() || parsed.fragment().is_some()
        || parsed.path() != "/"
    { bail!("Management requires an HTTPS origin without credentials or path"); }
    Ok(())
}

async fn enrollment(client: &reqwest::Client) -> ResultType<(Identity, Credentials)> {
    let dir = directory()?;
    if dir.join("private/credentials.json").exists() {
        let credentials: Credentials = read_json("private/credentials.json")?;
        let identity: Identity = read_json("identity.json")?;
        validate_url(&identity.url)?;
        if identity.public_key != credentials.public_key || identity.device_id != credentials.device_id {
            bail!("Device credentials do not match enrollment");
        }
        return Ok((identity, credentials));
    }
    let bootstrap: Bootstrap = read_json("private/enrollment.json")?;
    validate_url(&bootstrap.url)?;
    if STANDARD.decode(&bootstrap.public_key)?.len() != 32 { bail!("Invalid enrollment key"); }
    let response = client.post(format!("{}/api/agent/enroll", bootstrap.url.trim_end_matches('/')))
        .json(&serde_json::json!({"token": bootstrap.token, "name": hostname(), "version": VERSION, "rustdesk_id": Config::get_id()})).send().await?;
    let credentials: Credentials = json_response(response).await?;
    if credentials.public_key != bootstrap.public_key || credentials.token.len() < 20 || uuid::Uuid::parse_str(&credentials.device_id).is_err() {
        bail!("Enrollment response failed verification");
    }
    let identity = Identity { url: bootstrap.url.trim_end_matches('/').to_owned(), public_key: bootstrap.public_key, device_id: credentials.device_id.to_owned() };
    write_json("identity.json", &identity)?;
    write_json("private/credentials.json", &credentials)?;
    fs::remove_file(dir.join("private/enrollment.json"))?;
    Ok((identity, credentials))
}

fn hostname() -> String {
    std::env::var("COMPUTERNAME").unwrap_or_else(|_| "Windows device".to_owned())
}

fn version_tuple(value: &str) -> ResultType<Vec<u32>> {
    let parts = value.split('.').map(str::parse::<u32>).collect::<Result<Vec<_>, _>>()?;
    if parts.len() != 3 { bail!("Invalid release version"); }
    Ok(parts)
}

fn validate_manifest(envelope: &Envelope, identity: &Identity) -> ResultType<Manifest> {
    let manifest: Manifest = decode(envelope, identity)?;
    if manifest.schema != 1 || manifest.device_id != identity.device_id { bail!("Invalid release identity"); }
    if let Some(release) = &manifest.release {
        uuid::Uuid::parse_str(&release.id)?;
        version_tuple(&release.version)?;
        if release.size < 2 || release.size > 190 * 1024 * 1024 || release.sha256.len() != 64 || !release.sha256.bytes().all(|c| c.is_ascii_hexdigit()) {
            bail!("Invalid release metadata");
        }
    }
    Ok(manifest)
}

fn update_path(release: &Release) -> ResultType<PathBuf> {
    let updates = directory()?.join("updates");
    crate::platform::verify_bamdad_management_path(&updates, false)?;
    Ok(updates.join(format!("BamdadDesk-{}.exe", release.version)))
}

fn verify_file(release: &Release) -> ResultType<PathBuf> {
    use std::io::Read;
    let path = update_path(release)?;
    crate::platform::verify_bamdad_management_path(&path, false)?;
    let mut file = fs::File::open(&path)?;
    if file.metadata()?.len() != release.size { bail!("Update size mismatch"); }
    let mut hash = Sha256::new();
    let mut buffer = [0u8; 65536];
    loop {
        let size = file.read(&mut buffer)?;
        if size == 0 { break; }
        hash.update(&buffer[..size]);
    }
    if format!("{:x}", hash.finalize()) != release.sha256 { bail!("Update checksum mismatch"); }
    Ok(path)
}

async fn fetch_release(client: &reqwest::Client, identity: &Identity, credentials: &Credentials) -> ResultType<()> {
    use hbb_common::tokio::io::AsyncWriteExt;
    let response = client.get(format!("{}/api/agent/release", identity.url)).bearer_auth(&credentials.token).send().await?;
    let envelope: Envelope = json_response(response).await?;
    let manifest = validate_manifest(&envelope, identity)?;
    if let Some(release) = &manifest.release {
        if version_tuple(&release.version)? <= version_tuple(VERSION)? { return Ok(()); }
        let release_to_check = release.clone();
        if tokio::task::spawn_blocking(move || verify_file(&release_to_check)).await?.is_err() {
            let path = update_path(release)?;
            let temporary = path.with_extension("download");
            let mut response = client.get(format!("{}/api/agent/releases/{}", identity.url, release.id)).bearer_auth(&credentials.token).send().await?.error_for_status()?;
            let mut file = tokio::fs::File::create(&temporary).await?;
            let mut size = 0u64;
            while let Some(chunk) = response.chunk().await? {
                size += chunk.len() as u64;
                if size > release.size { bail!("Oversized update download"); }
                file.write_all(&chunk).await?;
            }
            file.sync_all().await?;
            drop(file);
            tokio::fs::rename(temporary, &path).await?;
            let release_to_check = release.clone();
            tokio::task::spawn_blocking(move || verify_file(&release_to_check)).await??;
        }
    }
    write_json("release.json", &envelope)?;
    Ok(())
}

async fn run() -> ResultType<()> {
    let client = reqwest::Client::builder().https_only(true).redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(15)).timeout(Duration::from_secs(180)).build()?;
    let (mut identity, credentials) = enrollment(&client).await?;
    super::audit::start(identity.url.clone(), credentials.token.clone(), client.clone());
    let mut applied = 0;
    if let Ok(envelope) = read_json::<Envelope>("policy.json") {
        let policy = validate_policy(&envelope, &identity, 0)?;
        apply(&policy)?;
        applied = policy.revision;
    }
    let mut error = String::new();
    let mut update_identity = identity.clone();
    let update_credentials = credentials.clone();
    let update_client = client.clone();
    tokio::spawn(async move {
        loop {
            match current_management_url() {
                Ok(url) => update_identity.url = url,
                Err(err) => log::trace!("BamdadDesk update address refresh failed: {}", err),
            }
            if let Err(err) = fetch_release(&update_client, &update_identity, &update_credentials).await {
                log::trace!("BamdadDesk update check failed: {}", err);
            }
            sleep(Duration::from_secs(1200)).await;
        }
    });
    loop {
        let result = async {
            let response = client.post(format!("{}/api/agent/heartbeat", identity.url)).bearer_auth(&credentials.token)
                .json(&serde_json::json!({"name": hostname(), "version": VERSION, "rustdesk_id": Config::get_id(), "applied": applied, "error": error,
                    "platform": format!("{} {}", std::env::consts::OS, std::env::consts::ARCH), "username": crate::platform::get_active_username()})).send().await?;
            let envelope: Envelope = json_response(response).await?;
            let policy = validate_policy(&envelope, &identity, applied)?;
            if policy.revision != applied {
                apply(&policy)?;
                write_json("policy.json", &envelope)?;
                applied = policy.revision;
            }
            Ok::<(), hbb_common::anyhow::Error>(())
        }.await;
        match result {
            Ok(()) => error.clear(),
            Err(err) => {
                error = "Policy verification or application failed".to_owned();
                hbb_common::throttled_log!(Duration::from_secs(60), warn, "BamdadDesk management check failed: {}", err);
            }
        }
        if let Err(err) = migrate_management_address(&client, &mut identity, &credentials).await {
            log::trace!("BamdadDesk management address migration unavailable: {}", err);
        }
        sleep(Duration::from_secs(60)).await;
    }
}

pub fn start() {
    if !crate::is_server() { return; }
    tokio::spawn(async {
        loop {
            let configured = directory().map(|p| p.join("private/enrollment.json").exists() || p.join("private/credentials.json").exists()).unwrap_or(false);
            if configured {
                if let Err(err) = run().await {
                    hbb_common::throttled_log!(Duration::from_secs(300), warn, "BamdadDesk enrollment unavailable: {}", err);
                }
            }
            sleep(Duration::from_secs(60)).await;
        }
    });
}

pub fn status() -> String {
    let result = (|| -> ResultType<serde_json::Value> {
        let identity: Identity = read_json("identity.json")?;
        let envelope: Envelope = read_json("policy.json")?;
        let policy = validate_policy(&envelope, &identity, 0)?;
        let release = read_json::<Envelope>("release.json").ok()
            .and_then(|e| validate_manifest(&e, &identity).ok()).and_then(|m| m.release)
            .filter(|r| version_tuple(&r.version).ok() > version_tuple(VERSION).ok() && verify_file(r).is_ok());
        Ok(serde_json::json!({"managed": true, "revision": policy.revision, "panel": identity.url, "version": VERSION, "update": release.map(|r| r.version)}))
    })();
    result.unwrap_or_else(|_| serde_json::json!({"managed": false, "version": VERSION})).to_string()
}

pub fn install_update(expected_version: &str) -> ResultType<()> {
    let identity: Identity = read_json("identity.json")?;
    let envelope: Envelope = read_json("release.json")?;
    let manifest = validate_manifest(&envelope, &identity)?;
    let release = manifest.release.ok_or_else(|| anyhow!("No update is available"))?;
    if release.version != expected_version || version_tuple(&release.version)? <= version_tuple(VERSION)? {
        bail!("Update version changed; refresh and confirm again");
    }
    let path = verify_file(&release)?;
    std::process::Command::new(path).spawn().context("Unable to open update installer")?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn migration_requires_signed_https_address_for_this_device() {
        let (public, secret) = sign::gen_keypair();
        let identity = Identity { url: "https://old.example.com".into(), public_key: STANDARD.encode(public.as_ref()), device_id: "device-a".into() };
        for (device, url, accepted) in [("device-a", "https://new.example.com:8443", true), ("device-b", "https://new.example.com", false), ("device-a", "http://new.example.com", false)] {
            let payload = serde_json::to_vec(&serde_json::json!({"schema":1,"device_id":device,"api_url":url})).unwrap();
            let envelope = Envelope { payload: STANDARD.encode(&payload), signature: STANDARD.encode(sign::sign_detached(&payload, &secret).as_ref()) };
            assert_eq!(validate_management_address(&envelope, &identity).is_ok(), accepted);
        }
    }

    fn fixture(device: &str, revision: u64, options: serde_json::Value) -> (Envelope, Identity) {
        let (public, secret) = sign::gen_keypair();
        let payload = serde_json::to_vec(&serde_json::json!({"schema":1,"device_id":device,"revision":revision,"options":options,"password":null})).unwrap();
        let envelope = Envelope { payload: STANDARD.encode(&payload), signature: STANDARD.encode(sign::sign_detached(&payload, &secret).as_ref()) };
        let identity = Identity { url:"https://example.com".to_owned(), public_key:STANDARD.encode(public.as_ref()), device_id:"device-a".to_owned() };
        (envelope, identity)
    }

    #[test]
    fn signed_policies_reject_wrong_device_replay_and_tampering() {
        let (mut envelope, identity) = fixture("device-a", 2, serde_json::json!({"enable-clipboard":"N"}));
        assert!(validate_policy(&envelope, &identity, 1).is_ok());
        assert!(validate_policy(&envelope, &identity, 3).is_err());
        envelope.payload = STANDARD.encode(b"{}");
        assert!(validate_policy(&envelope, &identity, 0).is_err());
        let (envelope, identity) = fixture("device-b", 2, serde_json::json!({}));
        assert!(validate_policy(&envelope, &identity, 0).is_err());
    }

    #[test]
    fn unknown_options_and_insecure_origins_are_rejected() {
        let (envelope, identity) = fixture("device-a", 1, serde_json::json!({"execute-command":"anything"}));
        assert!(validate_policy(&envelope, &identity, 0).is_err());
        assert!(validate_url("http://example.com").is_err());
        assert!(validate_url("https://user:password@example.com").is_err());
        assert!(validate_url("https://example.com/path").is_err());
        assert!(validate_url("https://example.com").is_ok());
    }

    #[test]
    fn python_panel_signatures_are_accepted_and_managed_password_survives_sync() {
        let vector: serde_json::Value = serde_json::from_str(include_str!("testdata/python-policy.json")).unwrap();
        let identity: Identity = serde_json::from_value(vector["identity"].clone()).unwrap();
        let envelope: Envelope = serde_json::from_value(vector["envelope"].clone()).unwrap();
        let policy = validate_policy(&envelope, &identity, 6).unwrap();
        assert_eq!(policy.options[keys::OPTION_ENABLE_KEYBOARD], "N");
        assert_eq!(policy.options[keys::OPTION_ONE_WAY_FILE_TRANSFER], "Y");
        let original = MANAGED_SALT.lock().unwrap().replace("managed-salt".to_owned());
        let incoming: Config = serde_json::from_value(serde_json::json!({"id":"keep-id","password":"old-local-password","salt":"old-salt"})).unwrap();
        let protected = serde_json::to_value(protect_synced_config(incoming)).unwrap();
        *MANAGED_SALT.lock().unwrap() = original;
        assert_eq!(protected["id"], "keep-id");
        assert_eq!(protected["password"], "");
        assert_eq!(protected["salt"], "managed-salt");
    }
}
