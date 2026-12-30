//! Shoots at the officer out of the moving car.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "shoot_drive"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        if now.place != Place::Drive || !now.in_car || now.stuck || !who.guilty || !who.armed || now.metres > 40.0 {
            return 0.0;
        }
        4.0 * who.temper * if now.shots { 1.5 } else { 1.0 }
    }
}
