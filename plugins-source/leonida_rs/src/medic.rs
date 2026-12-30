//! The ambulance's medic: gets out, goes from patient to patient (dead first, then the worst hurt), treats them, gets
//! back in. Who is a patient and every text on screen is up to lib/leonida_dispatch/rue/medic.luau.
//!
//! lp.rs.medic.start "<medic> <car> <player> <patient>:<seconds dead>:<roll 0-99> ..."; seconds -1 = never try to revive.
//! lp.rs.medic.stop, lp.rs.medic.revive "<ped>" (test item: a revival without a medic).
//! -> lp.rs.medic.report "<patient or -> <fine|light|bad|down|revived|dead|away|done>
//! (down = treated, but still on the ground)"
use crate::common::*;
use crate::ffi::Host;

const RUN: f32 = 2.0; // move speed of TASK_GO_TO_ENTITY, as the backup officer's walk to the car
const REACH_M: f32 = 2.5;
const WALK_S: f64 = 25.0;
const EXAMINE_S: f64 = 6.0;
const RESCUE_S: f64 = 10.0;
const BAD: f64 = 0.6; // of full health
const STAND_INSPECT: u64 = 0xA178_4D18; // Library: "Stand Inspect (Female, Male)"
const KNEEL_INSPECT: u64 = 0x0E72_6ECF; // Library: kneel family, looks at the ground

struct Natives {
    exists: u64,
    coords: u64,
    dead: u64,
    health: u64,
    max_health: u64,
    set_health: u64,
    warp_out: u64,
    go_to: u64,
    clear: u64,
    enter: u64,
    put_in: u64,
    vehicle: u64,
    scenario: u64,
    blocking: u64,
    clear_now: u64,
    ragdoll: u64,
    /// Not verified, only asked. A shot suspect lies in the game's "incapacitated" task: not dead, no ragdoll.
    writhe: Option<u64>,
    incapacitated: Option<u64>,
    dying: Option<u64>,
    /// Unverified, approved by the user (2026-12-23). Decompiled: both take one handle and do nothing for a zero handle or
    /// a ped that is not badly hurt.
    resurrect: Option<u64>,
    revive_injured: Option<u64>,
}

#[derive(Clone, Copy)]
struct Patient {
    ped: Entity,
    dead_s: f64,
    roll: f64,
}

struct Start {
    medic: Entity,
    car: Entity,
    player: Entity,
    patients: Vec<Patient>,
}

#[derive(Clone, Copy, PartialEq)]
enum Step {
    Next,
    Walk,
    Treat,
    Up,
    Revive,
    Back,
    Board,
}

struct Job {
    medic: Entity,
    car: Entity,
    player: Entity,
    left: Vec<Patient>,
    now: Option<Patient>,
    was_dead: bool,
    found: &'static str,
    step: Step,
    t: f64,
    order_t: f64,
    revival: Revival,
}

#[derive(Default)]
struct Revival {
    tried: usize,
    t: f64,
}

fn parse(text: &str) -> Option<Start> {
    let mut it = text.split_ascii_whitespace();
    let (medic, car, player) = (handle(it.next()?)?, handle(it.next()?)?, handle(it.next()?)?);
    let patients = it
        .map(|p| {
            let mut f = p.split(':');
            let ped = handle(f.next()?)?;
            let mut num = || f.next()?.parse::<f64>().ok().filter(|v| v.is_finite());
            Some(Patient { ped, dead_s: num()?, roll: num()? })
        })
        .collect::<Option<Vec<_>>>()?;
    Some(Start { medic, car, player, patients })
}

/// Percent, by the seconds since the death.
pub fn revive_chance(dead_s: f64) -> f64 {
    match dead_s {
        s if s < 0.0 => 0.0,
        s if s < 60.0 => 60.0,
        s if s < 120.0 => 40.0,
        s if s < 240.0 => 20.0,
        _ => 0.0,
    }
}

fn run(host: &Host, hash: u64, args: &[u64]) -> [u64; 4] {
    invoke(host, hash, args).unwrap_or_default()
}

fn yes(host: &Host, hash: u64, args: &[u64]) -> bool {
    run(host, hash, args)[0] & 0xFF != 0
}

fn report(host: &Host, ped: Option<Entity>, what: &str) {
    let who = ped.map_or("-".into(), hex);
    log(host, &format!("leonida_rs: medic: {who} {what}"));
    send(host, "lp.rs.medic.report", &format!("\"{who} {what}\""));
}

impl Natives {
    fn exists(&self, host: &Host, e: Entity) -> bool {
        yes(host, self.exists, &e)
    }

    fn dead(&self, host: &Host, e: Entity) -> bool {
        yes(host, self.dead, &[e[0], e[1], 1])
    }

    /// Health as a share of the most it can be; 1 when it cannot be read.
    fn share(&self, host: &Host, e: Entity) -> f64 {
        let int = |h: u64| f64::from(run(host, h, &e)[0] as i32);
        let max = int(self.max_health);
        if max > 0.0 { int(self.health) / max } else { 1.0 }
    }

    fn heal(&self, host: &Host, e: Entity) {
        let max = run(host, self.max_health, &e)[0] as i32;
        if max > 0 {
            run(host, self.set_health, &[e[0], e[1], max as u64, 0, 0, 0, 0]);
        }
    }

    fn pos(&self, host: &Host, e: Entity) -> Option<[f32; 3]> {
        invoke(host, self.coords, &[e[0], e[1], 1])
            .map(|r| [r[0] as u32, (r[0] >> 32) as u32, r[1] as u32].map(f32::from_bits))
    }

    /// Lies wounded on the ground, by the game's own states.
    fn down(&self, host: &Host, e: Entity) -> bool {
        let ask = |h: Option<u64>, args: &[u64]| h.is_some_and(|h| yes(host, h, args));
        ask(self.incapacitated, &[e[0], e[1], 0, 0])
            || ask(self.dying, &e)
            || ask(self.writhe, &e)
            || yes(host, self.ragdoll, &e)
    }

    /// All signs in one log line, so a state the code does not know can be read there.
    fn log_state(&self, host: &Host, e: Entity, medic: Entity, when: &str) {
        let ask = |h: Option<u64>, args: &[u64]| h.map(|h| yes(host, h, args));
        let below = self.pos(host, medic).zip(self.pos(host, e)).map_or(0.0, |(m, p)| m[2] - p[2]);
        log(host, &format!(
            "leonida_rs: medic: {when}: health {:.2}, dead {}, incapacitated {:?}, dying {:?}, writhe {:?}, ragdoll {}, in car {}, {below:.2} m below",
            self.share(host, e), self.dead(host, e), ask(self.incapacitated, &[e[0], e[1], 0, 0]), ask(self.dying, &e),
            ask(self.writhe, &e), yes(host, self.ragdoll, &e), self.in_car(host, e),
        ));
    }

    fn in_car(&self, host: &Host, e: Entity) -> bool {
        run(host, self.vehicle, &[e[0], e[1], 0])[..2] != [0, 0]
    }

    /// Infinity when a position cannot be read.
    fn distance(&self, host: &Host, a: Entity, b: Entity) -> f32 {
        let (Some(a), Some(b)) = (self.pos(host, a), self.pos(host, b)) else { return f32::INFINITY };
        ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2) + (a[2] - b[2]).powi(2)).sqrt()
    }

    fn walk(&self, host: &Host, ped: Entity, to: Entity) {
        let speed = u64::from(RUN.to_bits());
        run(host, self.go_to, &[ped[0], ped[1], to[0], to[1], 20000, u64::from(1.2f32.to_bits()), speed]);
    }

    /// Some(up) when it is decided: ends the wounded pose, then the stronger ways. The next only if they still lie there.
    fn help_up(&self, host: &Host, r: &mut Revival, ped: Entity, dt: f64) -> Option<bool> {
        r.t += dt;
        if r.tried > 0 && r.t < 1.5 {
            return None;
        }
        if r.tried > 0 && !self.down(host, ped) && !self.dead(host, ped) {
            return Some(true);
        }
        let ways = [(Some(self.clear_now), "clear tasks"), (self.revive_injured, "revive injured"), (self.resurrect, "resurrect")];
        let Some((native, name)) = ways.get(r.tried) else { return Some(false) };
        r.tried += 1;
        r.t = 0.0;
        if let Some(native) = native {
            log(host, &format!("leonida_rs: medic: helping up: {name}"));
            let args = [ped[0], ped[1], 0, 0];
            run(host, *native, if r.tried == 1 { &args } else { &args[..2] });
            run(host, self.blocking, &[ped[0], ped[1], 1]);
            self.heal(host, ped);
        }
        None
    }

    /// Some(alive) when it is decided. One native per second, the next only if the ped is still dead.
    fn revive(&self, host: &Host, r: &mut Revival, ped: Entity, dt: f64) -> Option<bool> {
        r.t += dt;
        if r.tried > 0 && r.t < 1.0 {
            return None;
        }
        if r.tried > 0 && !self.dead(host, ped) {
            self.heal(host, ped);
            run(host, self.blocking, &[ped[0], ped[1], 1]); // no panic when they get up
            return Some(true);
        }
        let Some(native) = [self.resurrect, self.revive_injured].get(r.tried).copied() else { return Some(false) };
        r.tried += 1;
        r.t = 0.0;
        if let Some(native) = native {
            // the line before the call: names the native if the game goes down in it
            log(host, &format!("leonida_rs: medic: revive native {} of 2", r.tried));
            run(host, native, &ped);
        }
        None
    }
}

impl Job {
    fn go(&mut self, step: Step) {
        (self.step, self.t, self.order_t) = (step, 0.0, f64::INFINITY);
    }

    fn finish(&mut self, host: &Host, what: &str) {
        report(host, self.now.take().map(|p| p.ped), what);
        self.go(Step::Next);
    }

    /// Walks to `to`, ordered again every 3 s. True once there.
    fn walk(&mut self, host: &Host, n: &Natives, to: Entity, reach: f32, dt: f64) -> bool {
        self.order_t += dt;
        if n.distance(host, self.medic, to) <= reach {
            return true;
        }
        if self.order_t >= 3.0 {
            self.order_t = 0.0;
            n.walk(host, self.medic, to);
        }
        false
    }

    /// True when the medic is back in the car or gone.
    fn tick(&mut self, host: &Host, n: &Natives, dt: f64) -> bool {
        if !n.exists(host, self.medic) || !n.exists(host, self.car) {
            return true; // Lua sees it as well and ends the unit
        }
        if let Some(p) = self.now {
            if !n.exists(host, p.ped) {
                self.finish(host, "away");
                return false;
            }
        }
        self.t += dt;
        match self.step {
            Step::Next => {
                self.left.retain(|p| n.exists(host, p.ped));
                let worst = |p: &Patient| if n.dead(host, p.ped) { -1.0 } else { n.share(host, p.ped) };
                let next = (0..self.left.len()).min_by(|&a, &b| worst(&self.left[a]).total_cmp(&worst(&self.left[b])));
                self.now = next.map(|i| self.left.remove(i));
                self.go(if self.now.is_some() { Step::Walk } else { Step::Back });
            }
            Step::Walk => {
                let Some(p) = self.now else { return false };
                // someone in a car or behind a kerb is only reached to a few metres
                let reach = if self.t > 8.0 { REACH_M * 2.0 } else { REACH_M };
                if self.walk(host, n, p.ped, reach, dt) {
                    self.was_dead = n.dead(host, p.ped);
                    n.log_state(host, p.ped, self.medic, "found");
                    let (scenario, s) =
                        if self.was_dead {
                            (KNEEL_INSPECT, RESCUE_S)
                        } else if n.down(host, p.ped) || n.share(host, p.ped) < BAD && !n.in_car(host, p.ped) {
                            (KNEEL_INSPECT, EXAMINE_S)
                        } else {
                            (STAND_INSPECT, EXAMINE_S)
                        };
                    let m = self.medic;
                    run(host, n.scenario, &[m[0], m[1], scenario, (s * 1000.0) as u64, 1, 0, 0, 0]);
                    self.go(Step::Treat);
                } else if self.t > WALK_S {
                    self.finish(host, "away");
                }
            }
            Step::Treat => {
                let Some(p) = self.now else { return false };
                if self.t < if self.was_dead { RESCUE_S } else { EXAMINE_S } {
                    return false;
                }
                run(host, n.clear, &[self.medic[0], self.medic[1], 1]);
                if n.dead(host, p.ped) {
                    if p.roll < revive_chance(p.dead_s) {
                        self.revival = Revival::default();
                        self.go(Step::Revive);
                    } else {
                        self.finish(host, "dead");
                    }
                } else if n.distance(host, self.medic, p.ped) > REACH_M * 3.0 {
                    self.finish(host, "away"); // walked off during the examination
                } else {
                    let share = n.share(host, p.ped);
                    n.heal(host, p.ped);
                    self.found = if share < BAD { "bad" } else if share < 0.98 { "light" } else { "fine" };
                    // healing alone does not end the wounded pose
                    if p.ped != self.player && (n.down(host, p.ped) || share < BAD && !n.in_car(host, p.ped)) {
                        self.revival = Revival::default();
                        self.go(Step::Up);
                    } else {
                        self.finish(host, self.found);
                    }
                }
            }
            Step::Up => {
                let Some(p) = self.now else { return false };
                if let Some(up) = n.help_up(host, &mut self.revival, p.ped, dt) {
                    n.log_state(host, p.ped, self.medic, if up { "helped up" } else { "stays down" });
                    self.finish(host, if up { self.found } else { "down" });
                }
            }
            Step::Revive => {
                let Some(p) = self.now else { return false };
                if let Some(alive) = n.revive(host, &mut self.revival, p.ped, dt) {
                    self.finish(host, if alive { "revived" } else { "dead" });
                }
            }
            Step::Back => {
                let car = self.car;
                if self.walk(host, n, car, 5.0, dt) || self.t > WALK_S {
                    let m = self.medic;
                    let one = u64::from(1.0f32.to_bits());
                    run(host, n.enter, &[m[0], m[1], car[0], car[1], 10000, -1i32 as u32 as u64, one, 1]);
                    self.go(Step::Board);
                }
            }
            Step::Board => {
                let (m, car) = (self.medic, self.car);
                // the native also names a car the ped is still getting into: give the door some time
                let inside = self.t > 4.0 && run(host, n.vehicle, &[m[0], m[1], 0])[..2] == car;
                if !inside && self.t > 10.0 {
                    run(host, n.put_in, &[m[0], m[1], car[0], car[1], -1i32 as u32 as u64]);
                }
                if inside || self.t > 10.0 {
                    report(host, None, "done");
                    return true;
                }
            }
        }
        false
    }
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    wanted: Option<Start>,
    job: Option<Job>,
    test: Option<(Entity, Revival)>,
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "medic"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.medic.start", "lp.rs.medic.stop", "lp.rs.medic.revive"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            coords: resolve(host, "ENTITY::GET_ENTITY_COORDS")?,
            dead: resolve(host, "PED::IS_PED_DEAD_OR_DYING")?,
            health: resolve(host, "ENTITY::GET_ENTITY_HEALTH")?,
            max_health: resolve(host, "ENTITY::GET_ENTITY_MAX_HEALTH")?,
            set_health: resolve(host, "ENTITY::SET_ENTITY_HEALTH")?,
            warp_out: resolve(host, "PED::_WARP_PED_OUT_OF_VEHICLE")?,
            go_to: resolve(host, "TASK::TASK_GO_TO_ENTITY")?,
            clear: resolve(host, "TASK::CLEAR_PED_TASKS")?,
            enter: resolve(host, "TASK::TASK_ENTER_VEHICLE")?,
            put_in: resolve(host, "PED::SET_PED_INTO_VEHICLE")?,
            vehicle: resolve(host, "PED::GET_VEHICLE_PED_IS_USING")?,
            scenario: resolve(host, "TASK::TASK_START_SCENARIO_IN_PLACE_HASH")?,
            clear_now: resolve(host, "TASK::CLEAR_PED_TASKS_IMMEDIATELY")?,
            ragdoll: resolve(host, "PED::IS_PED_RAGDOLL")?,
            writhe: resolve(host, "TASK::IS_PED_IN_WRITHE").ok(),
            blocking: resolve(host, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS")?,
            incapacitated: resolve(host, "PED::_IS_INCAPACITATED").ok(),
            dying: resolve(host, "PED::_IS_PED_DYING").ok(),
            resurrect: resolve(host, "PED::RESURRECT_PED").ok(),
            revive_injured: resolve(host, "PED::REVIVE_INJURED_PED").ok(),
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        match name {
            "lp.rs.medic.stop" => (self.wanted, self.job) = (None, None),
            "lp.rs.medic.revive" => self.test = handle(text).map(|ped| (ped, Revival::default())),
            _ => match parse(text) {
                Some(start) => self.wanted = Some(start),
                None => log(host, "leonida_rs: bad medic request ignored"),
            },
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        let Some(n) = &self.natives else { return };
        if let Some(Start { medic, car, player, patients }) = self.wanted.take() {
            run(host, n.warp_out, &medic);
            self.job = Some(Job {
                medic, car, player, left: patients, now: None, was_dead: false, found: "fine",
                step: Step::Next, t: 0.0, order_t: 0.0, revival: Revival::default(),
            });
        }
        if self.job.as_mut().is_some_and(|job| job.tick(host, n, dt)) {
            self.job = None;
        }
        if let Some((ped, r)) = &mut self.test {
            let ped = *ped;
            let result = if n.exists(host, ped) { n.revive(host, r, ped, dt) } else { Some(false) };
            if let Some(alive) = result {
                report(host, Some(ped), if alive { "revived" } else { "dead" });
                self.test = None;
            }
        }
    }
}
