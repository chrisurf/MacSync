//! TOML configuration (`~/.config/macsync/config.toml`).

use std::net::SocketAddr;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use macsync_engine::{EngineConfig, Mode};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(default, deny_unknown_fields)]
pub struct Config {
    /// Human readable name of this Mac.
    pub device_name: String,
    /// The root directory whose children are synchronised.
    pub root: PathBuf,
    /// Database, identity and conflict store. Defaults to
    /// `~/Library/Application Support/AlpineSync` (macOS) or
    /// `$XDG_DATA_HOME/macsync`.
    pub state_dir: Option<PathBuf>,
    /// Address of the protocol server.
    pub listen: SocketAddr,
    /// Port used while pairing.
    pub pair_port: u16,
    /// Name shown to Macs looking for a pairing partner; defaults to the
    /// device name without its owner ("MacBook Pro").
    pub pair_name: Option<String>,
    /// `two-way`, `mirror-send` or `mirror-receive`.
    pub mode: String,
    pub peer: PeerConfig,
    pub sync: SyncConfig,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Default)]
#[serde(default, deny_unknown_fields)]
pub struct PeerConfig {
    /// Fixed address of the peer (`host:port`); otherwise the paired address
    /// or Bonjour discovery is used.
    pub address: Option<String>,
    /// Use Bonjour/mDNS to advertise and find the peer.
    pub discovery: bool,
    /// In networks where the peer was never reached: no open port, no
    /// announcement; only connect out to the peer (see `network`).
    pub hide_in_unknown_networks: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(default, deny_unknown_fields)]
pub struct SyncConfig {
    /// Minimum quiet time after the last event before a unit is captured.
    pub quiet_ms: u64,
    /// Quiet time used during bursts (e.g. `npm install`).
    pub max_quiet_ms: u64,
    /// Capture a unit after this long even if it never becomes quiet.
    pub max_wait_s: u64,
    /// Interval of the root-hash comparison with the peer.
    pub anti_entropy_s: u64,
    /// Interval of a stat-only rescan of all units (catches missed file
    /// system events within minutes instead of at the daily verification).
    pub rescan_interval_s: u64,
    /// Interval of the full re-hash against the file system.
    pub verify_interval_h: u64,
    pub fsck_after_apply: bool,
    pub strip_quarantine: bool,
    pub default_excludes: bool,
    /// Globs relative to the root, e.g. `"**/target"`.
    pub excludes: Vec<String>,
    /// Globs relative to the root of files that each Mac rewrites on its
    /// own: changed on both, the newer version wins instead of a conflict.
    /// Default: Obsidian's window layout and plugin settings.
    pub newer_wins: Vec<String>,
    /// Synchronise the build and package folders of an ecosystem (see
    /// `macsync_fs::ECOSYSTEMS`), e.g. `node_modules` or `target`. They can
    /// be installed or built again on each Mac. Default: no.
    pub sync_build_node: bool,
    pub sync_build_python: bool,
    pub sync_build_rust: bool,
    pub sync_build_swift: bool,
    pub sync_build_go: bool,
    pub sync_build_terraform: bool,
    /// Synchronise Git's own folders (`.git`). Default: yes.
    pub sync_git: bool,
    pub tombstone_ttl_days: u64,
    /// Previous versions in the Alpine Sync trash are removed after this many
    /// days …
    pub trash_retention_days: u64,
    /// … or, oldest first, as soon as the trash holds more than this many
    /// gigabytes – whichever comes first. 0 = no size limit.
    pub trash_max_gb: u64,
    pub journal_retention_days: u64,
}

impl SyncConfig {
    /// Keys of the ecosystems whose build and package folders are not
    /// synchronised.
    pub fn skipped_ecosystems(&self) -> Vec<String> {
        let on = [
            ("node", self.sync_build_node),
            ("python", self.sync_build_python),
            ("rust", self.sync_build_rust),
            ("swift", self.sync_build_swift),
            ("go", self.sync_build_go),
            ("terraform", self.sync_build_terraform),
        ];
        on.iter().filter(|(_, sync)| !sync).map(|(k, _)| k.to_string()).collect()
    }
}

impl Default for SyncConfig {
    fn default() -> Self {
        SyncConfig {
            quiet_ms: 400,
            max_quiet_ms: 5000,
            max_wait_s: 30,
            anti_entropy_s: 60,
            rescan_interval_s: 600,
            verify_interval_h: 24,
            fsck_after_apply: true,
            strip_quarantine: false,
            default_excludes: true,
            excludes: Vec::new(),
            newer_wins: macsync_fs::NewerWins::defaults(),
            sync_build_node: false,
            sync_build_python: false,
            sync_build_rust: false,
            sync_build_swift: false,
            sync_build_go: false,
            sync_build_terraform: false,
            sync_git: true,
            tombstone_ttl_days: 30,
            trash_retention_days: 7,
            trash_max_gb: 1,
            journal_retention_days: 7,
        }
    }
}

impl Default for Config {
    fn default() -> Self {
        Config {
            device_name: hostname(),
            root: home().join("Code"),
            state_dir: None,
            listen: SocketAddr::from(([0, 0, 0, 0], macsync_net::DEFAULT_PORT)),
            pair_port: macsync_net::DEFAULT_PORT + 1,
            pair_name: None,
            mode: "two-way".into(),
            peer: PeerConfig { address: None, discovery: true, hide_in_unknown_networks: false },
            sync: SyncConfig::default(),
        }
    }
}

pub fn home() -> PathBuf {
    std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/"))
}

/// Device name: the macOS computer name ("MacBook Pro"), else the host name.
fn hostname() -> String {
    let run = |cmd: &str, args: &[&str]| {
        std::process::Command::new(cmd)
            .args(args)
            .output()
            .ok()
            .filter(|o| o.status.success())
            .and_then(|o| String::from_utf8(o.stdout).ok())
            .map(|s| s.trim().trim_end_matches(".local").to_string())
            .filter(|s| !s.is_empty())
    };
    let computer = if cfg!(target_os = "macos") { run("scutil", &["--get", "ComputerName"]) } else { None };
    computer.or_else(|| run("hostname", &[])).unwrap_or_else(|| "mac".into())
}

/// Expand a leading `~/`.
pub fn expand(p: &Path) -> PathBuf {
    match p.strip_prefix("~") {
        Ok(rest) => home().join(rest),
        Err(_) => p.to_path_buf(),
    }
}

/// Default location of the configuration file.
pub fn default_config_path() -> PathBuf {
    if let Some(p) = macsync_fs::env_var("CONFIG") {
        return PathBuf::from(p);
    }
    config_base().join(APP_DIR).join("config.toml")
}

/// Folder name below `~/.config` (and `~/.local/share` on Linux).
pub const APP_DIR: &str = "alpinesync";
/// Folder name below `~/Library/Application Support` and `~/Library/Logs`.
pub const APP_DIR_MAC: &str = "AlpineSync";

pub(crate) fn config_base() -> PathBuf {
    std::env::var_os("XDG_CONFIG_HOME").map(PathBuf::from).unwrap_or_else(|| home().join(".config"))
}

pub(crate) fn state_base() -> PathBuf {
    if cfg!(target_os = "macos") {
        home().join("Library/Application Support")
    } else {
        std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).unwrap_or_else(|| home().join(".local/share"))
    }
}

/// Default state directory for this platform.
pub fn default_state_dir() -> PathBuf {
    state_base().join(if cfg!(target_os = "macos") { APP_DIR_MAC } else { APP_DIR })
}

impl Config {
    pub fn load(path: &Path) -> Result<Config> {
        let s = std::fs::read_to_string(path)
            .with_context(|| format!("read config {} (run `alpinesync init` first)", path.display()))?;
        let cfg: Config = toml::from_str(&s).with_context(|| format!("parse config {}", path.display()))?;
        cfg.validate()?;
        Ok(cfg)
    }

    pub fn save(&self, path: &Path) -> Result<()> {
        if let Some(p) = path.parent() {
            std::fs::create_dir_all(p)?;
        }
        let body = toml::to_string_pretty(self)?;
        std::fs::write(path, format!("# Alpine Sync configuration\n# Docs: docs/operations.md\n\n{body}"))?;
        Ok(())
    }

    pub fn validate(&self) -> Result<()> {
        Mode::parse(&self.mode).with_context(|| format!("unknown mode {:?}", self.mode))?;
        macsync_fs::Excludes::new(&self.sync.excludes, self.sync.default_excludes).context("invalid exclude glob")?;
        macsync_fs::NewerWins::new(&self.sync.newer_wins).context("invalid newer_wins glob")?;

        if !macsync_net::lan::is_local(&self.listen.ip()) && !self.listen.ip().is_unspecified() {
            anyhow::bail!("listen address {} is not a local address", self.listen);
        }
        if let Some(a) = &self.peer.address {
            let (host, port) = a.rsplit_once(':').unwrap_or((a, ""));
            if host.trim_matches(['[', ']']).is_empty() || port.parse::<u16>().is_err() {
                anyhow::bail!("peer address {a:?} must be host:port, e.g. \"mac-b.local:47123\"");
            }
        }
        Ok(())
    }

    pub fn root(&self) -> PathBuf {
        expand(&self.root)
    }

    pub fn state_dir(&self) -> PathBuf {
        self.state_dir.as_deref().map(expand).unwrap_or_else(default_state_dir)
    }

    pub fn mode(&self) -> Mode {
        Mode::parse(&self.mode).unwrap_or_default()
    }

    /// Name announced while pairing.
    pub fn pair_name(&self) -> String {
        match self.pair_name.as_deref().map(str::trim) {
            Some(n) if !n.is_empty() => n.to_string(),
            _ => macsync_net::discovery::short_name(&self.device_name),
        }
    }

    pub fn engine_config(&self, device: &str) -> Result<EngineConfig> {
        let mut e = EngineConfig::new(self.root(), self.state_dir(), device);
        e.mode = self.mode();
        e.excludes = macsync_fs::Excludes::new(&self.sync.excludes, self.sync.default_excludes)?.with_ecosystems(
            &self.root(),
            &self.sync.skipped_ecosystems(),
            self.sync.sync_git,
        );
        e.newer_wins = macsync_fs::NewerWins::new(&self.sync.newer_wins)?;
        e.strip_quarantine = self.sync.strip_quarantine;
        e.fsck_after_apply = self.sync.fsck_after_apply;
        e.tombstone_ttl_days = self.sync.tombstone_ttl_days;
        e.trash_retention_days = self.sync.trash_retention_days;
        e.trash_max_bytes = self.sync.trash_max_gb.saturating_mul(1 << 30);
        e.journal_retention_days = self.sync.journal_retention_days;
        Ok(e)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn peer_address_needs_host_and_port() {
        let mut c = Config::default();
        for bad in [":47123", "mac-b.local", "mac-b.local:", "[]:47123"] {
            c.peer.address = Some(bad.into());
            assert!(c.validate().is_err(), "{bad}");
        }
        for ok in ["mac-b.local:47123", "192.168.1.20:47123", "[fe80::1]:47123"] {
            c.peer.address = Some(ok.into());
            assert!(c.validate().is_ok(), "{ok}");
        }
    }

    #[test]
    fn roundtrip_and_defaults() {
        let d = tempfile::tempdir().unwrap();
        let p = d.path().join("c.toml");
        let mut c = Config { root: "~/Projects".into(), ..Config::default() };
        c.sync.excludes = vec!["**/target".into()];
        c.save(&p).unwrap();
        let l = Config::load(&p).unwrap();
        assert_eq!(l, c);
        assert!(l.root().is_absolute());
        // Partial files use defaults.
        std::fs::write(&p, "root = \"/tmp/x\"\nmode = \"mirror-send\"\n[sync]\nquiet_ms = 100\n").unwrap();
        let l = Config::load(&p).unwrap();
        assert_eq!(l.sync.quiet_ms, 100);
        assert_eq!(l.sync.anti_entropy_s, 60);
        assert_eq!(l.mode(), Mode::MirrorSend);
        std::fs::write(&p, "mode = \"sideways\"\n").unwrap();
        assert!(Config::load(&p).is_err());
        std::fs::write(&p, "listen = \"8.8.8.8:1\"\n").unwrap();
        assert!(Config::load(&p).is_err());
    }
}
