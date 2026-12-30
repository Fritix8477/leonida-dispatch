//! Runs away on foot, also out of a car that is boxed in.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "run"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        match now.place {
            Place::Calm if now.in_car && now.car_ok => 0.7,
            Place::Calm => 2.0,
            // you come close alone, without a gun: was that really giving up?
            Place::Hands if now.units == 0.0 && !now.gun && now.metres < 7.0 && now.hurt < 0.4 => 6.0,
            Place::Hands => 0.0,
            Place::Fight => 1.0 - 0.7 * who.temper + 3.0 * now.hurt,
            Place::Drive if now.stuck => 14.0,
            Place::Drive | Place::Foot => 0.0,
        }
    }
}
