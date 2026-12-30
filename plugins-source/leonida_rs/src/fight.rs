//! A shoot-out between sides: who shoots at whom, and a new target when one is down. Side 0 is the police, the player
//! belongs to it. Spawning, weapons, texts and the end are up to lib/leonida_dispatch/rue/stage.luau.
//!
//! lp.rs.fight.start "<player>" (forgets the last fight), lp.rs.fight.join "<ped> <side> <player|any>" once the ped has
//! its weapon ("player" = goes for the player as long as they live), lp.rs.fight.stop.
//! With a "+" after the last word the ped has nerves: when their side is losing they may be done with it, reported once
//! with lp.rs.fight.over "<ped> <hands|run>"; from then on they are nobody's target and no fighter.
use crate::common::*;
use crate::ffi::Host;

const LOOK_S: f64 = 0.5;
/// Up to this many times per minute somebody whose friends are all down has enough (none down = never).
const NERVES_PER_MIN: f64 = 8.0;
/// Out of combat for this long with a living target: ordered again.
const IDLE_S: f64 = 4.0;
/// Still not fighting then and farther away than this: they run up to the target first (no line of fire between houses).
const CLOSE_M: f32 = 20.0;

struct Natives {
    exists: u64,
    dead: u64,
    coords: u64,
    in_combat: u64,
    combat: u64,
    go_to: u64,
}

struct Fighter {
    ped: Entity,
    side: u8,
    on_player: bool,
    nerves: bool,
    target: Option<Entity>,
    idle: f64,
    closing: bool,
}

fn parse(text: &str) -> Option<Fighter> {
    let mut it = text.split_ascii_whitespace();
    let (ped, side) = (handle(it.next()?)?, it.next()?.parse().ok()?);
    let how = it.next()?;
    let on_player = match how.trim_end_matches('+') {
        "player" => true,
        "any" => false,
        _ => return None,
    };
    Some(Fighter { ped, side, on_player, nerves: how.ends_with('+'), target: None, idle: 0.0, closing: false })
}

impl Natives {
    fn yes(&self, host: &Host, hash: u64, args: &[u64]) -> bool {
        invoke(host, hash, args).is_some_and(|r| r[0] & 0xFF != 0)
    }

    fn alive(&self, host: &Host, e: Entity) -> bool {
        self.yes(host, self.exists, &e) && !self.yes(host, self.dead, &[e[0], e[1], 1])
    }

    fn pos(&self, host: &Host, e: Entity) -> Option<[f32; 3]> {
        invoke(host, self.coords, &[e[0], e[1], 1])
            .map(|r| [r[0] as u32, (r[0] >> 32) as u32, r[1] as u32].map(f32::from_bits))
    }
}

/// The nearest enemy; the player for the other sides when nobody else is left, or when they go for the player.
fn target_of(f: &Fighter, at: [f32; 3], others: &[(Entity, u8, [f32; 3])], player: Option<Entity>) -> Option<Entity> {
    let player = player.filter(|_| f.side != 0);
    if f.on_player && player.is_some() {
        return player;
    }
    let d = |p: &[f32; 3]| (0..3).map(|i| (p[i] - at[i]).powi(2)).sum::<f32>();
    others.iter().filter(|o| o.1 != f.side).min_by(|a, b| d(&a.2).total_cmp(&d(&b.2))).map(|o| o.0).or(player)
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    player: Option<Entity>,
    fighters: Vec<Fighter>,
    /// How many ever joined, per side.
    joined: std::collections::HashMap<u8, usize>,
    seed: u64,
    t: f64,
}

impl State {
    /// 0..1
    fn roll(&mut self) -> f64 {
        self.seed = self.seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (self.seed >> 33) as f64 / (1u64 << 31) as f64
    }

    /// Those who have had enough leave the fight.
    fn nerves(&mut self, host: &Host, step: f64) {
        for i in (0..self.fighters.len()).rev() {
            let (side, ped) = (self.fighters[i].side, self.fighters[i].ped);
            if !self.fighters[i].nerves {
                continue;
            }
            let all = self.joined.get(&side).copied().unwrap_or(1).max(1);
            let lost = all.saturating_sub(self.fighters.iter().filter(|f| f.side == side).count()) as f64 / all as f64;
            if self.roll() < 1.0 - (-NERVES_PER_MIN * lost * step / 60.0).exp() {
                let how = if self.roll() < 0.65 { "hands" } else { "run" };
                self.fighters.remove(i);
                send(host, "lp.rs.fight.over", &format!("\"{} {how}\"", hex(ped)));
            }
        }
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "fight"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.fight.start", "lp.rs.fight.join", "lp.rs.fight.stop"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            dead: resolve(host, "PED::IS_PED_DEAD_OR_DYING")?,
            coords: resolve(host, "ENTITY::GET_ENTITY_COORDS")?,
            in_combat: resolve(host, "PED::IS_PED_IN_COMBAT")?,
            combat: resolve(host, "TASK::TASK_COMBAT_PED")?,
            go_to: resolve(host, "TASK::TASK_GO_TO_ENTITY")?,
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        match name {
            "lp.rs.fight.join" => match parse(text) {
                Some(f) if self.player.is_some() => {
                    if !self.fighters.iter().any(|o| o.ped == f.ped) {
                        *self.joined.entry(f.side).or_default() += 1;
                    }
                    self.fighters.retain(|o| o.ped != f.ped);
                    self.seed = self.seed.wrapping_add(f.ped[0] ^ f.ped[1]);
                    self.fighters.push(f);
                }
                _ => log(host, "leonida_rs: bad fight request ignored"),
            },
            _ => {
                self.fighters.clear();
                self.joined.clear();
                self.player = if name == "lp.rs.fight.start" { handle(text) } else { None };
            }
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        let Some(n) = &self.natives else { return };
        self.t += dt;
        if self.fighters.is_empty() || self.t < LOOK_S {
            return;
        }
        let step = std::mem::take(&mut self.t);
        self.fighters.retain(|f| n.alive(host, f.ped));
        self.nerves(host, step);
        let Some(n) = &self.natives else { return };
        let player = self.player.filter(|&p| n.alive(host, p));
        let spots: Vec<_> = self.fighters.iter().filter_map(|f| Some((f.ped, f.side, n.pos(host, f.ped)?))).collect();
        for f in &mut self.fighters {
            let Some(at) = spots.iter().find(|s| s.0 == f.ped).map(|s| s.2) else { continue };
            // stays with a living target: the nearest one changes all the time
            let keep = f.target.filter(|t| Some(*t) == player || spots.iter().any(|s| s.0 == *t));
            let Some(target) = keep.or_else(|| target_of(f, at, &spots, player)) else {
                f.target = None;
                continue;
            };
            let busy = f.target == Some(target)
                && n.yes(host, n.in_combat, &[f.ped[0], f.ped[1], target[0], target[1]]);
            f.idle = if busy { 0.0 } else { f.idle + step };
            if f.target == Some(target) && f.idle < IDLE_S {
                continue;
            }
            let far = n.pos(host, target).map_or(0.0, |p| (0..3).map(|i| (p[i] - at[i]).powi(2)).sum::<f32>().sqrt());
            let stalled = f.target == Some(target);
            // in turns: closer, then the fight again
            f.closing = stalled && !f.closing && far > CLOSE_M;
            log(host, &format!("leonida_rs: fight: {} side {}, {far:.0} m to the target: {}", &hex(f.ped)[..8], f.side,
                if f.closing { "not fighting, runs closer" } else if stalled { "not fighting, ordered again" } else { "attacks" }));
            (f.target, f.idle) = (Some(target), 0.0);
            if f.closing {
                let (near, run) = (u64::from(15f32.to_bits()), u64::from(2f32.to_bits()));
                invoke(host, n.go_to, &[f.ped[0], f.ped[1], target[0], target[1], 8000, near, run]);
            } else {
                invoke(host, n.combat, &[f.ped[0], f.ped[1], target[0], target[1], 0, 16, 6000, 0]);
            }
        }
    }
}
