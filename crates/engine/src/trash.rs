//! The Alpine Sync trash (`<root>/.alpinesync/trash/<tx>/`): previous versions of
//! files that a pull replaced or deleted, one folder per transaction.
//!
//! It is bounded twice, whichever limit is reached first: by age
//! (`trash_retention_days`) and by size (`trash_max_bytes`, oldest
//! transactions first). When a pull does not fit on the disk, the oldest
//! versions make room first. The folders of transactions in progress are
//! never touched: an apply may still need them (fsck restore, recovery).

use std::collections::HashSet;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering as AtomicOrdering;

use anyhow::Result;
use serde::Serialize;

use crate::Engine;

/// What the trash holds, or what was removed from it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct TrashUsage {
    /// Transaction folders.
    pub folders: usize,
    /// Bytes on disk.
    pub bytes: u64,
}

impl TrashUsage {
    fn add(&mut self, bytes: u64) {
        self.folders += 1;
        self.bytes += bytes;
    }
}

struct TxDir {
    name: String,
    path: PathBuf,
    bytes: u64,
    /// Creation time: orders transactions of the same second.
    born: std::time::SystemTime,
}

/// Marks a transaction in progress while alive; its trash folder stays.
pub(crate) struct TxGuard<'a> {
    engine: &'a Engine,
    tx: String,
}

impl Drop for TxGuard<'_> {
    fn drop(&mut self) {
        self.engine.trash_busy.lock().unwrap_or_else(|e| e.into_inner()).remove(&self.tx);
    }
}

impl Engine {
    pub(crate) fn hold_tx(&self, tx: &str) -> TxGuard<'_> {
        self.trash_busy.lock().unwrap_or_else(|e| e.into_inner()).insert(tx.to_string());
        TxGuard { engine: self, tx: tx.to_string() }
    }

    /// Size of the trash as of the last look (cheap, for the status).
    pub fn trash_usage(&self) -> TrashUsage {
        *self.trash_usage.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Enforce age and size limits. Returns what was removed.
    pub fn prune_trash(&self) -> Result<TrashUsage> {
        let day = 86_400_000i64;
        let cutoff_ms = macsync_fs::time::now_ms() - self.cfg.trash_retention_days as i64 * day;
        let max = if self.cfg.trash_max_bytes == 0 { u64::MAX } else { self.cfg.trash_max_bytes };
        let removed =
            self.remove_oldest(|dir, total| dir_older_than(&dir.name, &dir.path, cutoff_ms) || total > max)?;
        if removed.folders > 0 {
            let _ = self.store().prune_trashed(cutoff_ms);
            tracing::info!(folders = removed.folders, bytes = removed.bytes, "trash pruned");
            crate::telemetry::event(
                "trash-pruned",
                serde_json::json!({"folders": removed.folders, "bytes": removed.bytes,
                                   "left": self.trash_usage().bytes}),
            );
        }
        Ok(removed)
    }

    /// Remove every previous version (the „empty trash“ button).
    pub fn empty_trash(&self) -> Result<TrashUsage> {
        let removed = self.remove_oldest(|_, _| true)?;
        let _ = self.store().prune_trashed(i64::MAX);
        let _ = self.store().log(
            macsync_core::entry::ROOT_UNIT,
            "trash",
            "",
            "trash emptied",
            &format!("{} folders, {} bytes", removed.folders, removed.bytes),
        );
        Ok(removed)
    }

    /// Free at least `bytes` by removing the oldest versions. Returns the
    /// bytes freed.
    pub(crate) fn make_room(&self, bytes: u64) -> Result<u64> {
        let mut freed = 0u64;
        let removed = self.remove_oldest(|dir, _| {
            let go = freed < bytes;
            if go {
                freed += dir.bytes;
            }
            go
        })?;
        if removed.folders > 0 {
            let _ = self.store().log(
                macsync_core::entry::ROOT_UNIT,
                "trash",
                "",
                "disk full: oldest versions removed from the trash",
                &format!("{} folders, {} bytes", removed.folders, removed.bytes),
            );
            // Fault injection: the pretended disk gains what was freed.
            let o = self.free_space_override.load(AtomicOrdering::SeqCst);
            if o >= 0 {
                self.free_space_override.store(o.saturating_add(removed.bytes as i64), AtomicOrdering::SeqCst);
            }
        }
        Ok(removed.bytes)
    }

    /// Walk the transaction folders oldest first and remove those for which
    /// `remove(folder, bytes of it and all newer ones)` says so. Folders of
    /// transactions in progress are kept (and still counted).
    fn remove_oldest(&self, mut remove: impl FnMut(&TxDir, u64) -> bool) -> Result<TrashUsage> {
        let root = self.trash_root();
        let mut dirs: Vec<TxDir> = match fs::read_dir(&root) {
            Ok(rd) => rd
                .flatten()
                .map(|e| {
                    let path = e.path();
                    let born = fs::symlink_metadata(&path)
                        .and_then(|m| m.created().or_else(|_| m.modified()))
                        .unwrap_or(std::time::UNIX_EPOCH);
                    TxDir { name: e.file_name().to_string_lossy().into_owned(), bytes: disk_bytes(&path), path, born }
                })
                .collect(),
            Err(_) => Vec::new(),
        };
        // Folder names start with the UTC time of the transaction (seconds),
        // followed by a random id.
        dirs.sort_by(|a, b| {
            let stamp = |d: &TxDir| d.name.get(..15).unwrap_or(&d.name).to_string();
            stamp(a).cmp(&stamp(b)).then(a.born.cmp(&b.born)).then(a.name.cmp(&b.name))
        });
        let mut keep: HashSet<String> = self.trash_busy.lock().unwrap_or_else(|e| e.into_inner()).clone();
        keep.extend(self.store().tx_pending()?.into_iter().map(|t| t.id));
        let mut total: u64 = dirs.iter().map(|d| d.bytes).sum();
        let mut removed = TrashUsage::default();
        let mut left = TrashUsage::default();
        for d in &dirs {
            if !keep.contains(&d.name) && remove(d, total) {
                match macsync_fs::ops::remove_any(&d.path) {
                    Ok(()) => {
                        removed.add(d.bytes);
                        total -= d.bytes;
                        let _ = self.store().forget_trashed_under(&d.path.to_string_lossy());
                        continue;
                    }
                    Err(e) => tracing::warn!(path = %d.path.display(), error = %e, "trash folder not removed"),
                }
            }
            left.add(d.bytes);
        }
        *self.trash_usage.lock().unwrap_or_else(|e| e.into_inner()) = left;
        Ok(removed)
    }
}

/// Transaction folders are named `YYYYMMDD-HHMMSS-<id>` (UTC); others go by
/// their modification time.
fn dir_older_than(name: &str, path: &Path, cutoff_ms: i64) -> bool {
    let stamp = name
        .get(..15)
        .filter(|s| s.bytes().enumerate().all(|(i, b)| if i == 8 { b == b'-' } else { b.is_ascii_digit() }));
    match stamp {
        Some(s) => s < macsync_fs::time::compact_utc(cutoff_ms.div_euclid(1000)).as_str(),
        None => fs::symlink_metadata(path)
            .and_then(|m| m.modified())
            .ok()
            .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
            .is_some_and(|d| (d.as_millis() as i64) < cutoff_ms),
    }
}

/// Bytes a tree takes on disk (allocated blocks; hard links counted once).
fn disk_bytes(path: &Path) -> u64 {
    fn walk(p: &Path, seen: &mut HashSet<(u64, u64)>) -> u64 {
        let Ok(m) = fs::symlink_metadata(p) else { return 0 };
        let mut n = 0;
        if m.nlink() <= 1 || m.is_dir() || seen.insert((m.dev(), m.ino())) {
            n += m.blocks() * 512;
        }
        if m.is_dir() {
            if let Ok(rd) = fs::read_dir(p) {
                for e in rd.flatten() {
                    n += walk(&e.path(), seen);
                }
            }
        }
        n
    }
    walk(path, &mut HashSet::new())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folder_age_from_its_name() {
        let p = Path::new("/nonexistent");
        let cutoff = 1_792_473_300_000; // 2026-10-20T05:15:00Z
        assert!(dir_older_than("20261020-051459-ab12", p, cutoff));
        assert!(!dir_older_than("20261020-051500-ab12", p, cutoff));
        assert!(!dir_older_than("20261121-000000-ab12", p, cutoff));
        assert!(!dir_older_than("not-a-tx", p, cutoff));
    }
}
