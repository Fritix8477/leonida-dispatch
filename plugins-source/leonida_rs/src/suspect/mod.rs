//! The mind of every suspect. brain.rs is the foundation: who somebody is, what they notice, and the one place that
//! decides. Each thing they can do is a file of its own in behaviours/. lib/leonida_dispatch/rue/brain.luau reports what
//! happens and carries the decision out. No natives here.
//!
//! lp.rs.suspect.new "<id> <facts> <auto|calm|behaviour> <seed>": facts are letters, g = guilty, a = armed, r = means to
//! run, k = means to kill, f = the officer is respected on the street, l = laughed at, - = nothing. The wish is for test calls: calm = never does anything, else the first thing they do.
//! lp.rs.suspect.see "<id> <dt> <calm|hands|drive|foot|fight> <flags> <metres> <units> <hurt 0..1>" some times a second; flags:
//! c = in their car, d = it can drive, w = officer on foot, g = gun in the officer's hand, s = being searched, b = shots just now, x = boxed in,
//! t = out of breath, v = an empty car close by, l = has something to throw away, - = nothing.
//! lp.rs.suspect.say "<id> <calm|warn> <skill 0..3>": the officer talks to them; the answer is calmer, angrier or same.
//! lp.rs.suspect.fail "<id> <behaviour>": it did not work, never again for this person.
//! Answer: lp.rs.suspect.do "<id> <behaviour>"; sign_car, sign_run, sign_fight come 1.5 to 3.5 s before somebody snaps.
pub mod behaviours;
pub mod brain;
use crate::common::*;
use crate::ffi::Host;
use brain::{Mind, Person, Place, Senses};

/// Minds kept; the oldest goes first.
const MINDS: usize = 16;

#[derive(Default)]
pub struct State {
    minds: Vec<(String, Mind)>,
}

fn senses(p: &[&str]) -> Option<(f64, Senses)> {
    let &[dt, place, flags, metres, units, hurt] = p else { return None };
    let has = |c| flags.contains(c);
    let place = match place {
        "calm" => Place::Calm,
        "hands" => Place::Hands,
        "drive" => Place::Drive,
        "foot" => Place::Foot,
        "fight" => Place::Fight,
        _ => return None,
    };
    let seen = Senses {
        place,
        in_car: has('c'),
        car_ok: has('d'),
        officer_walks: has('w'),
        gun: has('g'),
        searched: has('s'),
        shots: has('b'),
        stuck: has('x'),
        tired: has('t'),
        car_near: has('v'),
        loot: has('l'),
        metres: metres.parse().ok()?,
        units: units.parse().ok()?,
        hurt: hurt.parse().ok()?,
    };
    Some((dt.parse().ok()?, seen))
}

impl State {
    fn request(&mut self, host: &Host, name: &str, p: &[&str]) -> Option<()> {
        let (id, rest) = p.split_first()?;
        if name == "lp.rs.suspect.new" {
            let &[facts, wish, seed] = rest else { return None };
            let mind = Mind::new(facts, wish, seed.parse().ok()?);
            let Person { armed, guilty, nerve, temper, wild } = mind.person;
            log(host, &format!(
                "suspect {id}: guilty {guilty}, armed {armed}, nerve {nerve:.2}, temper {temper:.2}, wild {wild:.2}"));
            self.minds.retain(|m| m.0 != *id);
            if self.minds.len() >= MINDS {
                self.minds.remove(0);
            }
            self.minds.push(((*id).to_owned(), mind));
            return Some(());
        }
        let mind = self.minds.iter_mut().find(|m| m.0 == *id).map(|m| &mut m.1);
        if name == "lp.rs.suspect.fail" {
            let &[what] = rest else { return None };
            if let Some(mind) = mind {
                mind.failed(what);
            }
            return Some(());
        }
        if name == "lp.rs.suspect.say" {
            let &[how, skill] = rest else { return None };
            let skill = skill.parse().ok()?;
            if let Some(mind) = mind {
                let what = mind.talk(how == "warn", skill);
                log(host, &format!("suspect {id}: {how} -> {what}"));
                send(host, "lp.rs.suspect.do", &format!("\"{id} {what}\""));
            }
            return Some(());
        }
        let (dt, seen) = senses(rest)?;
        if let Some((what, why)) = mind.and_then(|m| m.think(dt, &seen)) {
            log(host, &format!("suspect {id}: {:?} -> {what} ({why})", seen.place));
            send(host, "lp.rs.suspect.do", &format!("\"{id} {what}\""));
        }
        Some(())
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "suspect"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.suspect.new", "lp.rs.suspect.see", "lp.rs.suspect.fail", "lp.rs.suspect.say"]
    }

    fn resolve(&mut self, _host: &Host) -> Result<(), &'static str> {
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        let p: Vec<&str> = text.split_ascii_whitespace().collect();
        if self.request(host, name, &p).is_none() {
            log(host, "leonida_rs: bad suspect request ignored");
        }
    }

    fn tick(&mut self, _host: &Host, _dt: f64) {}
}
