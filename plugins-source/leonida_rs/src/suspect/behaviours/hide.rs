//! Ducks away on the run once the officer has fallen behind.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "hide"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        if now.place != Place::Foot || now.metres < 35.0 || now.shots {
            return 0.0;
        }
        6.0 * (1.2 - who.temper)
    }
}
