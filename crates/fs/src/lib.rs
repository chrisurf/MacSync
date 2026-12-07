//! File system layer: scanning units, hashing, metadata, atomic operations,
//! staging and trash.

pub mod exclude;
pub mod meta;
pub mod newer;
pub mod ops;
pub mod scan;
pub mod time;

pub use exclude::{Ecosystem, Excludes, Marker, ECOSYSTEMS};
pub use newer::NewerWins;
pub use scan::{scan_unit, ScanResult, Scanned};

use std::path::{Path, PathBuf};

use macsync_core::entry::ROOT_UNIT;

/// Name of Alpine Sync's private directory inside the root.
pub const PRIVATE_DIR: &str = ".alpinesync";
/// Its earlier names: MacSync (0.3–0.5 beta), RepoSync (≤ 0.2.x). Renamed when the
/// engine opens; always excluded, so a leftover is never synchronised.
pub const LEGACY_PRIVATE_DIRS: &[&str] = &[".macsync", ".reposync"];

/// True for the private directory (current or earlier name) and everything
/// inside it; `root_rel` is relative to the sync root.
pub fn is_private(root_rel: &str) -> bool {
    std::iter::once(&PRIVATE_DIR)
        .chain(LEGACY_PRIVATE_DIRS)
        .any(|d| root_rel == *d || root_rel.strip_prefix(d).is_some_and(|r| r.starts_with('/')))
}

/// Environment variable `ALPINESYNC_<key>`, or `MACSYNC_<key>` from before the
/// renaming (0.3 – 0.5 beta), so existing scripts keep working.
pub fn env_var(key: &str) -> Option<std::ffi::OsString> {
    std::env::var_os(format!("ALPINESYNC_{key}")).or_else(|| std::env::var_os(format!("MACSYNC_{key}")))
}

/// [`env_var`] as a string (`None` if unset or not UTF-8).
pub fn env_string(key: &str) -> Option<String> {
    env_var(key).and_then(|v| v.into_string().ok())
}

/// Absolute directory of a unit.
pub fn unit_dir(root: &Path, unit: &str) -> PathBuf {
    if unit == ROOT_UNIT {
        root.to_path_buf()
    } else {
        root.join(unit)
    }
}

/// Absolute path of a unit-relative path.
pub fn abs_path(root: &Path, unit: &str, rel: &str) -> PathBuf {
    let d = unit_dir(root, unit);
    if rel.is_empty() {
        d
    } else {
        d.join(rel)
    }
}

/// Root-relative path of a unit-relative path (used for exclude matching and
/// display).
pub fn root_rel(unit: &str, rel: &str) -> String {
    match (unit == ROOT_UNIT, rel.is_empty()) {
        (true, _) => rel.to_string(),
        (false, true) => unit.to_string(),
        (false, false) => format!("{unit}/{rel}"),
    }
}

/// Spelling of the root-relative path `rel` as stored on disk (NFC), resolved
/// component by component. On a case-insensitive volume `obsidian` and
/// `Obsidian` both open the same directory; this returns the one name that
/// really exists. `None` if a component does not exist in any spelling.
pub fn spelling_on_disk(root: &Path, rel: &str) -> Option<String> {
    use macsync_core::path as rpath;
    if rel.is_empty() || rel == ROOT_UNIT {
        return Some(rel.to_string());
    }
    let mut dir = root.to_path_buf();
    let mut out = String::new();
    for comp in rel.split('/') {
        let want = rpath::nfc(comp);
        let mut found: Option<(String, std::ffi::OsString)> = None;
        for e in std::fs::read_dir(&dir).ok()?.flatten() {
            let os = e.file_name();
            let Some(name) = os.to_str().map(rpath::nfc) else {
                continue;
            };
            if name == want {
                found = Some((name, os));
                break;
            }
            if found.is_none() && rpath::case_key(&name) == rpath::case_key(&want) {
                found = Some((name, os));
            }
        }
        let (name, os) = found?;
        dir.push(os);
        out = rpath::join(&out, &name);
    }
    Some(out)
}

/// Fails if a directory between `base` and `rel` (exclusive) is a symbolic
/// link. Writing or deleting `base/rel` through such a link would reach a
/// place outside the sync root. Missing components are fine (they are
/// created as directories).
pub fn ensure_no_symlink_ancestor(base: &Path, rel: &str) -> std::io::Result<()> {
    let mut dir = base.to_path_buf();
    let mut parts = rel.split('/').filter(|c| !c.is_empty()).peekable();
    while let Some(comp) = parts.next() {
        if parts.peek().is_none() {
            break; // the target itself may be a link
        }
        dir.push(comp);
        match std::fs::symlink_metadata(&dir) {
            Ok(m) if m.file_type().is_symlink() => {
                return Err(std::io::Error::other(format!("{} is a symbolic link", dir.display())));
            }
            Ok(_) => {}
            Err(_) => return Ok(()),
        }
    }
    Ok(())
}

/// True if a directory is a Git working tree (has a `.git` dir or file).
pub fn is_git_dir(dir: &Path) -> bool {
    std::fs::symlink_metadata(dir.join(".git")).is_ok_and(|m| m.is_dir() || m.is_file())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn symlinked_ancestors_are_refused() {
        let d = tempfile::tempdir().unwrap();
        let outside = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(d.path().join("a/b")).unwrap();
        std::os::unix::fs::symlink(outside.path(), d.path().join("a/link")).unwrap();
        assert!(ensure_no_symlink_ancestor(d.path(), "a/b/file").is_ok());
        assert!(ensure_no_symlink_ancestor(d.path(), "a/link").is_ok(), "the target itself may be a link");
        assert!(ensure_no_symlink_ancestor(d.path(), "a/link/file").is_err());
        assert!(ensure_no_symlink_ancestor(d.path(), "a/link/x/y").is_err());
        assert!(ensure_no_symlink_ancestor(d.path(), "missing/x/y").is_ok());
        assert!(ensure_no_symlink_ancestor(d.path(), "").is_ok());
    }
}
