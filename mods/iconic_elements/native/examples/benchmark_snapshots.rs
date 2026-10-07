//! Compare the supported complete snapshot API with Godot's opt-in compact view.
use iconic_elements_native::backend::NativeEngine;
use serde_json::{Value, json};
use std::{hint::black_box, time::Instant};

fn main() {
    let mut engine = NativeEngine::default();
    let mut codes = etg::deckgen::deckgen_ai4(6, 7, 29);
    let mark = codes.pop().unwrap() - 9010;
    let started = engine.request(json!({"cmd":"start","seed":29,"decks":[codes,codes],"marks":[mark,mark]}));
    assert_eq!(started["ok"], true);
    for _ in 0..35 {
        let result = engine.request(json!({"cmd":"ai","compact":true}));
        assert_eq!(result["ok"],true);
        if result["state"]["winner"] != -1 { break; }
    }
    let mut results: Vec<Value> = Vec::new();
    for compact in [false, true] {
        let request = json!({"cmd":"state","compact":compact});
        let value = engine.request(request.clone());
        let bytes = serde_json::to_vec(&value).unwrap().len();
        let iterations = 1000;
        let started = Instant::now();
        for _ in 0..iterations { black_box(serde_json::to_vec(&engine.request(request.clone())).unwrap()); }
        results.push(json!({"compact":compact,"bytes":bytes,"iterations":iterations,
            "microseconds_per_snapshot_and_encode":started.elapsed().as_secs_f64()*1_000_000.0/iterations as f64,
            "hash":value["state"]["hash"]}));
    }
    println!("{}",serde_json::to_string_pretty(&results).unwrap());
}
