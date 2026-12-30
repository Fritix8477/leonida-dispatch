// The mind of a suspect: who snaps and how fast, what fits the situation, chains, bad input.
mod common;
use common::*;
use leonida_rs::suspect::brain::*;
use std::collections::HashMap;

const DT: f64 = 0.2;

fn at(place: Place) -> Senses {
    Senses { place, in_car: true, car_ok: true, officer_walks: true, gun: false, searched: false, shots: false, stuck: false, tired: false, car_near: false, loot: false, metres: 3.0, units: 0.0, hurt: 0.0 }
}

/// (what, seconds) of the first thing that happens within s seconds; signs and moves on the run do not count.
fn wait(m: &mut Mind, s: f64, now: &Senses) -> Option<(&'static str, f64)> {
    (1..=(s / DT) as u32).find_map(|i| m.think(DT, now).map(|d| (d.0, f64::from(i) * DT))
        .filter(|d| !d.0.starts_with("sign_") && !["zigzag", "drop", "steal_car"].contains(&d.0)))
}

/// What 2000 people of this kind do first within s seconds, in percent of all.
fn crowd(facts: &str, s: f64, now: &Senses) -> HashMap<&'static str, f64> {
    let mut n = HashMap::new();
    for seed in 0..2000 {
        let what = wait(&mut Mind::new(facts, "auto", seed), s, now).map_or("nothing", |d| d.0);
        *n.entry(what).or_default() += 0.05;
    }
    n
}

#[test]
fn suspects() {
    // two minutes at the window
    let n = crowd("-", 120.0, &at(Place::Calm));
    assert!((93.0..98.0).contains(&n["nothing"]) && !n.contains_key("shoot_go") && !n.contains_key("shoot_out"), "{n:?}");
    let n = crowd("g", 120.0, &at(Place::Calm));
    assert!((45.0..56.0).contains(&n["nothing"]) && n.len() == 6, "everything can happen: {n:?}");
    let n = crowd("ga", 120.0, &at(Place::Calm));
    assert!(n["shoot_go"] + n["shoot_out"] > n["floor"] && !n.contains_key("fists"), "{n:?}");
    // out of the car nobody drives; a broken car neither
    let n = crowd("g", 120.0, &Senses { in_car: false, ..at(Place::Calm) });
    assert!(!n.contains_key("floor") && !n.contains_key("shoot_go") && n["run"] > 15.0, "{n:?}");
    assert!(!crowd("g", 120.0, &Senses { car_ok: false, ..at(Place::Calm) }).contains_key("floor"));
    // nobody does anything while the officer is far away
    assert_eq!(crowd("g", 120.0, &Senses { metres: 40.0, ..at(Place::Calm) }).len(), 1);

    // random moments: some at once, some late
    let mut times: Vec<f64> = (0..500).filter_map(|i| wait(&mut Mind::new("r", "auto", i), 300.0, &at(Place::Calm))).map(|d| d.1).collect();
    times.sort_by(f64::total_cmp);
    assert!(times.len() == 500 && times[0] >= 2.0 && times[50] < 8.0 && (7.0..17.0).contains(&times[250]) && times[450] > 20.0,
        "{} {} {}", times[50], times[250], times[450]);

    // backup calms, the search and a turned back do not
    let quick = |now: Senses| 100.0 - crowd("g", 10.0, &now)["nothing"];
    let plain = quick(at(Place::Calm));
    assert!(quick(Senses { units: 3.0, ..at(Place::Calm) }) < plain * 0.8);
    assert!(quick(Senses { searched: true, ..at(Place::Calm) }) > plain * 1.3);

    // once they are at it: every way on fits the situation
    let n = crowd("ga", 60.0, &at(Place::Foot));
    assert!(n.keys().all(|k| ["nothing", "shoot_out", "give_up"].contains(k)) && n.len() == 3, "{n:?}");
    let n = crowd("ga", 60.0, &at(Place::Fight));
    assert!(n.keys().all(|k| ["nothing", "run", "give_up"].contains(k)), "{n:?}");
    let hurt = crowd("ga", 15.0, &Senses { hurt: 0.8, ..at(Place::Fight) });
    assert!(hurt["give_up"] > 2.0 * crowd("ga", 15.0, &at(Place::Fight))["give_up"], "{hurt:?}");
    let n = crowd("g", 60.0, &at(Place::Drive));
    assert!(n.len() == 2 && n["give_up"] > 5.0 && n["give_up"] < 40.0, "{n:?}");

    // shots from the moving car: only with a gun, only close, not all of them
    let n = crowd("ga", 60.0, &at(Place::Drive));
    assert!((40.0..90.0).contains(&n["shoot_drive"]), "{n:?}");
    let n = crowd("ga", 60.0, &Senses { metres: 80.0, ..at(Place::Drive) });
    assert!(!n.contains_key("shoot_drive"), "{n:?}");

    // boxed in, about three seconds until the car is held: some jump out, some shoot, some just sit there
    let n = crowd("ga", 4.0, &Senses { stuck: true, ..at(Place::Drive) });
    assert!(n["run"] > 25.0 && n["shoot_out"] > 5.0 && n["nothing"] > 20.0, "{n:?}");
    let tired = crowd("g", 30.0, &Senses { tired: true, ..at(Place::Foot) })["give_up"];
    assert!(tired > 1.5 * crowd("g", 30.0, &at(Place::Foot))["give_up"], "{tired}");

    let shot_at = crowd("g", 20.0, &Senses { shots: true, ..at(Place::Foot) })["give_up"];
    assert!(shot_at > 1.5 * crowd("g", 20.0, &at(Place::Foot))["give_up"], "{shot_at}");

    // test calls: calm never, a wish comes first, then the person goes on by themselves
    assert_eq!(wait(&mut Mind::new("gark", "calm", 1), 600.0, &at(Place::Calm)), None);
    for seed in 0..50 {
        let mut m = Mind::new("-", "shoot_go", seed);
        assert_eq!(wait(&mut m, 300.0, &at(Place::Calm)).unwrap().0, "shoot_go");
        assert!(wait(&mut m, 900.0, &at(Place::Fight)).is_some());
        assert_eq!(wait(&mut Mind::new("k", "auto", seed), 300.0, &at(Place::Calm)).unwrap().0, "shoot_out");
    }
    // gave up and snaps again: it happens
    let again = (0..300).filter(|&i| {
        let mut m = Mind::new("g", "run", i);
        wait(&mut m, 300.0, &at(Place::Calm));
        while wait(&mut m, 5.0, &at(Place::Foot)).is_none_or(|d| d.0 != "give_up") {}
        wait(&mut m, 60.0, &Senses { in_car: false, ..at(Place::Calm) }).is_some()
    }).count();
    assert!((100..299).contains(&again), "{again}");
    // what did not work is never tried again
    let mut m = Mind::new("g", "floor", 3);
    m.failed("floor");
    assert!((0..200).filter_map(|_| wait(&mut m, 60.0, &at(Place::Calm))).all(|d| d.0 != "floor"));

    // nobody snaps without a sign: 1 to 4 seconds before, and always one that fits
    for seed in 0..400 {
        let mut m = Mind::new("ga", "auto", seed);
        let mut sign = None;
        for i in 0..600 {
            match (m.think(DT, &at(Place::Calm)), sign) {
                (Some((what, _)), None) => {
                    assert!(what.starts_with("sign_"), "{what} out of the blue");
                    sign = Some((what, i));
                }
                (Some((what, _)), Some((said, t))) => {
                    assert!((7..=18).contains(&(i - t)), "{} ticks", i - t);
                    assert_eq!(said, match what { "floor" | "shoot_go" => "sign_car", "run" => "sign_run", _ => "sign_fight" });
                    break;
                }
                _ => {}
            }
        }
    }
    // hands up: some run when you come alone and without a gun, nobody at gunpoint or with help
    let hands = Senses { in_car: false, ..at(Place::Hands) };
    let n = crowd("g", 30.0, &hands);
    assert!(n.len() == 2 && (10.0..45.0).contains(&n["run"]), "{n:?}");
    assert_eq!(crowd("g", 30.0, &Senses { gun: true, ..hands }).len(), 1);
    assert_eq!(crowd("g", 30.0, &Senses { in_car: false, units: 1.0, ..at(Place::Hands) }).len(), 1);
    // on the run
    let first = |now: Senses| (0..500).filter_map(|i| {
        let mut m = Mind::new("g", "auto", i);
        (0..150).find_map(|_| m.think(DT, &now)).map(|d| d.0)
    }).collect::<Vec<_>>();
    assert!(first(Senses { metres: 15.0, car_near: true, loot: true, ..at(Place::Foot) }).iter().any(|w| *w == "steal_car"));
    let far = first(Senses { metres: 60.0, ..at(Place::Foot) });
    assert!(far.contains(&"hide") && !far.contains(&"zigzag") && !far.contains(&"steal_car") && !far.contains(&"drop"));
    // calm words help, more so with practice; threats backfire with the stubborn
    let snaps = |talk: Option<(bool, f64)>| (0..1000).filter(|&i| {
        let mut m = Mind::new("g", "auto", i);
        if let Some((warn, skill)) = talk {
            m.talk(warn, skill);
        }
        wait(&mut m, 40.0, &at(Place::Calm)).is_some()
    }).count();
    let (alone, calm, pro) = (snaps(None), snaps(Some((false, 0.0))), snaps(Some((false, 3.0))));
    assert!(calm < alone && pro < calm, "{alone} {calm} {pro}");
    let said: Vec<_> = (0..200).map(|i| Mind::new("g", "auto", i).talk(true, 0.0)).collect();
    assert!(["calmer", "angrier", "same"].iter().all(|w| said.contains(w)));

    // over the events
    let host = load();
    host.send("lp.rs.ping", "");
    assert!(seen().iter().any(|l| l.starts_with("lp.rs.pong") && l.contains("suspect")));
    host.send("lp.rs.suspect.new", "\"1 g run 5\"");
    host.send("lp.rs.suspect.new", "\"2 - calm 5\"");
    for _ in 0..500 {
        host.send("lp.rs.suspect.see", "\"2 0.2 calm cdw 3.0 0 0.00\"");
        host.send("lp.rs.suspect.see", "\"9 0.2 calm cdw 3.0 0 0.00\"");
    }
    assert!(!seen().iter().any(|l| l.contains("suspect.do")));
    for _ in 0..1500 {
        host.send("lp.rs.suspect.see", "\"1 0.2 calm cdw 3.0 0 0.00\"");
        if seen().contains(&"lp.rs.suspect.do \"1 run\"".to_owned()) {
            host.send("lp.rs.suspect.fail", "\"1 run\"");
            host.send("lp.rs.suspect.fail", "\"9 run\"");
            assert!(seen().is_empty());
            for (name, bad) in [("new", ""), ("new", "1 g run x"), ("see", "1"), ("see", "1 0.2 bed c 3 0 0"), ("fail", "1"), ("say", "1 calm x")] {
                host.send(&format!("lp.rs.suspect.{name}"), &format!("\"{bad}\""));
            }
            assert_eq!(seen().len(), 6);
            host.shutdown();
            return;
        }
    }
    panic!("nothing happened");
}
