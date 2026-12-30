//! A spike strip on the road: watches the fleeing car and bursts its tyres where it drives over the strip.
//! Where the strip lies, its object and the radio are up to lib/leonida_dispatch/rue/spikes.luau.
//!
//! lp.rs.spikes.lay "<car> <x> <y> <z> <road heading in degrees>", lp.rs.spikes.clear; answered once with
//! lp.rs.spikes.over "hit <burst tyres>" | "missed".
//! SET_VEHICLE_TYRE_BURST (user-approved 2026-12-25) takes car, wheel, on the rim, damage: read from the game's code
//! (0x4A94C70), which ignores a wheel the car does not have. The wheel numbers are those of the older games.
use crate::common::*;
use crate::ffi::Host;

const HALF_WIDTH_M: f32 = 5.0;
const HEIGHT_M: f32 = 3.0;
/// A car that moved further in one tick was put somewhere else.
const JUMP_M: f32 = 30.0;
const GONE_M: f32 = 450.0;
const WAIT_S: f64 = 45.0;
const REAR_S: f64 = 0.15;
const DAMAGE: f32 = 1000.0;
const FRONT: [u64; 2] = [0, 1];
const REAR: [u64; 4] = [2, 3, 4, 5];

#[derive(Clone, Copy)]
struct Natives {
    exists: u64,
    coords: u64,
    burst: u64,
    is_burst: u64,
}

pub struct Strip {
    car: Entity,
    at: [f32; 3],
    /// Along the road.
    dir: [f32; 2],
    /// Metres before (-) or behind (+) the strip at the last look.
    along: Option<(f32, f32)>,
    t: f64,
    /// The front wheels are over it: time until the rear ones are.
    rear_in: Option<f64>,
}

pub fn parse(text: &str) -> Option<Strip> {
    let mut it = text.split_ascii_whitespace();
    let car = handle(it.next()?)?;
    let mut num = || it.next()?.parse::<f32>().ok().filter(|v| v.is_finite());
    let at = [num()?, num()?, num()?];
    let (sin, cos) = num()?.to_radians().sin_cos();
    Some(Strip { car, at, dir: [-sin, cos], along: None, t: 0.0, rear_in: None })
}

enum Look {
    Waiting,
    Over,
    Missed,
}

impl Strip {
    fn look(&mut self, pos: [f32; 3]) -> Look {
        let (dx, dy) = (pos[0] - self.at[0], pos[1] - self.at[1]);
        let now = (dx * self.dir[0] + dy * self.dir[1], dx * self.dir[1] - dy * self.dir[0]);
        let before = self.along.replace(now);
        if dx.hypot(dy) > GONE_M {
            return Look::Missed;
        }
        let Some(old) = before else { return Look::Waiting };
        if (old.0 < 0.0) == (now.0 < 0.0) || (now.0 - old.0).abs() > JUMP_M {
            return Look::Waiting;
        }
        let side = old.1 + (now.1 - old.1) * old.0 / (old.0 - now.0);
        if side.abs() <= HALF_WIDTH_M && (pos[2] - self.at[2]).abs() <= HEIGHT_M { Look::Over } else { Look::Missed }
    }
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    strip: Option<Strip>,
}

fn burst(host: &Host, n: &Natives, car: Entity, wheels: &[u64]) {
    for &wheel in wheels {
        invoke(host, n.burst, &[car[0], car[1], wheel, 0, u64::from(DAMAGE.to_bits())]);
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "spikes"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.spikes.lay", "lp.rs.spikes.clear"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            coords: resolve(host, "ENTITY::GET_ENTITY_COORDS")?,
            burst: resolve(host, "VEHICLE::SET_VEHICLE_TYRE_BURST")?,
            is_burst: resolve(host, "VEHICLE::IS_VEHICLE_TYRE_BURST")?,
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        self.strip = if name == "lp.rs.spikes.lay" { parse(text) } else { None };
        if name == "lp.rs.spikes.lay" && self.strip.is_none() {
            log(host, "leonida_rs: bad spikes request ignored");
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        let (Some(n), Some(s)) = (self.natives, self.strip.as_mut()) else { return };
        s.t += dt;
        let car = s.car;
        let pos = invoke(host, n.exists, &car)
            .filter(|r| r[0] & 0xFF != 0)
            .and_then(|_| invoke(host, n.coords, &[car[0], car[1], 1]))
            .map(|r| [r[0] as u32, (r[0] >> 32) as u32, r[1] as u32].map(f32::from_bits));
        let mut over = None;
        if let (Some(_), Some(left)) = (pos, s.rear_in) {
            s.rear_in = Some(left - dt);
            if left <= dt {
                burst(host, &n, car, &REAR);
                let flat = FRONT.iter().chain(&REAR)
                    .filter(|&&w| invoke(host, n.is_burst, &[car[0], car[1], w, 0]).is_some_and(|r| r[0] & 0xFF != 0));
                over = Some(format!("hit {}", flat.count()));
            }
        } else if let Some(pos) = pos.filter(|_| s.t <= WAIT_S) {
            match s.look(pos) {
                Look::Waiting => {}
                Look::Missed => over = Some("missed".to_string()),
                Look::Over => {
                    // in the log before the call: a crash would show who did it
                    log(host, "leonida_rs: spikes: the car is on the strip");
                    burst(host, &n, car, &FRONT);
                    s.rear_in = Some(REAR_S);
                }
            }
        } else {
            over = Some("missed".to_string());
        }
        if let Some(how) = over {
            self.strip = None;
            log(host, &format!("leonida_rs: spikes: {how}"));
            send(host, "lp.rs.spikes.over", &format!("\"{how}\""));
        }
    }
}
