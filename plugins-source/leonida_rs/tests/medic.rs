// Order of the patients, treating, a revival, the way back; the test item; bad input.
mod common;
use common::*;
use leonida_rs::{ffi::NativeCtx, medic::revive_chance};
use std::sync::Mutex;

/// Health of the peds 3, 4, 5 (0 = dead); 1 is the medic, 2 the ambulance. Everyone stands at the same place.
static HEALTH: Mutex<[i32; 6]> = Mutex::new([0, 200, 200, 200, 0, 100]);
/// Ped 5 lies incapacitated until REVIVE_INJURED_PED; ending its tasks is not enough.
static LIES: Mutex<bool> = Mutex::new(true);
static IN_CAR: Mutex<bool> = Mutex::new(false);

fn reply(native: u64, c: &mut NativeCtx) {
    let id = c.args[0] as usize;
    let mut hp = HEALTH.lock().unwrap();
    if native == hash("ENTITY::GET_ENTITY_COORDS") {
        c.returns = [0; 4];
    } else if native == hash("PED::_IS_INCAPACITATED") {
        assert_eq!(c.arg_count, 4);
        c.returns[0] = u64::from(id == 5 && *LIES.lock().unwrap());
    } else if ["PED::IS_PED_RAGDOLL", "TASK::IS_PED_IN_WRITHE", "PED::_IS_PED_DYING"].iter().any(|n| native == hash(n)) {
        c.returns[0] = 0;
    } else if native == hash("TASK::CLEAR_PED_TASKS_IMMEDIATELY") {
        assert_eq!((id, c.arg_count), (5, 4), "only the one on the ground");
    } else if native == hash("PED::IS_PED_DEAD_OR_DYING") {
        c.returns[0] = u64::from(hp[id] == 0);
    } else if native == hash("ENTITY::GET_ENTITY_HEALTH") {
        c.returns[0] = hp[id] as u64;
    } else if native == hash("ENTITY::GET_ENTITY_MAX_HEALTH") {
        c.returns[0] = 200;
    } else if native == hash("ENTITY::SET_ENTITY_HEALTH") {
        hp[id] = c.args[2] as i32;
    } else if native == hash("PED::REVIVE_INJURED_PED") {
        assert_eq!(c.arg_count, 2);
        if id == 5 {
            *LIES.lock().unwrap() = false;
        }
        hp[id] = 100; // the first native does nothing here
    } else if native == hash("TASK::TASK_ENTER_VEHICLE") {
        *IN_CAR.lock().unwrap() = true;
    } else if native == hash("PED::GET_VEHICLE_PED_IS_USING") {
        c.returns[0] = if id == 1 && *IN_CAR.lock().unwrap() { 2 } else { 0 };
    } else {
        c.returns[0] = 1;
    }
}

fn hex(id: u8) -> String {
    format!("{id:02x}{}", "0".repeat(30))
}

#[test]
fn medic_round() {
    assert_eq!([-1.0, 0.0, 59.0, 60.0, 119.0, 200.0, 240.0].map(revive_chance), [0.0, 60.0, 60.0, 40.0, 40.0, 20.0, 0.0]);

    *REPLY.lock().unwrap() = Some(reply);
    let host = load();
    host.send("lp.rs.ping", "");
    assert!(seen().iter().any(|l| l.starts_with("lp.rs.pong") && l.contains("medic")));
    let reports = || -> Vec<String> {
        let on = seen();
        on.iter().filter_map(|l| l.strip_prefix("lp.rs.medic.report ")).map(|l| l.trim_matches('"').to_string()).collect()
    };
    let run = |s: u32| (0..s * 10).for_each(|_| host.run(0.1));

    let start = |dead: &str| {
        let list = format!("\"{} {} {} {}:-1:0 {}:{dead} {}:-1:0\"", hex(1), hex(2), hex(3), hex(3), hex(4), hex(5));
        host.send("lp.rs.medic.start", &list);
        assert!(take_calls().is_empty(), "natives only on the tick");
        run(60);
        reports()
    };
    let want = |a: &str| vec![format!("{} {a}", hex(4)), format!("{} bad", hex(5)), format!("{} fine", hex(3)), "- done".into()];
    // dead first, then the worst hurt; roll 59 of 60 percent works
    assert_eq!(start("30:59"), want("revived"));
    assert_eq!(*HEALTH.lock().unwrap(), [0, 200, 200, 200, 200, 200]);
    assert!(!*LIES.lock().unwrap(), "the wounded one is helped up");

    let reset = || {
        *HEALTH.lock().unwrap() = [0, 200, 200, 200, 0, 100];
        *LIES.lock().unwrap() = false; // but badly hurt: the pose is ended all the same
        *IN_CAR.lock().unwrap() = false;
        take_calls();
    };
    // a missed roll and a revival that is not allowed: the natives are never called
    for dead in ["30:60", "-1:0"] {
        reset();
        assert_eq!(start(dead), want("dead"));
        let revive = [hash("PED::RESURRECT_PED"), hash("PED::REVIVE_INJURED_PED")];
        assert!(take_calls().iter().all(|c| !revive.contains(&c.0) || c.1[0] != 4));
    }

    // the test item, without a medic
    reset();
    host.send("lp.rs.medic.revive", &format!("\"{}\"", hex(4)));
    run(5);
    assert_eq!(reports(), [format!("{} revived", hex(4))]);

    // stopped: no further native; bad input does nothing
    host.send("lp.rs.medic.start", &format!("\"{} {} {} {}:-1:0\"", hex(1), hex(2), hex(3), hex(3)));
    run(1);
    host.send("lp.rs.medic.stop", "");
    take_calls();
    run(1);
    host.send("lp.rs.medic.start", "\"1 2 3\"");
    run(1);
    assert!(take_calls().is_empty() && reports().is_empty());
    host.shutdown();
}
