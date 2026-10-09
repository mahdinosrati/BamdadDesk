use base::config::keys;
use hbb_common::config;

pub mod management;
pub mod audit;

pub fn configure() {
    *config::APP_NAME.write().unwrap() = "BamdadDesk".to_owned();
    {
        let mut defaults = config::DEFAULT_SETTINGS.write().unwrap();
        for (key, value) in [
            (keys::OPTION_CUSTOM_RENDEZVOUS_SERVER, option_env!("BAMDAD_ID_SERVER").unwrap_or("")),
            (keys::OPTION_RELAY_SERVER, option_env!("BAMDAD_RELAY_SERVER").unwrap_or("")),
            (
                keys::OPTION_KEY,
                option_env!("BAMDAD_SERVER_KEY").unwrap_or(""),
            ),
            (keys::OPTION_VERIFICATION_METHOD, "use-both-passwords"),
            (keys::OPTION_APPROVE_MODE, "password"),
        ] {
            defaults.insert(key.to_owned(), value.to_owned());
        }
    }
    config::DEFAULT_LOCAL_SETTINGS.write().unwrap().insert(keys::OPTION_LANGUAGE.to_owned(), "en".to_owned());
    configure_preset();
    management::load_cached_policy();
    management::refresh_ui_policy();
}

fn configure_preset() {
    // Use RustDesk's salted preset format; a locally changed password still takes precedence.
    let mut preset = config::HARD_SETTINGS.write().unwrap();
    preset.insert(
        "password".to_owned(),
        option_env!("BAMDAD_PASSWORD_HASH").unwrap_or("").to_owned(),
    );
    preset.insert(
        "salt".to_owned(),
        option_env!("BAMDAD_PASSWORD_SALT").unwrap_or("").to_owned(),
    );
}

pub fn display_text(text: String) -> String {
    if text.starts_with("https://rustdesk.com") {
        return "https://BamdadDesk.ir".to_owned();
    }
    text.replace("RustDesk", "BamdadDesk")
}
