//! Has enough: stops, drops the fight, lets themselves be arrested. For now.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "give_up"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        let soft = 1.0 - who.nerve;
        match now.place {
            Place::Calm | Place::Hands => 0.0,
            Place::Drive => (if now.shots { 1.5 } else { 0.3 }) * soft + 0.15 * now.units,
            Place::Foot => (if now.shots { 3.0 } else { 0.8 }) * soft + 0.5 * now.units + if now.gun && now.metres < 20.0 { 1.0 } else { 0.0 }
                + if now.tired { 3.0 * soft } else { 0.0 },
            Place::Fight => 0.2 * soft + 8.0 * now.hurt * soft + 0.4 * now.units * soft,
        }
    }
}
