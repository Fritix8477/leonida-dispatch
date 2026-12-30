//! Attacks with bare hands.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "fists"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        match now.place {
            _ if who.armed => 0.0,
            Place::Calm => (if now.in_car { 0.6 } else { 1.4 }) * who.temper,
            Place::Foot if now.metres < 7.0 => 2.0 * who.temper,
            _ => 0.0,
        }
    }
}
