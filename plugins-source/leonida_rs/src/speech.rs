//! People say something with the voice the game gave them. When and how they feel is up to V.speak in
//! lib/leonida_dispatch/rue/life.luau.
//!
//! lp.rs.speech "<ped> <NAME OF THE LINE>", e.g. GENERIC_CURSE_HIGH (names: Library, conversation_lines.code).
//! AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE (user-approved 2026-12-25) takes the ped and a pointer to 0x50 bytes. Read from
//! the game's code (0x4BF3050 -> 0x4C0D280 -> 0x2AAA9E0): +0x08 a text object or null, +0x10 the name's hash, used first,
//! +0x14 the voice (0 = their own); the rest are options, 0 = none. It answers whether something is said.
use crate::common::*;
use crate::ffi::Host;

const QUEUE: usize = 8;
/// So many refusals in a row without one spoken line: the names or the layout are wrong, off for the session.
const REFUSED_MOST: u32 = 24;

#[repr(align(16))]
struct Params([u32; 20]);

/// Jenkins one-at-a-time, as the game hashes names.
fn joaat(bytes: impl Iterator<Item = u8>) -> u32 {
    let mut h = 0u32;
    for b in bytes {
        h = h.wrapping_add(u32::from(b)).wrapping_mul(0x401);
        h ^= h >> 6;
    }
    h = h.wrapping_mul(9);
    (h ^ h >> 11).wrapping_mul(0x8001)
}

#[derive(Clone, Copy)]
struct Natives {
    exists: u64,
    dead: u64,
    say: u64,
}

pub fn parse(text: &str) -> Option<(Entity, String)> {
    let (ped, name) = text.split_once(' ')?;
    let ok = !name.is_empty() && name.bytes().all(|b| b.is_ascii_uppercase() || b.is_ascii_digit() || b == b'_');
    Some((handle(ped)?, ok.then(|| name.to_string())?))
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    queue: Vec<(Entity, String)>,
    refused: u32,
    spoken: bool,
    off: bool,
    /// Lines already in the log.
    told: std::collections::HashSet<(String, bool)>,
}

impl State {
    fn say(&mut self, host: &Host, n: &Natives, ped: Entity, name: &str) {
        let yes = |hash, args: &[u64]| invoke(host, hash, args).is_some_and(|r| r[0] & 0xFF != 0);
        if !yes(n.exists, &ped) || yes(n.dead, &[ped[0], ped[1], 1]) {
            return;
        }
        if self.told.is_empty() {
            log(host, "leonida_rs: speech: first call"); // before it: a crash would show who did it
        }
        // the game hashes some kinds of names in small letters, some as they are: whichever answers
        let mut said = false;
        for hash in [joaat(name.bytes().map(|b| b.to_ascii_lowercase())), joaat(name.bytes())] {
            let mut p = Params([0; 20]);
            p.0[4] = hash;
            match invoke(host, n.say, &[ped[0], ped[1], (&raw mut p) as u64]) {
                Some(r) => said = r[0] & 0xFF != 0,
                None => self.off = true,
            }
            if said || self.off {
                break;
            }
        }
        self.spoken |= said;
        self.refused = if said { 0 } else { self.refused + 1 };
        if self.told.insert((name.to_string(), said)) {
            log(host, &format!("leonida_rs: speech: {name} {}", if said { "spoken" } else { "refused" }));
        }
        if self.off || !self.spoken && self.refused >= REFUSED_MOST {
            self.off = true;
            log(host, "leonida_rs: speech: off for this session");
        }
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "speech"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.speech"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            dead: resolve(host, "PED::IS_PED_DEAD_OR_DYING")?,
            say: resolve(host, "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE")?,
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, _name: &str, text: &str) {
        match parse(text) {
            Some(line) if !self.off && self.queue.len() < QUEUE => self.queue.push(line),
            Some(_) => {}
            None => log(host, "leonida_rs: bad speech request ignored"),
        }
    }

    fn tick(&mut self, host: &Host, _dt: f64) {
        let Some(n) = self.natives else { return };
        for (ped, name) in std::mem::take(&mut self.queue) {
            if !self.off {
                self.say(host, &n, ped, &name);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn hashes_like_the_game() {
        // a well-known value
        assert_eq!(super::joaat("adder".bytes()), 0xB779_A091);
    }
}
