//! The Alpine Sync trash is bounded by age and by size, whichever comes first,
//! makes room when a pull does not fit, and can be emptied by hand.

mod common;

use std::fs;
use std::path::Path;

use common::*;
use macsync_engine::{Engine, EngineConfig, Mode, Outcome, PullOptions};

const KB: u64 = 1024;

fn engine_with(base: &Path, name: &str, days: u64, max_bytes: u64) -> Engine {
    let mut cfg = EngineConfig::new(base.join(format!("{name}-root")), base.join(format!("{name}-state")), name);
    cfg.mode = Mode::TwoWay;
    cfg.trash_retention_days = days;
    cfg.trash_max_bytes = max_bytes;
    Engine::open(cfg).unwrap()
}

/// A trash folder as a pull leaves it: `<YYYYMMDD-HHMMSS>-<id>/<path>`.
fn put(e: &Engine, tx: &str, bytes: u64) {
    let d = e.trash_root().join(tx).join("Music/cache");
    fs::create_dir_all(&d).unwrap();
    fs::write(d.join("render.wav"), vec![7u8; bytes as usize]).unwrap();
}

fn folders(e: &Engine) -> Vec<String> {
    let mut v: Vec<String> = fs::read_dir(e.trash_root())
        .map(|rd| rd.flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect())
        .unwrap_or_default();
    v.sort();
    v
}

fn stamp(days_ago: i64) -> String {
    macsync_fs::time::compact_utc(macsync_fs::time::now_ms() / 1000 - days_ago * 86_400)
}

#[test]
fn older_than_the_retention_goes_first() {
    let d = tempfile::tempdir().unwrap();
    let e = engine_with(d.path(), "a", 7, 0);
    let (old, recent) = (format!("{}-aaaa", stamp(8)), format!("{}-bbbb", stamp(6)));
    put(&e, &old, 10 * KB);
    put(&e, &recent, 10 * KB);
    let removed = e.prune_trash().unwrap();
    assert_eq!(removed.folders, 1);
    assert_eq!(folders(&e), vec![recent]);
    assert_eq!(e.trash_usage().folders, 1);
}

#[test]
fn over_the_size_limit_the_oldest_go_until_it_fits() {
    let d = tempfile::tempdir().unwrap();
    let e = engine_with(d.path(), "a", 7, 250 * KB);
    let names: Vec<String> = (0..4).map(|i| format!("{}-{i:04}", stamp(3 - i))).collect();
    for n in &names {
        put(&e, n, 100 * KB);
    }
    // 400 KB in four folders, 250 KB allowed: the two oldest go.
    e.prune_trash().unwrap();
    assert_eq!(folders(&e), names[2..].to_vec());
    let u = e.trash_usage();
    assert!(u.bytes <= 250 * KB && u.bytes >= 200 * KB, "{u:?}");

    // No size limit: only the age counts.
    let e2 = engine_with(d.path(), "b", 7, 0);
    for n in &names {
        put(&e2, n, 100 * KB);
    }
    assert_eq!(e2.prune_trash().unwrap().folders, 0);
}

#[test]
fn a_pull_keeps_the_trash_within_its_limit_right_away() {
    let dir = tempfile::tempdir().unwrap();
    let a = engine_with(dir.path(), "devA", 7, 0);
    let b = engine_with(dir.path(), "devB", 7, 150 * KB);
    let p = Pair { a, b, dir };
    for round in 0..3u8 {
        let body = String::from_utf8(vec![b'a' + round; 100 * KB as usize]).unwrap();
        write(&p.ra(), "Music/cache/render.wav", &body);
        p.sync();
        assert_eq!(read(&p.rb(), "Music/cache/render.wav"), body);
    }
    // Two replaced versions of 100 KB each, 150 KB allowed: only the newest stays.
    let left = folders(&p.b);
    assert_eq!(left.len(), 1, "{left:?}");
    let kept = p.b.trash_root().join(&left[0]).join("Music/cache/render.wav");
    assert_eq!(fs::read(kept).unwrap()[0], b'b');
}

#[test]
fn a_full_disk_takes_the_oldest_versions_before_failing() {
    let p = Pair::new();
    put(&p.b, &format!("{}-aaaa", stamp(2)), 200 * KB);
    put(&p.b, &format!("{}-bbbb", stamp(1)), 200 * KB);
    write(&p.ra(), "Photos/big.jpg", &"x".repeat(100 * KB as usize));
    p.a.scan_all(false).unwrap();
    p.b.scan_all(false).unwrap();

    // 64 MB headroom are required; the trash cannot provide that: all goes,
    // the pull still fails.
    p.b.pretend_free_space(1000);
    let r = p.b.sync_from(&p.a, None, PullOptions::default()).unwrap();
    let rep = r.iter().find(|r| r.unit == "Photos").unwrap();
    assert!(matches!(&rep.outcome, Outcome::Failed(e) if e.contains("not enough free space")), "{:?}", rep.outcome);
    assert!(folders(&p.b).is_empty());

    // Enough is missing for the oldest folder alone: the newer one stays.
    let p = Pair::new();
    let newer = format!("{}-bbbb", stamp(1));
    put(&p.b, &format!("{}-aaaa", stamp(2)), 200 * KB);
    put(&p.b, &newer, 200 * KB);
    write(&p.ra(), "Photos/big.jpg", &"x".repeat(100 * KB as usize));
    p.a.scan_all(false).unwrap();
    p.b.scan_all(false).unwrap();
    p.b.pretend_free_space((64 * 1024 + 100) as i64 * KB as i64 - 1);
    let r = p.b.sync_from(&p.a, None, PullOptions::default()).unwrap();
    let rep = r.iter().find(|r| r.unit == "Photos").unwrap();
    assert!(matches!(rep.outcome, Outcome::Applied), "{:?}", rep.outcome);
    assert_eq!(folders(&p.b), vec![newer]);
}

#[test]
fn emptying_removes_everything() {
    let d = tempfile::tempdir().unwrap();
    let e = engine_with(d.path(), "a", 7, 0);
    put(&e, &format!("{}-aaaa", stamp(1)), 10 * KB);
    put(&e, &format!("{}-bbbb", stamp(0)), 10 * KB);
    let removed = e.empty_trash().unwrap();
    assert_eq!(removed.folders, 2);
    assert!(removed.bytes >= 20 * KB);
    assert!(folders(&e).is_empty());
    assert_eq!(e.trash_usage().bytes, 0);
    assert_eq!(e.empty_trash().unwrap().folders, 0);
}

/// Up to 0.5 beta the private folder was `.macsync`: it moves to
/// `.alpinesync` with its trash, and the database follows.
#[test]
fn the_private_folder_of_macsync_moves_along() {
    let d = tempfile::tempdir().unwrap();
    let (root, state) = (d.path().join("a-root"), d.path().join("a-state"));
    let old = root.join(".macsync/trash/20261201-120000-aaaa/Music");
    fs::create_dir_all(&old).unwrap();
    fs::write(old.join("take1.wav"), "old take").unwrap();
    fs::create_dir_all(&state).unwrap();
    {
        let s = macsync_store::Store::open(&state.join("macsync.db")).unwrap();
        s.record_trashed(&old.join("take1.wav").to_string_lossy(), &macsync_core::Hash::ZERO).unwrap();
    }
    let e = engine_with(d.path(), "a", 7, 0);
    let new = root.join(".alpinesync/trash/20261201-120000-aaaa/Music/take1.wav");
    assert_eq!(fs::read_to_string(&new).unwrap(), "old take");
    assert!(!root.join(".macsync").exists());
    assert!(state.join("alpinesync.db").exists() && !state.join("macsync.db").exists());
    assert_eq!(e.store().find_trashed(&macsync_core::Hash::ZERO).unwrap(), vec![new.to_string_lossy().into_owned()]);
}
