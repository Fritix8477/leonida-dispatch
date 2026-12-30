// A line reaches the game as a hash in the block; the second spelling is tried; nobody ever speaking switches it off.
mod common;
use common::*;
use leonida_rs::{ffi::NativeCtx, speech};
use std::sync::Mutex;

static BLOCKS: Mutex<Vec<[u32; 20]>> = Mutex::new(Vec::new());

fn answer(h: u64, c: &mut NativeCtx, say: bool) {
    c.returns[0] = u64::from(h == hash("ENTITY::DOES_ENTITY_EXIST"));
    if h == hash("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") {
        assert_eq!(c.args[2] % 16, 0);
        let mut blocks = BLOCKS.lock().unwrap();
        blocks.push(unsafe { *(c.args[2] as *const [u32; 20]) });
        c.returns[0] = u64::from(say && blocks.len() % 2 == 0);
    }
}

#[test]
fn speech_round() {
    let host = load();
    host.send("lp.rs.ping", "");
    *REPLY.lock().unwrap() = Some(|h, c| answer(h, c, false));
    seen();
    let line = "\"0100000000000000020000000000000a GENERIC_CURSE_HIGH\"";
    for _ in 0..30 {
        host.send("lp.rs.speech", line);
        host.run(0.1);
    }
    let blocks = std::mem::take(&mut *BLOCKS.lock().unwrap());
    assert_eq!(blocks.len(), 48, "24 refusals, two spellings each, then off");
    assert!(blocks[0][4] != 0 && blocks[1][4] != blocks[0][4]);
    assert!(blocks[0].iter().enumerate().all(|(i, v)| i == 4 || *v == 0));
    assert_eq!(seen(), ["leonida_rs: speech: first call", "leonida_rs: speech: GENERIC_CURSE_HIGH refused",
        "leonida_rs: speech: off for this session"]);
    host.shutdown();

    let host = load();
    host.send("lp.rs.ping", "");
    *REPLY.lock().unwrap() = Some(|h, c| answer(h, c, true));
    seen();
    host.send("lp.rs.speech", line);
    host.run(0.1);
    assert!(seen().iter().any(|l| l == "leonida_rs: speech: GENERIC_CURSE_HIGH spoken"));
    for bad in ["", "zz GENERIC_AGREE", "0100000000000000020000000000000a", "0100000000000000020000000000000a drop table"] {
        assert!(speech::parse(bad).is_none(), "{bad}");
    }
}
