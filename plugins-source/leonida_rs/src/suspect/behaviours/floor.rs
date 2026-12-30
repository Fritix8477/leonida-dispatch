//! Steps on the gas and drives off.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "floor"
    }

    fn urge(&self, _who: &Person, now: &Senses) -> f64 {
        if now.place != Place::Calm || !now.in_car || !now.car_ok {
            return 0.0;
        }
        if now.gun { 1.0 } else { 1.8 }
    }
}
