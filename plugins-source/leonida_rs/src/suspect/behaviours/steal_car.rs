//! Takes an empty car on the run.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "steal_car"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        if now.place != Place::Foot || !now.car_near || now.metres < 12.0 {
            return 0.0;
        }
        4.0 * (0.4 + who.nerve)
    }
}
