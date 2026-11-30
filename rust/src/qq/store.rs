//! SQLite：接口响应缓存、歌曲缓存索引 + 登录态等键值存储。

use std::path::Path;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use anyhow::Result;
use rusqlite::{params, Connection, OptionalExtension};

use crate::api::types::PlayRecord;

/// 播放记录只留这么多天，智能随机看得最远的也就几周。
const PLAY_LOG_DAYS: i64 = 90;

pub struct Store {
    conn: Mutex<Connection>,
}

fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs() as i64
}

/// 同一秒内连续播放的歌也要分得出先后。
fn now_ms() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as i64
}

impl Store {
    pub fn open(path: &Path) -> Result<Self> {
        let conn = Connection::open(path)?;
        Self::init(conn)
    }

    pub fn in_memory() -> Result<Self> {
        Self::init(Connection::open_in_memory()?)
    }

    fn init(conn: Connection) -> Result<Self> {
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY, value TEXT NOT NULL, expires_at INTEGER NOT NULL);
             CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             CREATE TABLE IF NOT EXISTS audio_cache (
                 mid TEXT NOT NULL, quality TEXT NOT NULL, file TEXT NOT NULL,
                 size INTEGER NOT NULL, last_used INTEGER NOT NULL,
                 PRIMARY KEY (mid, quality));
             CREATE TABLE IF NOT EXISTS download (mid TEXT PRIMARY KEY, data TEXT NOT NULL, created INTEGER NOT NULL);
             CREATE TABLE IF NOT EXISTS play_log (
                 at INTEGER NOT NULL, mid TEXT NOT NULL, singers TEXT NOT NULL, genre INTEGER NOT NULL,
                 listened INTEGER NOT NULL, completed INTEGER NOT NULL, shuffle INTEGER NOT NULL,
                 picked INTEGER NOT NULL);
             CREATE INDEX IF NOT EXISTS play_log_at ON play_log (at);",
        )?;
        conn.execute("DELETE FROM cache WHERE expires_at < ?1", params![now()])?;
        Ok(Self { conn: Mutex::new(conn) })
    }

    pub fn cache_get(&self, key: &str) -> Option<String> {
        let conn = self.conn.lock().unwrap();
        conn.query_row(
            "SELECT value FROM cache WHERE key = ?1 AND expires_at >= ?2",
            params![key, now()],
            |r| r.get(0),
        )
        .optional()
        .ok()
        .flatten()
    }

    pub fn cache_put(&self, key: &str, value: &str, ttl_secs: i64) {
        let conn = self.conn.lock().unwrap();
        let _ = conn.execute(
            "INSERT OR REPLACE INTO cache (key, value, expires_at) VALUES (?1, ?2, ?3)",
            params![key, value, now() + ttl_secs],
        );
    }

    pub fn cache_delete(&self, key: &str) {
        let _ = self.conn.lock().unwrap().execute("DELETE FROM cache WHERE key = ?1", params![key]);
    }

    pub fn cache_clear(&self) -> Result<()> {
        self.conn.lock().unwrap().execute("DELETE FROM cache", [])?;
        Ok(())
    }

    /// 接口缓存占用的字节数（只算内容）。
    pub fn cache_size(&self) -> i64 {
        let conn = self.conn.lock().unwrap();
        conn.query_row("SELECT COALESCE(SUM(LENGTH(key) + LENGTH(value)), 0) FROM cache", [], |r| r.get(0))
            .unwrap_or(0)
    }

    /// 查歌曲缓存文件名，命中时更新最近使用时间。
    pub fn audio_get(&self, mid: &str, quality: &str) -> Option<String> {
        let conn = self.conn.lock().unwrap();
        let file: Option<String> = conn
            .query_row(
                "SELECT file FROM audio_cache WHERE mid = ?1 AND quality = ?2",
                params![mid, quality],
                |r| r.get(0),
            )
            .optional()
            .ok()
            .flatten();
        if file.is_some() {
            let _ = conn.execute(
                "UPDATE audio_cache SET last_used = ?3 WHERE mid = ?1 AND quality = ?2",
                params![mid, quality, now_ms()],
            );
        }
        file
    }

    /// 这首歌缓存过的所有音质，最近听的在前：(音质, 文件名)。
    pub fn audio_of(&self, mid: &str) -> Vec<(String, String)> {
        let conn = self.conn.lock().unwrap();
        let Ok(mut stmt) =
            conn.prepare("SELECT quality, file FROM audio_cache WHERE mid = ?1 ORDER BY last_used DESC")
        else {
            return vec![];
        };
        stmt.query_map(params![mid], |r| Ok((r.get(0)?, r.get(1)?)))
            .map(|rows| rows.flatten().collect())
            .unwrap_or_default()
    }

    pub fn audio_put(&self, mid: &str, quality: &str, file: &str, size: i64) -> Result<()> {
        self.conn.lock().unwrap().execute(
            "INSERT OR REPLACE INTO audio_cache (mid, quality, file, size, last_used) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![mid, quality, file, size, now_ms()],
        )?;
        Ok(())
    }

    pub fn audio_delete(&self, mid: &str, quality: &str) {
        let _ = self.conn.lock().unwrap().execute(
            "DELETE FROM audio_cache WHERE mid = ?1 AND quality = ?2",
            params![mid, quality],
        );
    }

    pub fn audio_total(&self) -> i64 {
        let conn = self.conn.lock().unwrap();
        conn.query_row("SELECT COALESCE(SUM(size), 0) FROM audio_cache", [], |r| r.get(0)).unwrap_or(0)
    }

    /// 全部歌曲缓存，最久没听的在前：(mid, 音质, 文件名, 大小)。
    pub fn audio_lru(&self) -> Vec<(String, String, String, i64)> {
        let conn = self.conn.lock().unwrap();
        let Ok(mut stmt) = conn.prepare("SELECT mid, quality, file, size FROM audio_cache ORDER BY last_used")
        else {
            return vec![];
        };
        stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))
            .map(|rows| rows.flatten().collect())
            .unwrap_or_default()
    }

    /// 下载记录（JSON），先加入的在前。
    pub fn download_all(&self) -> Vec<String> {
        let conn = self.conn.lock().unwrap();
        let Ok(mut stmt) = conn.prepare("SELECT data FROM download ORDER BY created, rowid") else {
            return vec![];
        };
        stmt.query_map([], |r| r.get(0))
            .map(|rows| rows.flatten().collect())
            .unwrap_or_default()
    }

    pub fn download_get(&self, mid: &str) -> Option<String> {
        let conn = self.conn.lock().unwrap();
        conn.query_row("SELECT data FROM download WHERE mid = ?1", params![mid], |r| r.get(0))
            .optional()
            .ok()
            .flatten()
    }

    /// 已有记录只改内容，加入顺序不变；`created` 只在新加时用。
    pub fn download_put(&self, mid: &str, data: &str, created: i64) -> Result<()> {
        self.conn.lock().unwrap().execute(
            "INSERT INTO download (mid, data, created) VALUES (?1, ?2, ?3)
             ON CONFLICT(mid) DO UPDATE SET data = excluded.data",
            params![mid, data, created],
        )?;
        Ok(())
    }

    pub fn download_delete(&self, mid: &str) {
        let _ = self.conn.lock().unwrap().execute("DELETE FROM download WHERE mid = ?1", params![mid]);
    }

    /// 记一次播放，顺便删掉 [PLAY_LOG_DAYS] 天以前的。
    pub fn play_log_add(&self, r: &PlayRecord) -> Result<()> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO play_log (at, mid, singers, genre, listened, completed, shuffle, picked)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            params![r.at, r.mid, r.singer_mids.join(","), r.genre, r.listened_secs, r.completed, r.shuffle, r.picked],
        )?;
        conn.execute("DELETE FROM play_log WHERE at < ?1", params![r.at - PLAY_LOG_DAYS * 86400])?;
        Ok(())
    }

    /// 删掉 `at` 时开始放的 `mid` 那条播放记录。
    pub fn play_log_remove(&self, at: i64, mid: &str) -> Result<()> {
        let conn = self.conn.lock().unwrap();
        conn.execute("DELETE FROM play_log WHERE at = ?1 AND mid = ?2", params![at, mid])?;
        Ok(())
    }

    /// `since` 之后的播放记录，按时间先后。
    pub fn play_log_since(&self, since: i64) -> Result<Vec<PlayRecord>> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT at, mid, singers, genre, listened, completed, shuffle, picked FROM play_log
             WHERE at >= ?1 ORDER BY at, rowid",
        )?;
        let rows = stmt.query_map(params![since], |r| {
            let singers: String = r.get(2)?;
            Ok(PlayRecord {
                at: r.get(0)?,
                mid: r.get(1)?,
                singer_mids: singers.split(',').filter(|s| !s.is_empty()).map(Into::into).collect(),
                genre: r.get(3)?,
                listened_secs: r.get(4)?,
                completed: r.get(5)?,
                shuffle: r.get(6)?,
                picked: r.get(7)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn kv_get(&self, key: &str) -> Option<String> {
        let conn = self.conn.lock().unwrap();
        conn.query_row("SELECT value FROM kv WHERE key = ?1", params![key], |r| r.get(0))
            .optional()
            .ok()
            .flatten()
    }

    pub fn kv_get_or_insert(&self, key: &str, create: impl FnOnce() -> String) -> Result<String> {
        if let Some(value) = self.kv_get(key) {
            return Ok(value);
        }
        let conn = self.conn.lock().unwrap();
        conn.execute("INSERT OR IGNORE INTO kv (key, value) VALUES (?1, ?2)", params![key, create()])?;
        Ok(conn.query_row("SELECT value FROM kv WHERE key = ?1", params![key], |r| r.get(0))?)
    }

    pub fn kv_set(&self, key: &str, value: &str) -> Result<()> {
        self.conn.lock().unwrap().execute(
            "INSERT OR REPLACE INTO kv (key, value) VALUES (?1, ?2)",
            params![key, value],
        )?;
        Ok(())
    }

    pub fn kv_delete(&self, key: &str) -> Result<()> {
        self.conn.lock().unwrap().execute("DELETE FROM kv WHERE key = ?1", params![key])?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::Store;
    use crate::api::types::PlayRecord;
    use std::sync::Barrier;

    #[test]
    fn concurrent_clients_reuse_the_persisted_value() {
        let path = std::env::temp_dir().join(format!("kanade-store-{}.db", uuid::Uuid::new_v4()));
        let first = Store::open(&path).unwrap();
        let second = Store::open(&path).unwrap();
        let start = Barrier::new(2);
        std::thread::scope(|scope| {
            let peer = scope.spawn(|| {
                start.wait();
                second.kv_get_or_insert("guid", || "playback".into()).unwrap()
            });
            start.wait();
            let local = first.kv_get_or_insert("guid", || "interface".into()).unwrap();
            assert_eq!(local, peer.join().unwrap());
            assert_eq!(first.kv_get("guid").as_deref(), Some(local.as_str()));
        });
        drop((first, second));
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn play_log_round_trips_and_drops_old_rows() {
        let store = Store::in_memory().unwrap();
        let record = |at: i64, mid: &str, singers: &[&str]| PlayRecord {
            at,
            mid: mid.into(),
            singer_mids: singers.iter().map(|s| s.to_string()).collect(),
            genre: 34,
            listened_secs: 12,
            completed: false,
            shuffle: true,
            picked: false,
        };
        store.play_log_add(&record(1_000, "old", &["a"])).unwrap();
        store.play_log_add(&record(1_000 + 100 * 86400, "new", &["a", "b"])).unwrap();
        store.play_log_add(&record(1_000 + 100 * 86400 + 1, "local", &[])).unwrap();
        let rows = store.play_log_since(0).unwrap();
        assert_eq!(rows.iter().map(|r| r.mid.as_str()).collect::<Vec<_>>(), ["new", "local"]);
        assert_eq!(rows[0].singer_mids, ["a", "b"]);
        assert!(rows[1].singer_mids.is_empty());
        assert!(rows[0].shuffle && !rows[0].completed && !rows[0].picked);
        assert_eq!((rows[0].genre, rows[0].listened_secs), (34, 12));
        store.play_log_remove(1_000 + 100 * 86400, "new").unwrap();
        let rows = store.play_log_since(0).unwrap();
        assert_eq!(rows.iter().map(|r| r.mid.as_str()).collect::<Vec<_>>(), ["local"]);
    }
}
