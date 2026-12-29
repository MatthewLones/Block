CREATE TABLE IF NOT EXISTS profiles (
 code TEXT PRIMARY KEY,
 credential TEXT UNIQUE NOT NULL,
 name TEXT NOT NULL,
 photo TEXT,
 days INTEGER NOT NULL,
 expires INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS friendships (
 sender TEXT REFERENCES profiles(code) ON DELETE CASCADE,
 recipient TEXT REFERENCES profiles(code) ON DELETE CASCADE,
 accepted INTEGER NOT NULL DEFAULT 0,
 PRIMARY KEY(sender, recipient),
 CHECK(sender != recipient)
);
CREATE UNIQUE INDEX IF NOT EXISTS unordered_pair ON friendships(min(sender,recipient),max(sender,recipient));
CREATE INDEX IF NOT EXISTS incoming ON friendships(recipient);
CREATE TABLE IF NOT EXISTS companions (
 phone TEXT PRIMARY KEY, mac TEXT UNIQUE, offer TEXT UNIQUE, deadline INTEGER,
 version INTEGER NOT NULL DEFAULT 0, started INTEGER, mode TEXT, updated INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS expired_companions ON companions(updated);
CREATE TABLE IF NOT EXISTS recovery (
 sender TEXT REFERENCES profiles(code) ON DELETE CASCADE,
 recipient TEXT REFERENCES profiles(code) ON DELETE CASCADE,
 photo TEXT, sent INTEGER,
 PRIMARY KEY(sender,recipient)
);
CREATE INDEX IF NOT EXISTS recovery_expiry ON recovery(sent);
CREATE TRIGGER IF NOT EXISTS remove_consent AFTER DELETE ON friendships BEGIN
 DELETE FROM recovery WHERE (sender=OLD.sender AND recipient=OLD.recipient)
 OR (sender=OLD.recipient AND recipient=OLD.sender);
END;
-- Additive migration. Requests contain no contacts, images or app selections.
CREATE TABLE IF NOT EXISTS mac_release (
  phone TEXT PRIMARY KEY REFERENCES companions(phone) ON DELETE CASCADE,
  mac TEXT NOT NULL, started INTEGER NOT NULL, version INTEGER NOT NULL, requested INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS mac_release_age ON mac_release(requested);
CREATE TRIGGER IF NOT EXISTS drop_old_mac_release AFTER UPDATE OF mac ON companions
WHEN NEW.mac IS NOT OLD.mac BEGIN
  DELETE FROM mac_release WHERE phone=OLD.phone;
END;
