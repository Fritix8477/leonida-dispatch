//! Shoots from the seat, then drives off.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "shoot_go"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        if now.place != Place::Calm || !now.in_car || !now.car_ok || !who.guilty {
            return 0.0;
        }
        (if who.armed { 2.5 } else { 0.8 }) * (0.3 + who.temper)
    }
}
