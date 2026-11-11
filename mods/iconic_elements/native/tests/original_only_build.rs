#![cfg(not(feature = "iconic-s25-development"))]
use iconic_elements_native::backend::NativeEngine;
use serde_json::json;
#[test]
fn ordinary_build_keeps_original_available_and_excludes_partial_season_programs() {
    let mut engine = NativeEngine::default();
    assert!(etg::iconic_s25::DEFINITIONS.is_empty());
    assert_eq!(engine.request(json!({"cmd":"catalog"}))["count"], 478);
    assert_eq!(engine.request(json!({"cmd":"s25_status"}))["ok"], false);
    for id in ["iconic_s25_development_v1", "iconic_s25_v1"] {
        assert_eq!(
            engine.request(json!({"cmd":"catalog","catalog_id":id}))["ok"],
            false
        );
    }
    let started = engine.request(
        json!({"cmd":"start","decks":[vec![1100;30],vec![1100;30]],"marks":[1,1],"seed":37}),
    );
    assert_eq!(started["ok"], true);
    assert_eq!(engine.request(json!({"cmd":"start","catalog_id":"iconic_s25_development_v1","decks":[vec![1100;30],vec![1100;30]],"marks":[1,1],"seed":37}))["ok"],false);
    assert_eq!(engine.request(json!({"cmd":"state"})), started);
}
