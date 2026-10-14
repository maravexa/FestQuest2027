use std::{env, fs, path::PathBuf};
fn section<'a>(text: &'a str, start: &str) -> &'a str {
    text.split_once(start)
        .unwrap()
        .1
        .split_once("\n}")
        .unwrap()
        .0
}
fn main() {
    println!("cargo:rerun-if-env-changed=ICONIC_ELEMENTS_RULES_REVISION");
    let path = "../third_party/openetg/src/rs/src/game.rs";
    println!("cargo:rerun-if-changed={path}");
    println!("cargo:rerun-if-changed=../third_party/openetg/src/rs/src/skill.rs");
    let source = fs::read_to_string(path).unwrap();
    let skill = fs::read_to_string("../third_party/openetg/src/rs/src/skill.rs").unwrap();
    let mut out = String::new();
    out.push_str("const STAT_NAMES: &[(Stat, &str)] = &[\n");
    for line in section(&source, "pub enum Stat {").lines() {
        let name = line.trim().trim_end_matches(',');
        if !name.is_empty() {
            out.push_str(&format!("(Stat::{name},\"{name}\"),\n"));
        }
    }
    out.push_str("];\nconst FLAG_NAMES: &[(u64, &str)] = &[\n");
    for line in section(&source, "impl Flag {").lines() {
        if let Some(s) = line.trim().strip_prefix("pub const ") {
            let name = s.split(':').next().unwrap();
            out.push_str(&format!("(Flag::{name},\"{name}\"),\n"));
        }
    }
    out.push_str("];\nconst EVENT_NAMES: &[(Event, &str)] = &[\n");
    for line in section(&skill, "impl Event {").lines() {
        if let Some(s) = line.trim().strip_prefix("pub const ") {
            if s.starts_with("fn ") {
                continue;
            }
            if let Some((name, _)) = s.split_once(": Event") {
                out.push_str(&format!("(Event::{name},\"{name}\"),\n"));
            }
        }
    }
    out.push_str("];\nconst FX_NAMES: &[&str] = &[\"Unknown\",\n");
    for line in section(&source, "pub enum Fx {").lines() {
        let s = line.trim();
        if s.ends_with(',') {
            let name = s.split(['(', ',']).next().unwrap();
            out.push_str(&format!("\"{name}\",\n"));
        }
    }
    out.push_str("];\n");
    fs::write(
        PathBuf::from(env::var("OUT_DIR").unwrap()).join("metadata.rs"),
        out,
    )
    .unwrap();
}
