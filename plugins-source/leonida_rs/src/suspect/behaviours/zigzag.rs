//! Changes direction on the run.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "zigzag"
    }

    fn urge(&self, _who: &Person, now: &Senses) -> f64 {
        if now.place != Place::Foot || now.metres > 30.0 || now.tired {
            return 0.0;
        }
        5.0
    }
}
