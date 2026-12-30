// Who attacks the officer: shots, blows, whose idea it was, bad input.
mod common;
use common::*;
use leonida_rs::ffi::NativeCtx;
use std::collections::HashMap;
use std::sync::Mutex;

/// (what, who) -> value; who fights the officer, who shoots, health, place on a line.
static WORLD: Mutex<Option<HashMap<(&str, u64), f32>>> = Mutex::new(None);

fn set(what: &'static str, who: u64, value: f32) {
    WORLD.lock().unwrap().get_or_insert_default().insert((what, who), value);
}

fn reply(native: u64, c: &mut NativeCtx) {
    let world = WORLD.lock().unwrap();
    let get = |what: &'static str, other: f32| world.as_ref().and_then(|w| w.get(&(what, c.args[0]))).copied().unwrap_or(other);
    let first = if native == hash("ENTITY::GET_ENTITY_COORDS") {
        u64::from(get("x", 0.0).to_bits())
    } else if native == hash("ENTITY::GET_ENTITY_HEALTH") {
        get("health", 100.0) as u64
    } else if native == hash("PED::_GET_PED_TOTAL_ARMOUR") {
        u64::from(get("armour", 0.0).to_bits())
    } else if native == hash("PED::IS_PED_DEAD_OR_DYING") {
        get("dead", 0.0) as u64
    } else if native == hash("PED::IS_PED_IN_COMBAT") {
        assert_eq!(c.args[2], 1, "only a fight with the officer counts");
        get("fight", 0.0) as u64
    } else if native == hash("PED::IS_PED_SHOOTING") {
        get("shoot", 0.0) as u64
    } else {
        1
    };
    c.returns = [first, 0, 0, 0];
}

fn hex(id: u64) -> String {
    format!("{id:02x}{}", "0".repeat(30))
}

#[test]
fn attackers() {
    *REPLY.lock().unwrap() = Some(reply);
    let host = load();
    host.send("lp.rs.ping", "");
    assert!(seen().iter().any(|l| l.starts_with("lp.rs.pong") && l.contains("attack")));
    let watch = |peds: &[u64]| {
        let names: Vec<_> = std::iter::once(&1).chain(peds).map(|&p| hex(p)).collect();
        host.send("lp.rs.attack.watch", &format!("\"{}\"", names.join(" ")));
    };
    // who is told in the next s seconds, still named by Luau every second
    let told = |peds: &[u64], s: f64| {
        seen();
        for i in 0..(s * 20.0) as u32 {
            if i % 20 == 0 && !peds.is_empty() {
                watch(peds);
            }
            host.run(0.05);
        }
        seen().into_iter().filter_map(|l| Some(l.strip_prefix("lp.rs.attack.seen \"")?.trim_end_matches('"').to_string())).collect::<Vec<_>>()
    };
    let shot = |id: u64| format!("{} shot", hex(id));
    let calm = |id: u64| {
        set("fight", id, 0.0);
        set("shoot", id, 0.0);
    };

    set("x", 5, 30.0);
    set("shoot", 5, 1.0);
    assert!(told(&[5, 6], 3.0).is_empty(), "shoots, but not at the officer");
    set("fight", 5, 1.0);
    assert_eq!(told(&[5, 6], 1.5), [shot(5)], "told once, not every tick");
    assert_eq!(told(&[5, 6], 2.0).len(), 1, "and again while it goes on");

    // the officer fires back; a second one joins in: still their idea
    set("shoot", 1, 1.0);
    set("fight", 6, 1.0);
    set("shoot", 6, 1.0);
    assert!(told(&[5, 6], 1.5).contains(&shot(6)));
    (calm(5), calm(6));
    told(&[5, 6], 1.0);
    // the officer fired first: nobody attacks them
    set("fight", 6, 1.0);
    set("shoot", 6, 1.0);
    assert!(told(&[5, 6], 6.0).is_empty(), "the officer shot first");
    (calm(6), set("shoot", 1, 0.0));
    told(&[5, 6], 10.0);

    // blows: only when they hurt, armour counts too
    set("x", 6, 1.5);
    set("armour", 1, 50.0);
    told(&[5, 6], 1.0);
    set("fight", 6, 1.0);
    assert!(told(&[5, 6], 2.0).is_empty(), "angry, but did nothing yet");
    set("armour", 1, 40.0);
    assert_eq!(told(&[5, 6], 1.5), [format!("{} melee", hex(6))]);
    told(&[5, 6], 1.0);
    set("x", 6, 25.0);
    set("health", 1, 80.0);
    assert_eq!(told(&[5, 6], 2.5), [shot(6)], "hurt from far away: a gun");
    calm(6);
    told(&[5, 6], 1.0);
    // the officer hit them first
    set("x", 6, 1.5);
    set("health", 6, 90.0);
    told(&[5, 6], 1.0);
    set("fight", 6, 1.0);
    set("health", 1, 70.0);
    assert!(told(&[5, 6], 3.0).is_empty(), "the officer hit first");

    // dead, no longer named, off, bad input
    set("fight", 5, 1.0);
    set("shoot", 5, 1.0);
    set("dead", 5, 1.0);
    assert!(told(&[5], 3.0).is_empty(), "the dead attack nobody");
    set("dead", 5, 0.0);
    assert!(!told(&[5], 1.0).is_empty());
    told(&[], 4.0);
    assert!(told(&[], 3.0).is_empty(), "not named any more");
    watch(&[5]);
    host.send("lp.rs.attack.off", "");
    assert!(told(&[], 3.0).is_empty());
    for bad in ["\"\"", "\"12\"", &format!("\"{} zz 12\"", hex(1))] {
        host.send("lp.rs.attack.watch", bad);
    }
    assert!(told(&[], 1.0).is_empty());
    host.shutdown();
}
