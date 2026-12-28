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
