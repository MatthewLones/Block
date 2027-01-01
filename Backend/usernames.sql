-- Additive migration. Codes and friendship endpoints stay compatible.
CREATE TABLE IF NOT EXISTS usernames (
  username TEXT PRIMARY KEY NOT NULL COLLATE NOCASE,
  code TEXT NOT NULL UNIQUE REFERENCES profiles(code) ON DELETE CASCADE,
  CHECK(length(username) BETWEEN 3 AND 20)
);
