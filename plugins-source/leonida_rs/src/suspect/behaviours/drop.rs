//! Throws away on the run what they would rather not be caught with.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "drop"
    }

    fn urge(&self, _who: &Person, now: &Senses) -> f64 {
        if now.place != Place::Foot || !now.loot || now.metres > 60.0 {
            return 0.0;
        }
        4.0
    }
}
