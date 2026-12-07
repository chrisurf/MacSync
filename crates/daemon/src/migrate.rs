//! Takes over an installation from an earlier product name – MacSync (0.3 to
//! 0.5 beta) and RepoSync (up to 0.2.x): configuration, state (identity,
//! pairing, database, conflict copies, telemetry), logs and the stored
//! absolute paths in the database. Idempotent; runs before every command and
//! when the app starts (ADR-0011, ADR-0013).
//!
//! Never overwrites and never copies: folders move with one `rename` (same
//! volume, atomic), and only while the new place is free. The private folder
//! inside the sync root (`.macsync` → `.alpinesync`) is moved by the engine
//! when it opens (see `Engine::open`).

use std::path::{Path, PathBuf};

use crate::config::{config_base, home, state_base, APP_DIR, APP_DIR_MAC};

/// Folder names of earlier versions, newest first.
const LEGACY_DIRS: &[&str] = &["macsync", "reposync"];
const LEGACY_DIRS_MAC: &[&str] = &["MacSync", "RepoSync"];
const LEGACY_LAUNCH_AGENTS: &[&str] = &["com.alpineperspective.macsync.daemon", "com.reposync.daemon"];

/// Where things live; a parameter so the tests use a temporary home.
struct Layout {
    home: PathBuf,
    config_base: PathBuf,
    state_base: PathBuf,
    macos: bool,
}

impl Layout {
    fn current() -> Layout {
        Layout { home: home(), config_base: config_base(), state_base: state_base(), macos: cfg!(target_os = "macos") }
    }

    fn config_dir(&self) -> PathBuf {
        self.config_base.join(APP_DIR)
    }

    fn state_dir(&self) -> PathBuf {
        self.state_base.join(if self.macos { APP_DIR_MAC } else { APP_DIR })
    }

    fn legacy_state_dirs(&self) -> Vec<PathBuf> {
        let names = if self.macos { LEGACY_DIRS_MAC } else { LEGACY_DIRS };
        names.iter().map(|n| self.state_base.join(n)).collect()
    }
}

/// Migrates the default locations. Does nothing when `ALPINESYNC_CONFIG`
/// (or `MACSYNC_CONFIG`) points elsewhere (tests, custom setups); callers with
/// an explicit configuration path must not call it either. Returns what was
/// done; also written to `migration.log` in the state directory.
pub fn legacy() -> Vec<String> {
    if macsync_fs::env_var("CONFIG").is_some() {
        return Vec::new();
    }
    let layout = Layout::current();
    let done = migrate(&layout);
    if !done.is_empty() {
        let log = layout.state_dir().join("migration.log");
        let stamp = macsync_fs::time::rfc3339(macsync_fs::time::now_ms());
        let text: String = done.iter().map(|m| format!("{stamp} {m}\n")).collect();
        let _ = std::fs::create_dir_all(layout.state_dir());
        let _ = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(log)
            .and_then(|mut f| std::io::Write::write_all(&mut f, text.as_bytes()));
    }
    done
}

fn migrate(l: &Layout) -> Vec<String> {
    let mut done = Vec::new();
    let state = l.state_dir();

    // A daemon of the old version still running would keep writing to the
    // old places: wait for it (the installer quits the old app, its daemon
    // follows within a second), else leave everything for the next start.
    for old in l.legacy_state_dirs() {
        if !wait_until_stopped(&old.join("daemon.sock")) {
            done.push(format!(
                "not migrated yet: an old daemon still runs ({}) – quit the old app or stop it, then start again",
                old.join("daemon.sock").display()
            ));
            return done;
        }
    }

    // 1. Configuration.
    for name in LEGACY_DIRS {
        done.extend(take_over(&l.config_base.join(name), &l.config_dir()));
    }

    // 2. State: identity, database, conflict copies, telemetry.
    for old in l.legacy_state_dirs() {
        if let Some(msg) = take_over(&old, &state) {
            let moved = state.exists() && !old.exists();
            done.push(msg);
            if moved {
                done.extend(rebase_database(&state, &old, &state));
            }
        }
    }
    if let Err(e) = macsync_store::db_path(&state) {
        done.push(format!("database: {e:#}"));
    }

    // 3. A configuration that names the old state folder explicitly.
    done.extend(rewrite_state_dir(l));

    // 4. Logs of the app (macOS).
    if l.macos {
        let logs = l.home.join("Library/Logs");
        for name in LEGACY_DIRS_MAC {
            done.extend(take_over(&logs.join(name), &logs.join(APP_DIR_MAC)));
        }
    }

    // 5. A LaunchAgent of an earlier version: point it out (activation is
    //    manual, see `alpinesync service install`).
    for label in LEGACY_LAUNCH_AGENTS {
        let agent = l.home.join("Library/LaunchAgents").join(format!("{label}.plist"));
        if agent.exists() {
            done.push(format!(
                "old LaunchAgent {} still installed – replace it: launchctl bootout gui/$(id -u)/{label}; rm {}; alpinesync service install",
                agent.display(),
                agent.display()
            ));
        }
    }
    done
}

/// Moves `from` to `to` if `from` exists and `to` does not (or is an empty
/// folder, e.g. created by a start before the migration). Returns a message
/// if it did something.
fn take_over(from: &Path, to: &Path) -> Option<String> {
    if !from.exists() || from == to {
        return None;
    }
    if to.exists() {
        let empty = std::fs::read_dir(to).map(|mut d| d.next().is_none()).unwrap_or(false);
        if !empty || std::fs::remove_dir(to).is_err() {
            return None;
        }
    }
    if let Some(p) = to.parent() {
        let _ = std::fs::create_dir_all(p);
    }
    match std::fs::rename(from, to) {
        Ok(()) => Some(format!("moved {} → {}", from.display(), to.display())),
        Err(e) => Some(format!("could not move {} to {}: {e}", from.display(), to.display())),
    }
}

/// The database stores absolute paths of conflict copies below the state
/// folder: they move along.
fn rebase_database(state: &Path, old: &Path, new: &Path) -> Option<String> {
    let r = macsync_store::db_path(state)
        .and_then(|p| macsync_store::Store::open(&p))
        .and_then(|s| s.rebase_paths(&old.to_string_lossy(), &new.to_string_lossy()));
    match r {
        Ok(0) => None,
        Ok(n) => Some(format!("database: {n} stored paths now below {}", new.display())),
        Err(e) => Some(format!("database: paths not updated: {e:#}")),
    }
}

/// `state_dir = "…/MacSync"` in the configuration follows the move.
fn rewrite_state_dir(l: &Layout) -> Option<String> {
    let path = l.config_dir().join("config.toml");
    let text = std::fs::read_to_string(&path).ok()?;
    let new_state = l.state_dir();
    let olds = l.legacy_state_dirs();
    let mut changed = false;
    let out: Vec<String> = text
        .lines()
        .map(|line| {
            let key = line.split('=').next().unwrap_or("").trim();
            if key != "state_dir" {
                return line.to_string();
            }
            let value = line.split_once('=').map(|(_, v)| v.trim().trim_matches('"')).unwrap_or("");
            let expanded = crate::config::expand(Path::new(value));
            if olds.contains(&expanded) && !Path::new(value).exists() && new_state.exists() {
                changed = true;
                format!("state_dir = {:?}", new_state.to_string_lossy())
            } else {
                line.to_string()
            }
        })
        .collect();
    if !changed {
        return None;
    }
    let mut body = out.join("\n");
    if text.ends_with('\n') {
        body.push('\n');
    }
    match std::fs::write(&path, body) {
        Ok(()) => Some(format!("config: state_dir now {}", new_state.display())),
        Err(e) => Some(format!("config: state_dir not updated: {e}")),
    }
}

/// True once nothing answers on `sock` (waits up to 10 s).
fn wait_until_stopped(sock: &Path) -> bool {
    let tries = if cfg!(test) { 3 } else { 50 };
    for _ in 0..tries {
        if std::os::unix::net::UnixStream::connect(sock).is_err() {
            return true;
        }
        std::thread::sleep(std::time::Duration::from_millis(200));
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    fn layout(home: &Path) -> Layout {
        Layout {
            home: home.to_path_buf(),
            config_base: home.join(".config"),
            state_base: home.join("Library/Application Support"),
            macos: true,
        }
    }

    #[test]
    fn take_over_moves_only_when_target_is_free() {
        let d = tempfile::tempdir().unwrap();
        let (a, b) = (d.path().join("old"), d.path().join("new/inner"));
        std::fs::create_dir_all(&a).unwrap();
        std::fs::write(a.join("f"), "x").unwrap();
        assert!(take_over(&a, &b).is_some());
        assert!(b.join("f").exists() && !a.exists());
        std::fs::create_dir_all(&a).unwrap();
        std::fs::write(a.join("g"), "y").unwrap();
        assert!(take_over(&a, &b).is_none(), "existing target is never overwritten");
        assert!(a.join("g").exists() && b.join("f").exists());
    }

    #[test]
    fn an_empty_target_does_not_block_the_move() {
        let d = tempfile::tempdir().unwrap();
        let (a, b) = (d.path().join("old"), d.path().join("new"));
        std::fs::create_dir_all(&a).unwrap();
        std::fs::write(a.join("f"), "x").unwrap();
        std::fs::create_dir_all(&b).unwrap();
        assert!(take_over(&a, &b).is_some());
        assert!(b.join("f").exists() && !a.exists());
    }

    /// A MacSync installation as it is on the Macs today.
    #[test]
    fn macsync_installation_moves_with_everything_in_it() {
        let d = tempfile::tempdir().unwrap();
        let l = layout(d.path());
        let cfg_old = d.path().join(".config/macsync");
        std::fs::create_dir_all(&cfg_old).unwrap();
        std::fs::write(cfg_old.join("config.toml"), "device_name = \"M3\"\nroot = \"/x\"\n").unwrap();
        let old = d.path().join("Library/Application Support/MacSync");
        std::fs::create_dir_all(old.join("conflicts/u/tx1")).unwrap();
        std::fs::write(old.join("identity.key"), "secret").unwrap();
        std::fs::write(old.join("conflicts/u/tx1/a.txt"), "theirs").unwrap();
        std::fs::write(old.join("events.jsonl"), "{}\n").unwrap();
        {
            let s = macsync_store::Store::open(&old.join("macsync.db")).unwrap();
            let stored = old.join("conflicts/u/tx1").to_string_lossy().into_owned();
            s.record_trashed(&format!("{stored}/a.txt"), &macsync_core::Hash::ZERO).unwrap();
        }
        let logs = d.path().join("Library/Logs/MacSync");
        std::fs::create_dir_all(&logs).unwrap();
        std::fs::write(logs.join("daemon.log"), "log").unwrap();

        let done = migrate(&l);
        assert!(!done.iter().any(|m| m.contains("could not") || m.contains("not updated")), "{done:?}");

        let new = d.path().join("Library/Application Support/AlpineSync");
        assert!(!old.exists() && !cfg_old.exists());
        assert_eq!(
            std::fs::read_to_string(d.path().join(".config/alpinesync/config.toml")).unwrap().lines().count(),
            2
        );
        assert_eq!(std::fs::read_to_string(new.join("identity.key")).unwrap(), "secret");
        assert_eq!(std::fs::read_to_string(new.join("conflicts/u/tx1/a.txt")).unwrap(), "theirs");
        assert!(new.join("events.jsonl").exists());
        assert!(new.join("alpinesync.db").exists() && !new.join("macsync.db").exists());
        assert!(d.path().join("Library/Logs/AlpineSync/daemon.log").exists());
        let s = macsync_store::Store::open(&new.join("alpinesync.db")).unwrap();
        let rows = s.find_trashed(&macsync_core::Hash::ZERO).unwrap();
        assert_eq!(rows, vec![format!("{}/a.txt", new.join("conflicts/u/tx1").display())]);

        // Idempotent: a second run finds nothing to do.
        assert!(migrate(&l).is_empty(), "{:?}", migrate(&l));
    }

    #[test]
    fn explicit_state_dir_in_the_config_follows() {
        let d = tempfile::tempdir().unwrap();
        let l = layout(d.path());
        let old = d.path().join("Library/Application Support/MacSync");
        std::fs::create_dir_all(&old).unwrap();
        let cfg = d.path().join(".config/macsync");
        std::fs::create_dir_all(&cfg).unwrap();
        std::fs::write(cfg.join("config.toml"), format!("root = \"/x\"\nstate_dir = {:?}\n", old.to_string_lossy()))
            .unwrap();
        migrate(&l);
        let text = std::fs::read_to_string(d.path().join(".config/alpinesync/config.toml")).unwrap();
        assert!(text.contains("Application Support/AlpineSync"), "{text}");
        assert!(text.ends_with('\n'));
    }

    #[test]
    fn a_running_old_daemon_blocks_the_migration() {
        // Unix socket paths are limited to 104 bytes: a short temp dir.
        let d = tempfile::Builder::new().prefix("as").tempdir_in("/tmp").unwrap();
        let l = layout(d.path());
        let old = d.path().join("Library/Application Support/MacSync");
        std::fs::create_dir_all(&old).unwrap();
        let _listener = std::os::unix::net::UnixListener::bind(old.join("daemon.sock")).unwrap();
        let cfg = d.path().join(".config/macsync");
        std::fs::create_dir_all(&cfg).unwrap();
        let done = migrate(&l);
        assert!(done[0].contains("old daemon still runs"), "{done:?}");
        assert!(old.exists() && cfg.exists(), "nothing moved");
    }
}
