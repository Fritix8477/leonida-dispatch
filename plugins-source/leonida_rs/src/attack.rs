//! Who of the game's own people attacks the officer. Looks at the people Luau names and tells who shoots at the officer or
//! hits them; what becomes of it (chase, fight, arrest) is up to lib/leonida_dispatch/rue/attackers.luau.
//!
//! lp.rs.attack.watch "<officer> <ped> <ped> ..." adds people; one that is not named again for KEEP_S is forgotten.
//! lp.rs.attack.off forgets everybody.
//! -> lp.rs.attack.seen "<ped> <shot|melee>", at most every TELL_S per person.
//! Not told: people the officer went for first (shot, or hurt them shortly before they turned on the officer).
use crate::common::*;
use crate::ffi::Host;

const KEEP_S: f64 = 4.0;
const LOOK_S: f64 = 0.2;
const TELL_S: f64 = 2.0;
/// A fight that starts this soon after the officer fired, or after the person got hurt, was not their idea.
const PROVOKED_S: f64 = 8.0;
/// The officer lost health this recently: it was somebody who fights them.
const HURT_S: f64 = 0.6;
/// Who hurts the officer from farther away than this has a gun.
const MELEE_M: f32 = 4.0;

struct Natives {
    exists: u64,
    dead: u64,
    coords: u64,
    health: u64,
    armour: u64,
    in_combat: u64,
    shooting: u64,
}

impl Natives {
    fn yes(&self, host: &Host, hash: u64, args: &[u64]) -> bool {
        invoke(host, hash, args).is_some_and(|r| r[0] & 0xFF != 0)
    }

    fn alive(&self, host: &Host, e: Entity) -> bool {
        self.yes(host, self.exists, &e) && !self.yes(host, self.dead, &[e[0], e[1], 1])
    }

    fn health(&self, host: &Host, e: Entity) -> f32 {
        invoke(host, self.health, &e).map_or(0.0, |r| r[0] as u32 as i32 as f32)
    }

    fn distance(&self, host: &Host, a: Entity, b: Entity) -> Option<f32> {
        let pos = |e: Entity| {
            invoke(host, self.coords, &[e[0], e[1], 1])
                .map(|r| [r[0] as u32, (r[0] >> 32) as u32, r[1] as u32].map(f32::from_bits))
        };
        let (a, b) = (pos(a)?, pos(b)?);
        Some((0..3).map(|i| (a[i] - b[i]).powi(2)).sum::<f32>().sqrt())
    }
}

struct Person {
    ped: Entity,
    /// Seconds since Luau named them.
    age: f64,
    health: f32,
    /// Seconds since they lost health.
    hurt: f64,
    fighting: bool,
    provoked: bool,
    /// Seconds until they may be told again.
    quiet: f64,
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    officer: Option<Entity>,
    people: Vec<Person>,
    /// Health and armour of the officer at the last look.
    health: Option<f32>,
    /// Seconds since the officer fired / lost health; None = not yet.
    fired: Option<f64>,
    hurt: Option<f64>,
    t: f64,
}

fn within(since: Option<f64>, s: f64) -> bool {
    since.is_some_and(|t| t < s)
}

impl State {
    fn clear(&mut self) {
        *self = State { natives: self.natives.take(), ..State::default() };
    }

    /// Who started to fight the officer, and whose idea it was.
    fn look(&mut self, host: &Host, officer: Entity, step: f64) {
        let Some(n) = &self.natives else { return };
        self.people.iter_mut().for_each(|p| p.age += step);
        self.people.retain(|p| p.age < KEEP_S && n.alive(host, p.ped));

        let armour = invoke(host, n.armour, &officer).map_or(0.0, |r| f32::from_bits(r[0] as u32));
        let health = n.health(host, officer) + armour;
        if self.health.is_some_and(|h| health < h - 0.5) {
            self.hurt = Some(0.0);
        }
        self.health = Some(health);

        // firing back at one attacker does not make the next one innocent
        let attacked = self.people.iter().any(|p| p.fighting && !p.provoked);
        for p in &mut self.people {
            let health = n.health(host, p.ped);
            p.hurt = if health < p.health { 0.0 } else { p.hurt + step };
            p.health = health;
            let fighting = n.yes(host, n.in_combat, &[p.ped[0], p.ped[1], officer[0], officer[1]]);
            if fighting && !p.fighting {
                p.provoked = p.hurt < PROVOKED_S || !attacked && within(self.fired, PROVOKED_S);
            }
            p.fighting = fighting;
        }
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "attack"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.attack.watch", "lp.rs.attack.off"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            dead: resolve(host, "PED::IS_PED_DEAD_OR_DYING")?,
            coords: resolve(host, "ENTITY::GET_ENTITY_COORDS")?,
            health: resolve(host, "ENTITY::GET_ENTITY_HEALTH")?,
            armour: resolve(host, "PED::_GET_PED_TOTAL_ARMOUR")?,
            in_combat: resolve(host, "PED::IS_PED_IN_COMBAT")?,
            shooting: resolve(host, "PED::IS_PED_SHOOTING")?,
        });
        Ok(())
    }

    fn event(&mut self, _host: &Host, name: &str, text: &str) {
        let mut names = text.split_ascii_whitespace().map(handle);
        let officer = names.next().flatten();
        if name != "lp.rs.attack.watch" || officer.is_none() {
            return self.clear();
        }
        if self.officer != officer {
            self.clear();
            self.officer = officer;
        }
        for ped in names.flatten().filter(|&p| Some(p) != officer) {
            match self.people.iter_mut().find(|p| p.ped == ped) {
                Some(p) => p.age = 0.0,
                None => self.people.push(Person {
                    ped, age: 0.0, health: 0.0, hurt: f64::MAX, fighting: false, provoked: false, quiet: 0.0,
                }),
            }
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        let Some(officer) = self.officer.filter(|_| !self.people.is_empty()) else { return };
        for since in [&mut self.fired, &mut self.hurt] {
            *since = since.map(|t| t + dt);
        }
        self.t += dt;
        if self.t >= LOOK_S {
            let step = std::mem::take(&mut self.t);
            self.look(host, officer, step);
        }
        let Some(n) = &self.natives else { return };
        // a shot shows for a moment only: every tick
        if n.yes(host, n.shooting, &officer) {
            self.fired = Some(0.0);
        }
        for p in self.people.iter_mut().filter(|p| p.fighting && !p.provoked) {
            p.quiet -= dt;
            if p.quiet > 0.0 {
                continue;
            }
            let how = if n.yes(host, n.shooting, &p.ped) {
                "shot"
            } else if within(self.hurt, HURT_S) {
                match n.distance(host, p.ped, officer) {
                    Some(d) if d > MELEE_M => "shot",
                    Some(_) => "melee",
                    None => continue,
                }
            } else {
                continue;
            };
            p.quiet = TELL_S;
            send(host, "lp.rs.attack.seen", &format!("\"{} {how}\"", hex(p.ped)));
        }
    }
}
