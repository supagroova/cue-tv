use crate::{environment::{Environment, NativeEnv}, session::CoreSession};
use stremio_core::{runtime::Env, constants::PROFILE_STORAGE_KEY, types::profile::Profile};
use std::sync::{Arc, atomic::{AtomicBool, AtomicUsize, Ordering}};
use serde_json::json;

#[tokio::test]
async fn refresh_replaces_addons_persists_and_preserves_identity_on_failure() {
    let env = Environment::new().unwrap();
    let fail = Arc::new(AtomicBool::new(false));
    let failure = fail.clone();
    let collections = AtomicUsize::new(0);
    *env.test_http.lock().unwrap() = Some(Arc::new(move |parts, _| {
        let response = if parts.uri.path().ends_with("/login") {
            json!({"result":{"authKey":"private-fixture-token","user":{"_id":"addon-owner","email":"fixture@example.test","lastModified":"2026-01-01T00:00:00Z","dateRegistered":"2026-01-01T00:00:00Z","premium_expire":null,"gdpr_consent":{"tos":true,"privacy":true,"marketing":false,"from":null}}}})
        } else if parts.uri.path().ends_with("/addonCollectionGet") {
            if collections.fetch_add(1, Ordering::SeqCst) == 0 { return Ok(br#"{"result":{"addons":[],"lastModified":"2026-01-01T00:00:00Z"}}"#.to_vec()); }
            if failure.load(Ordering::SeqCst) { return Ok(br#"{"error":{"code":1,"message":"private-fixture-token"}}"#.to_vec()); }
            json!({"result":{"addons":[{"transportUrl":"https://example.test/private-configuration/manifest.json","manifest":{"id":"fixture","version":"1.0.0","name":"Fixture streams","resources":[{"name":"stream","types":["movie"]},"subtitles"],"types":["movie"],"catalogs":[]}}],"lastModified":"2026-01-01T00:00:00Z"}})
        } else { json!({"result":[]}) };
        Ok(serde_json::to_vec(&response).unwrap())
    }));
    let mut session = CoreSession::new_account(env.clone()).await.unwrap();
    session.login("fixture@example.test", "password").await.unwrap();
    session.settled().await.unwrap();
    assert!(session.snapshot().installed_addons.is_empty());
    let revision = session.snapshot().revision;
    assert!(session.refresh_addons(revision + 10).await.is_err());
    session.refresh_addons(revision).await.unwrap();
    let state = session.settled().await.unwrap();
    assert_eq!(state.installed_addons.len(), 1);
    assert_eq!(state.installed_addons[0].name, "Fixture streams");
    assert!(state.installed_addons[0].streams);
    assert!(state.installed_addons[0].subtitles);
    assert!(!state.installed_addons[0].catalogs);
    let published = serde_json::to_string(&state).unwrap();
    assert!(!published.contains("private-configuration"));
    assert!(!published.contains("private-fixture-token"));
    env.scope(async { assert_eq!(NativeEnv::get_storage::<Profile>(PROFILE_STORAGE_KEY).await.unwrap().unwrap().addons.len(), 1); }).await;
    fail.store(true, Ordering::SeqCst);
    session.refresh_addons(state.revision).await.unwrap();
    let state = session.settled().await.unwrap();
    assert!(state.error.is_some());
    assert_eq!(state.installed_addons.len(), 1);
    assert_eq!(session.account_identity().as_deref(), Some("addon-owner"));
    session.stop().await;
}

#[tokio::test]
async fn guest_cannot_refresh_an_account_collection() {
    let mut session = CoreSession::guest(Environment::new().unwrap()).await.unwrap();
    assert!(session.refresh_addons(session.snapshot().revision).await.is_err());
    session.stop().await;
}

#[tokio::test]
async fn required_configuration_cannot_be_installed_or_advance_sequence() {
    let env = Environment::new().unwrap();
    *env.test_http.lock().unwrap() = Some(Arc::new(|_, _| Ok(br#"{"id":"config","version":"1.0.0","name":"Configure first","resources":["stream"],"types":["movie"],"catalogs":[],"behaviorHints":{"configurationRequired":true}}"#.to_vec())));
    let mut session = CoreSession::guest(env).await.unwrap();
    session.load_addon("https://example.test/manifest.json").await.unwrap();
    let before = session.settled().await.unwrap();
    assert!(before.addon.as_ref().unwrap().configuration_required);
    assert!(session.install_addon(before.revision).await.is_err());
    assert_eq!(session.snapshot().addon_sequence, before.addon_sequence);
    assert_eq!(session.snapshot().addon_count, before.addon_count);
    session.stop().await;
}
