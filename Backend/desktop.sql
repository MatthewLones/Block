CREATE TABLE IF NOT EXISTS desktop_invites (
  mac TEXT PRIMARY KEY NOT NULL,
  code TEXT UNIQUE NOT NULL,
  expires INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS desktop_invites_expiry ON desktop_invites(expires);
