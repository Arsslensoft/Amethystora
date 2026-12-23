//! Frames of an adapter that is still being joined. The packet sockets open as it starts configuring, or a second address
//! server that answers during the join would be missed; what comes before there is a link to judge it by is kept here,
//! bounded, and given to the detectors once there is one.

use std::collections::HashMap;
use std::time::{Duration, Instant};

/// An adapter that has not become a link after this long is let go
pub const FOR: Duration = Duration::from_secs(120);
const ADAPTERS: usize = 8;
const FRAMES: usize = 32;
const FRAME_MAX: usize = 1600;

struct Adapter {
    /// The practice network's: nothing of it is kept as proof
    practice: bool,
    until: Instant,
    frames: Vec<Vec<u8>>,
}

#[derive(Default)]
pub struct Early {
    adapters: HashMap<u32, Adapter>,
}

impl Early {
    /// Watches this adapter from now; `false` when as many are watched as ever are
    pub fn watch(&mut self, ifindex: u32, practice: bool, at: Instant) -> bool {
        if self.adapters.len() >= ADAPTERS && !self.adapters.contains_key(&ifindex) {
            return false;
        }
        let adapter = self.adapters.entry(ifindex).or_insert_with(|| Adapter {
            practice,
            until: at,
            frames: Vec::new(),
        });
        adapter.until = at + FOR;
        true
    }

    pub fn keep(&mut self, ifindex: u32, frame: &[u8]) {
        if let Some(adapter) = self.adapters.get_mut(&ifindex)
            && adapter.frames.len() < FRAMES
            && frame.len() <= FRAME_MAX
        {
            adapter.frames.push(frame.to_vec());
        }
    }

    pub fn practice(&self, ifindex: u32) -> bool {
        self.adapters.get(&ifindex).is_some_and(|a| a.practice)
    }

    /// What was kept, and the adapter is no longer watched
    pub fn take(&mut self, ifindex: u32) -> Vec<Vec<u8>> {
        self.adapters
            .remove(&ifindex)
            .map(|a| a.frames)
            .unwrap_or_default()
    }

    pub fn interfaces(&self) -> impl Iterator<Item = u32> {
        self.adapters.keys().copied()
    }

    pub fn next(&self) -> Option<Instant> {
        self.adapters.values().map(|a| a.until).min()
    }

    /// Lets go of what waited too long; `true` when something was
    pub fn expire(&mut self, at: Instant) -> bool {
        let before = self.adapters.len();
        self.adapters.retain(|_, a| a.until > at);
        self.adapters.len() != before
    }

    pub fn clear(&mut self) {
        self.adapters.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_kept_is_bounded_and_let_go() {
        let at = Instant::now();
        let mut early = Early::default();
        early.keep(1, &[0; 60]);
        assert!(
            early.take(1).is_empty(),
            "nothing is kept of an adapter not watched"
        );

        assert!(early.watch(1, true, at));
        assert!(early.practice(1) && !early.practice(2));
        for _ in 0..FRAMES + 10 {
            early.keep(1, &[0; 60]);
        }
        early.keep(1, &[0; FRAME_MAX + 1]);
        assert_eq!(early.take(1).len(), FRAMES);
        assert_eq!(early.next(), None);

        for i in 0..ADAPTERS as u32 {
            assert!(early.watch(i, false, at));
        }
        assert!(
            !early.watch(100, false, at),
            "no more adapters than the limit"
        );
        assert!(early.watch(0, false, at), "one already watched is renewed");
        assert!(!early.expire(at));
        assert!(early.expire(at + FOR));
        assert_eq!(early.interfaces().count(), 0);
    }
}
