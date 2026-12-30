// Targets of a shoot-out: the nearest enemy, the player, a new one when the target is down; bad input.
mod common;
use common::*;
use leonida_rs::ffi::NativeCtx;
use std::sync::Mutex;

static DEAD: Mutex<Vec<u64>> = Mutex::new(Vec::new());
static IN_COMBAT: Mutex<bool> = Mutex::new(true);
/// Only (who, with whom) is in combat, whatever IN_COMBAT says.
static PAIR: Mutex<Option<(u64, u64)>> = Mutex::new(None);
static SHOOTING: Mutex<Option<u64>> = Mutex::new(None);

/// Everyone stands on a line, at x = their number.
fn reply(native: u64, c: &mut NativeCtx) {
    let id = c.args[0];
    c.returns = [0; 4];
    if native == hash("ENTITY::GET_ENTITY_COORDS") {
        c.returns[0] = u64::from((id as f32).to_bits());
    } else if native == hash("PED::IS_PED_DEAD_OR_DYING") {
        c.returns[0] = u64::from(DEAD.lock().unwrap().contains(&id));
    } else if native == hash("PED::IS_PED_IN_COMBAT") {
        let pair = *PAIR.lock().unwrap();
        c.returns[0] = u64::from(*IN_COMBAT.lock().unwrap() || pair == Some((id, c.args[2])));
    } else if native == hash("PED::IS_PED_SHOOTING") {
        c.returns[0] = u64::from(*SHOOTING.lock().unwrap() == Some(id));
    } else {
        c.returns[0] = 1;
    }
}

fn hex(id: u8) -> String {
    format!("{id:02x}{}", "0".repeat(30))
}

#[test]
fn shoot_out() {
    *REPLY.lock().unwrap() = Some(reply);
    let host = load();
    host.send("lp.rs.ping", "");
    assert!(seen().iter().any(|l| l.starts_with("lp.rs.pong") && l.contains("fight")));
    // (who, at whom) of the orders given in the next s seconds
    let orders = |s: f64| {
        take_calls();
        (0..(s * 10.0) as u32).for_each(|_| host.run(0.1));
        let combat = hash("TASK::TASK_COMBAT_PED");
        let mut list: Vec<_> = take_calls().into_iter().filter(|c| c.0 == combat).map(|c| {
            assert_eq!(c.1[4..], [0, 16, 6000, 0], "the approved arguments");
            (c.1[0], c.1[2])
        }).collect();
        list.sort();
        list
    };
    let join = |id: u8, side: u8, at: &str| host.send("lp.rs.fight.join", &format!("\"{} {side} {at}\"", hex(id)));

    join(2, 0, "any");
    assert!(orders(1.0).is_empty(), "nobody fights before the start");

    // player 1; officers 2, 3; gang 6 (on the player), 7, 9
    host.send("lp.rs.fight.start", &format!("\"{}\"", hex(1)));
    join(2, 0, "any");
    assert!(orders(1.0).is_empty(), "an officer alone has no target, never the player");
    join(3, 0, "any");
    join(6, 1, "player");
    join(7, 1, "any");
    join(9, 1, "any");
    assert_eq!(orders(1.0), [(2, 6), (3, 6), (6, 1), (7, 3), (9, 3)]);
    assert!(orders(10.0).is_empty(), "no new order while they fight");

    DEAD.lock().unwrap().push(3);
    assert_eq!(orders(1.0), [(7, 2), (9, 2)], "the next officer");
    DEAD.lock().unwrap().push(2);
    assert_eq!(orders(1.0), [(7, 1), (9, 1)], "the officers are down: all on the player");

    *IN_COMBAT.lock().unwrap() = false;
    assert_eq!(orders(5.0), [(6, 1), (7, 1), (9, 1)], "ordered again when the fight stalls");
    DEAD.lock().unwrap().push(1);
    assert!(orders(6.0).is_empty(), "the player is down: nobody left to shoot at");

    // 49 m away and no fight: closer first, then the order again
    DEAD.lock().unwrap().clear();
    host.send("lp.rs.fight.start", &format!("\"{}\"", hex(1)));
    join(50, 1, "any");
    take_calls();
    (0..95).for_each(|_| host.run(0.1));
    let (combat, go_to) = (hash("TASK::TASK_COMBAT_PED"), hash("TASK::TASK_GO_TO_ENTITY"));
    let order: Vec<_> = take_calls().into_iter().map(|c| c.0).filter(|c| [combat, go_to].contains(c)).collect();
    assert_eq!(order, [combat, go_to, combat], "in turns");

    // fights somebody else than ordered, or fires: left alone. Nothing at all: the player is the target soon
    DEAD.lock().unwrap().clear();
    host.send("lp.rs.fight.start", &format!("\"{}\"", hex(1)));
    join(2, 0, "any");
    join(3, 0, "any");
    join(5, 1, "any");
    orders(1.0);
    *PAIR.lock().unwrap() = Some((5, 2));
    assert!(!orders(10.0).iter().any(|o| o.0 == 5), "in combat with another enemy");
    *PAIR.lock().unwrap() = None;
    *SHOOTING.lock().unwrap() = Some(5);
    assert!(!orders(10.0).iter().any(|o| o.0 == 5), "firing");
    *SHOOTING.lock().unwrap() = None;
    assert!(orders(14.0).contains(&(5, 1)), "no use: the player is next");
    host.send("lp.rs.fight.leave", &format!("\"{}\"", hex(5)));
    assert!(!orders(10.0).iter().any(|o| o.0 == 5), "left the fight");

    // two gangs and the player: they fight each other first
    DEAD.lock().unwrap().clear();
    *IN_COMBAT.lock().unwrap() = true;
    host.send("lp.rs.fight.start", &format!("\"{}\"", hex(1)));
    join(4, 1, "any");
    join(8, 2, "any");
    assert_eq!(orders(1.0), [(4, 8), (8, 4)]);

    // nerves: nobody gives up while all stand; when two of three are down the last one soon has enough, once
    host.send("lp.rs.fight.start", &format!("\"{}\"", hex(1)));
    join(4, 1, "any+");
    join(6, 1, "any+");
    join(8, 1, "any+");
    join(9, 2, "any");
    let over = |s: f64| {
        seen();
        (0..(s * 10.0) as u32).for_each(|_| host.run(0.1));
        seen().into_iter().filter(|l| l.starts_with("lp.rs.fight.over")).collect::<Vec<_>>()
    };
    assert!(over(120.0).is_empty(), "all stand");
    DEAD.lock().unwrap().extend([4, 6]);
    let gone = over(60.0);
    assert!(gone.len() == 1 && gone[0].contains(&hex(8)) && (gone[0].contains("hands") || gone[0].contains("run")), "{gone:?}");
    assert!(orders(6.0).is_empty(), "who gave up fights nobody and is no target");
    DEAD.lock().unwrap().clear();

    for bad in ["\"\"", "\"12 1 any\"", &format!("\"{} x any\"", hex(5)), &format!("\"{} 1 all\"", hex(5))] {
        host.send("lp.rs.fight.join", bad);
    }
    host.send("lp.rs.fight.stop", "");
    assert!(orders(5.0).is_empty());
    host.shutdown();
}
