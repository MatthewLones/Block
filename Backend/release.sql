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
