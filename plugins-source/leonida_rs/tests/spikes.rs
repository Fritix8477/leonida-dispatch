// A car over the strip loses its tyres once, one that turns off or drives past at the side does not; bad input, clear.
mod common;
use common::*;
use leonida_rs::spikes;
use std::sync::Mutex;

static AT: Mutex<[f32; 3]> = Mutex::new([0.0; 3]);

#[test]
fn spikes_round() {
    let host = load();
    host.send("lp.rs.ping", "");
    let (coords, burst) = (hash("ENTITY::GET_ENTITY_COORDS"), hash("VEHICLE::SET_VEHICLE_TYRE_BURST"));
    assert_eq!(coords, hash("ENTITY::GET_ENTITY_COORDS"));
    *REPLY.lock().unwrap() = Some(|h, c| {
        let p = *AT.lock().unwrap();
        c.returns[0] = 1;
        if h == hash("ENTITY::GET_ENTITY_COORDS") {
            c.returns[0] = u64::from(p[0].to_bits()) | u64::from(p[1].to_bits()) << 32;
            c.returns[1] = u64::from(p[2].to_bits());
        }
    });
    // road to the north (heading 0), strip at y = 100
    let lay = || host.send("lp.rs.spikes.lay", "\"0100000000000000020000000000000a 0 100 5 0\"");
    let drive = |x: f32, from: f32, to: f32| {
        let mut y = from;
        while y <= to {
            *AT.lock().unwrap() = [x, y, 5.2];
            host.run(0.05);
            y += 1.5;
        }
    };
    seen();
    take_calls();
    lay();
    drive(1.0, 0.0, 98.0);
    assert!(!take_calls().iter().any(|c| c.0 == burst), "not before the strip");
    drive(1.0, 99.0, 130.0);
    let hits: Vec<_> = take_calls().into_iter().filter(|c| c.0 == burst).collect();
    assert_eq!(hits.len(), 6, "every wheel once");
    assert_eq!(hits[0].1, vec![1, 0x0a00_0000_0000_0002, 0, 0, u64::from(1000.0f32.to_bits())]);
    assert!(seen().iter().any(|l| l == "lp.rs.spikes.over \"hit 6\""));

    // back over it from the other side works too; past the end of the strip does not
    for (x, want) in [(-4.0, "hit 6"), (9.0, "missed")] {
        lay();
        for y in [130.0, 115.0, 101.0, 99.0, 90.0, 80.0, 70.0, 60.0] {
            *AT.lock().unwrap() = [x, y, 5.2];
            host.run(0.05);
        }
        assert!(seen().iter().any(|l| *l == format!("lp.rs.spikes.over \"{want}\"")), "{x}");
    }
    take_calls();

    lay(); // never comes
    *AT.lock().unwrap() = [0.0, 0.0, 5.0];
    (0..50).for_each(|_| host.run(1.0));
    assert!(seen().iter().any(|l| l == "lp.rs.spikes.over \"missed\""));
    lay();
    host.send("lp.rs.spikes.clear", "\"\"");
    take_calls();
    host.run(0.1);
    assert!(take_calls().is_empty());
    host.send("lp.rs.spikes.lay", "\"nonsense\"");
    assert_eq!(seen(), ["leonida_rs: bad spikes request ignored"]);
    assert!(spikes::parse("0100000000000000020000000000000a 1 2 nan 4").is_none());
}
