//! One file per behaviour; a new one needs its line here and its hands in lib/leonida_dispatch/rue/brain.luau (ACTIONS).
use super::brain::Behaviour;

macro_rules! behaviours {
    ($($name:ident,)*) => {
        $(mod $name;)*
        pub static ALL: &[&dyn Behaviour] = &[$(&$name::It),*];
    };
}
behaviours! {
    drop,
    fists,
    floor,
    give_up,
    hide,
    run,
    shoot_drive,
    shoot_go,
    shoot_out,
    steal_car,
    zigzag,
}
