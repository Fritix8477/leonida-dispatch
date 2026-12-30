//! Pulls a gun and stays to fight, out of the car or turning round on the run.
use crate::suspect::brain::*;

pub struct It;

impl Behaviour for It {
    fn name(&self) -> &'static str {
        "shoot_out"
    }

    fn urge(&self, who: &Person, now: &Senses) -> f64 {
        let armed = if who.armed { 1.0 } else { 0.35 };
        match now.place {
            _ if !who.guilty => 0.0,
            Place::Calm => 1.5 * armed * (0.2 + who.temper),
            Place::Foot => 1.5 * armed * who.temper,
            Place::Drive if now.stuck => 10.0 * armed * who.temper,
            Place::Drive | Place::Fight | Place::Hands => 0.0,
        }
    }
}
