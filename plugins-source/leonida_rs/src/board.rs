//! The board of open calls: when a new one comes in and what becomes of the ones nobody has taken yet. Other units take
//! them, they get worse, a unit needs help. Only numbers: places, texts, markers and people are up to
//! lib/leonida_dispatch/rue/board.luau.
//!
//! lp.rs.board "on" | "off" (forgets everything) | "now" | "add <n> <prio> <worse prio, 0 = cannot>" | "take <n>" (the officer
//! is on the way: it can no longer vanish) | "back <n>" | "drop <n>"
//! -> lp.rs.board.want (a place is free: answer with "add") and lp.rs.board.news "<n> <what>", what =
//!    worse | unit (one is on the way) | scene (it is there) | help (it needs help) | clear | gone | lost
use crate::common::*;
use crate::ffi::Host;

const MAX_CALLS: usize = 4;
/// A call that is given back stays at least this long.
const BACK_S: f64 = 40.0;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Stage {
    Open,
    Unit,
    Scene,
    Help,
}

struct Call {
    n: u32,
    prio: u8,
    worse: u8,
    taken: bool,
    stage: Stage,
    left: f64,
}

#[derive(Default)]
pub struct State {
    on: bool,
    calls: Vec<Call>,
    next: f64,
    seed: u64,
}

impl State {
    /// 0..1
    fn roll(&mut self) -> f64 {
        self.seed = self.seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (self.seed >> 33) as f64 / (1u64 << 31) as f64
    }

    fn between(&mut self, min: f64, max: f64) -> f64 {
        min + self.roll() * (max - min)
    }

    /// How long a call waits for a unit: the urgent ones not long.
    fn wait(&mut self, prio: u8) -> f64 {
        match prio {
            3 => self.between(50.0, 100.0),
            2 => self.between(80.0, 160.0),
            _ => self.between(120.0, 240.0),
        }
    }

    fn command(&mut self, text: &str) -> Option<()> {
        let mut it = text.split_ascii_whitespace();
        let verb = it.next()?;
        match verb {
            "on" => {
                self.on = true;
                self.next = self.between(12.0, 20.0);
                return Some(());
            }
            "off" => {
                self.on = false;
                self.calls.clear();
                return Some(());
            }
            "now" => {
                self.next = 0.0;
                return Some(());
            }
            _ => {}
        }
        let n = it.next()?.parse().ok()?;
        match verb {
            "add" => {
                let (prio, worse) = (it.next()?.parse().ok()?, it.next()?.parse().ok()?);
                let left = self.wait(prio);
                self.calls.retain(|c| c.n != n);
                self.calls.push(Call { n, prio, worse, taken: false, stage: Stage::Open, left });
            }
            "take" => self.calls.iter_mut().for_each(|c| c.taken = c.n == n),
            "back" => {
                for c in self.calls.iter_mut().filter(|c| c.n == n) {
                    (c.taken, c.left) = (false, c.left.max(BACK_S));
                }
            }
            "drop" => self.calls.retain(|c| c.n != n),
            _ => return None,
        }
        Some(())
    }

    /// The time of call `i` is up: what happens. None = nothing to tell.
    fn turn(&mut self, i: usize) -> Option<&'static str> {
        let Call { prio, worse, taken, stage, .. } = self.calls[i];
        let r = self.roll();
        let (stage, left, news) = match stage {
            Stage::Open if taken && r < 0.5 => (stage, self.between(20.0, 40.0), None),
            Stage::Open if !taken && worse > prio && r < 0.35 => {
                self.calls[i].prio = worse;
                (stage, self.wait(worse), Some("worse"))
            }
            // nobody lets an urgent one go
            Stage::Open if !taken && prio < 3 && r > 0.85 => (stage, 0.0, Some("gone")),
            Stage::Open => (Stage::Unit, self.between(30.0, 70.0), Some("unit")),
            Stage::Unit => (Stage::Scene, self.between(60.0, 140.0), Some("scene")),
            // they hold out until the officer is there
            Stage::Scene | Stage::Help if taken => (stage, BACK_S, None),
            Stage::Scene if r < 0.15 * f64::from(prio) => (Stage::Help, self.between(70.0, 120.0), Some("help")),
            Stage::Scene => (stage, 0.0, Some("clear")),
            Stage::Help => (stage, 0.0, Some("lost")),
        };
        (self.calls[i].stage, self.calls[i].left) = (stage, left);
        news
    }

    /// The events of this step: (event, text).
    fn step(&mut self, dt: f64) -> Vec<(&'static str, String)> {
        let mut out = Vec::new();
        if !self.on {
            return out;
        }
        for i in (0..self.calls.len()).rev() {
            self.calls[i].left -= dt;
            if self.calls[i].left > 0.0 {
                continue;
            }
            let n = self.calls[i].n;
            if let Some(what) = self.turn(i) {
                out.push(("lp.rs.board.news", format!("\"{n} {what}\"")));
                if matches!(what, "gone" | "clear" | "lost") {
                    self.calls.remove(i);
                }
            }
        }
        self.next -= dt;
        if self.next <= 0.0 && self.calls.len() < MAX_CALLS {
            self.next = self.between(35.0, 80.0);
            out.push(("lp.rs.board.want", "\"\"".into()));
        }
        out
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "board"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.board"]
    }

    fn resolve(&mut self, _host: &Host) -> Result<(), &'static str> {
        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH);
        self.seed = now.map_or(1, |d| d.as_nanos() as u64);
        Ok(())
    }

    fn event(&mut self, host: &Host, _name: &str, text: &str) {
        if self.command(text).is_none() {
            log(host, "leonida_rs: bad board request ignored");
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        for (name, text) in self.step(dt) {
            send(host, name, &text);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// All news of `secs` seconds; every "want" is answered when `fill`.
    fn run(b: &mut State, secs: u32, fill: bool) -> Vec<String> {
        let mut news = Vec::new();
        let mut n = 100;
        for _ in 0..secs {
            for (name, text) in b.step(1.0) {
                if name == "lp.rs.board.news" {
                    news.push(text.trim_matches('"').to_string());
                } else if fill {
                    n += 1;
                    b.command(&format!("add {n} {} 3", 1 + n % 3)).unwrap();
                }
                assert!(b.calls.len() <= MAX_CALLS);
            }
        }
        news
    }

    #[test]
    fn a_shift_has_everything() {
        let mut b = State { seed: 5, ..Default::default() };
        assert!(run(&mut b, 600, true).is_empty(), "off duty nothing happens");
        b.command("on").unwrap();
        let news = run(&mut b, 8 * 3600, true);
        for what in ["worse", "unit", "scene", "help", "clear", "gone", "lost"] {
            assert!(news.iter().any(|l| l.ends_with(what)), "never {what}");
        }
        b.command("off").unwrap();
        assert!(b.calls.is_empty());
    }

    #[test]
    fn a_taken_call_stays() {
        for seed in 0..50 {
            let mut b = State { seed, on: true, ..Default::default() };
            b.command("add 1 1 3").unwrap();
            b.command("add 2 2 0").unwrap();
            b.command("take 1").unwrap();
            let news = run(&mut b, 3600, false);
            assert!(b.calls.len() == 1 && b.calls[0].n == 1, "the other one is over: {news:?}");
            assert!(!news.iter().any(|l| ["1 worse", "1 gone", "1 clear", "1 help", "1 lost"].contains(&l.as_str())), "{news:?}");
            b.command("back 1").unwrap();
            assert!(!b.calls[0].taken && b.calls[0].left >= BACK_S);
            run(&mut b, 3600, false);
            assert!(b.calls.is_empty(), "given back it goes on without the officer");
        }
    }

    #[test]
    fn bad_input() {
        let mut b = State::default();
        for text in ["", "add", "add x 1 1", "add 1 2", "take", "jump 3"] {
            assert!(b.command(text).is_none(), "{text}");
        }
        assert!(b.calls.is_empty());
        b.command("drop 9").unwrap();
    }
}
