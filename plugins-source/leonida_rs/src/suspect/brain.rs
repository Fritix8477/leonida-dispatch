//! The foundation. A person never has a plan: at every moment each behaviour that is possible right now has a chance, and
//! who they are and what they notice moves it. So nobody, not even they, knows what comes next.
use super::behaviours::ALL;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Place {
    /// Stopped, talking, or has given up.
    Calm,
    /// Hands up, not cuffed yet.
    Hands,
    /// Fleeing in the car.
    Drive,
    /// Running.
    Foot,
    Fight,
}

pub struct Person {
    pub guilty: bool,
    pub armed: bool,
    /// 0 = gives in at once, 1 = never.
    pub nerve: f64,
    /// 0 = gentle, 1 = violent.
    pub temper: f64,
    /// 0 = cooperates to the end; about 1 = can snap at any moment.
    pub wild: f64,
}

pub struct Senses {
    pub place: Place,
    pub in_car: bool,
    pub car_ok: bool,
    pub officer_walks: bool,
    pub gun: bool,
    pub searched: bool,
    pub shots: bool,
    /// Fleeing in the car, but it is boxed in.
    pub stuck: bool,
    /// Out of breath.
    pub tired: bool,
    /// An empty car close by.
    pub car_near: bool,
    /// Carries something they would rather not be caught with.
    pub loot: bool,
    pub metres: f64,
    /// Other officers next to them.
    pub units: f64,
    pub hurt: f64,
}

/// One thing a suspect can do. A new one is a new file and a line in behaviours/mod.rs.
pub trait Behaviour: Sync {
    fn name(&self) -> &'static str;
    /// How often per minute somebody like this would do it in this situation. 0 = not possible.
    fn urge(&self, who: &Person, now: &Senses) -> f64;
}

/// Something new at the earliest after this long in the same situation.
const SETTLE_S: f64 = 2.0;
/// The officer was at the window.
const MET_M: f64 = 5.0;

/// What somebody who will not cooperate plays at first.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Trick {
    None,
    /// Friendly to your face, waits until you turn away or search.
    Friendly,
    /// Stops, lets you get out of your car, then drives off.
    StopAndGo,
}

/// Done on the run without ending it: the situation stays the same.
const MOVES: [&str; 3] = ["zigzag", "drop", "steal_car"];
/// Between the sign of what is coming and the act itself: 1.5 to 3.5 s.
const SIGN_S: f64 = 1.5;

pub struct Mind {
    pub person: Person,
    seed: u64,
    first: Option<&'static str>,
    banned: Vec<&'static str>,
    place: Place,
    since: f64,
    met: bool,
    trick: Trick,
    /// Made up their mind, the sign was given: what, in how many seconds, officers around at that moment.
    coming: Option<(&'static str, f64, f64)>,
    talks: u32,
}

impl Mind {
    pub fn new(facts: &str, wish: &str, seed: u64) -> Self {
        let has = |c| facts.contains(c);
        let mut mind = Mind {
            person: Person { guilty: has('g') || has('a'), armed: has('a') || has('k'), nerve: 0.0, temper: 0.0, wild: 0.0 },
            seed: seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1,
            first: ALL.iter().map(|b| b.name()).find(|n| *n == wish),
            banned: Vec::new(),
            place: Place::Calm,
            since: 0.0,
            met: false,
            trick: Trick::None,
            coming: None,
            talks: 0,
        };
        // the officer's name on the street: respected = gives up sooner, laughed at = later
        mind.person.nerve = mind.roll() * if has('f') { 0.7 } else { 1.0 };
        if has('l') {
            mind.person.nerve = mind.person.nerve.sqrt();
        }
        mind.person.temper = mind.roll();
        let share = if mind.person.armed { 0.65 } else if mind.person.guilty { 0.5 } else { 0.05 };
        let (snaps, how) = (mind.roll() < share, 0.6 + 0.8 * mind.roll());
        let sure = mind.first.is_some() || has('r') || has('k');
        mind.person.wild = if wish == "calm" || !(snaps || sure) { 0.0 } else if sure { how.max(1.0) } else { how };
        if mind.person.wild > 0.0 && !sure {
            mind.trick = match mind.roll() {
                x if x < 0.35 => Trick::Friendly,
                x if x < 0.55 => Trick::StopAndGo,
                _ => Trick::None,
            };
        }
        if has('k') {
            mind.person.temper = 1.0;
            mind.first = Some("shoot_out");
        } else if has('r') && mind.first.is_none() {
            mind.first = Some("floor");
        }
        mind
    }

    /// 0..1, xorshift64*
    fn roll(&mut self) -> f64 {
        self.seed ^= self.seed >> 12;
        self.seed ^= self.seed << 25;
        self.seed ^= self.seed >> 27;
        (self.seed.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 11) as f64 / (1u64 << 53) as f64
    }

    pub fn failed(&mut self, what: &str) {
        if let Some(b) = ALL.iter().find(|b| b.name() == what) {
            self.banned.push(b.name());
            self.first = None;
        }
    }

    /// How tense the moment is, for somebody who still cooperates.
    fn tension(&self, now: &Senses) -> f64 {
        if !matches!(now.place, Place::Calm | Place::Hands) {
            return 1.0; // they are at it already: the behaviours look at the situation themselves
        }
        if self.trick == Trick::StopAndGo && !self.met && now.place == Place::Calm {
            let out = now.in_car && now.car_ok && now.officer_walks && now.metres < 20.0;
            return if out { 3.0 * self.person.wild } else { 0.0 };
        }
        let near = if self.met { 1.0 } else if now.metres < 12.0 && now.officer_walks { 0.5 } else { 0.0 };
        // the officer turns away: a good moment
        let away = if self.met && (now.metres > 8.0 || !now.officer_walks) { 2.0 } else { 1.0 };
        let search = if now.searched && self.person.guilty { 3.0 } else { 1.0 };
        let shots = if now.shots { 1.5 } else { 1.0 };
        // plays along until there is a chance
        let act = match self.trick {
            Trick::Friendly if away > 1.0 || search > 1.0 => 2.0,
            Trick::Friendly => 0.25,
            _ => 1.0,
        };
        act * near * away * search * shots * self.person.wild / (1.0 + 0.4 * now.units)
    }

    /// The officer calms them down or warns them; skill 0..3. What it did: "calmer", "angrier", "same".
    pub fn talk(&mut self, warn: bool, skill: f64) -> &'static str {
        self.talks += 1;
        let worn = 1.0 / f64::from(self.talks); // the same words wear out
        if warn && self.person.nerve > 0.6 {
            self.person.wild *= 1.0 + 0.5 * worn;
            return "angrier";
        }
        let chance = if warn { 0.8 } else { 0.4 + 0.3 * (1.0 - self.person.temper) + 0.1 * skill };
        if self.roll() >= chance * worn.sqrt() {
            return "same";
        }
        self.person.wild *= 0.5;
        self.coming = None;
        "calmer"
    }

    /// Now and then something to do, with the reason for the log.
    pub fn think(&mut self, dt: f64, now: &Senses) -> Option<(&'static str, String)> {
        if now.place != self.place {
            (self.place, self.since, self.coming) = (now.place, 0.0, None);
        }
        self.since += dt;
        self.met |= now.officer_walks && now.metres <= MET_M;
        if let Some((what, left, units)) = self.coming {
            // the officer saw it coming: help is there now, some think better of it
            if now.units > units && self.roll() < 0.5 {
                self.person.wild *= 0.5;
                self.coming = None;
                return None;
            }
            self.coming = Some((what, left - dt, units));
            if left > dt {
                return None;
            }
            self.coming = None;
            let still = ALL.iter().any(|b| b.name() == what && (b.urge(&self.person, now) > 0.0 || self.first == Some(what)));
            return still.then(|| self.act(what, "after the sign".to_owned()));
        }
        if self.since < SETTLE_S {
            return None;
        }
        let tension = self.tension(now);
        let mut urges: Vec<(&'static str, f64)> = ALL.iter().filter(|b| !self.banned.contains(&b.name()))
            .map(|b| (b.name(), b.urge(&self.person, now) * tension)).filter(|u| u.1 > 0.0).collect();
        // a test call, or somebody who made up their mind: this comes first, as often as anything would
        if let Some(first) = self.first.filter(|f| now.place == Place::Calm && !self.banned.contains(f)) {
            urges = if tension > 0.0 { vec![(first, 5.0 * tension)] } else { Vec::new() };
        }
        let sum: f64 = urges.iter().map(|u| u.1).sum();
        if self.roll() >= 1.0 - (-sum * dt / 60.0).exp() {
            return None;
        }
        let mut left = self.roll() * sum;
        let what = urges.iter().find(|u| {
            left -= u.1;
            left < 0.0
        })?.0;
        let why = urges.iter().map(|u| format!("{} {:.1}", u.0, u.1)).collect::<Vec<_>>().join(", ");
        // fair play: whoever snaps out of the calm shows it first
        if matches!(now.place, Place::Calm | Place::Hands) {
            self.coming = Some((what, SIGN_S + 2.0 * self.roll(), now.units));
            return Some((match what {
                "floor" | "shoot_go" => "sign_car",
                "run" => "sign_run",
                _ => "sign_fight",
            }, why));
        }
        Some(self.act(what, why))
    }

    fn act(&mut self, what: &'static str, why: String) -> (&'static str, String) {
        if MOVES.contains(&what) {
            return (what, why);
        }
        self.first = None;
        self.since = 0.0;
        self.trick = Trick::None;
        match what {
            "give_up" => self.person.wild *= 0.5, // may still change their mind
            "shoot_go" | "shoot_out" => self.person.armed = true,
            _ => {}
        }
        (what, why)
    }
}
