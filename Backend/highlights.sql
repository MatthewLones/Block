CREATE TABLE IF NOT EXISTS profile_highlights (
  code TEXT PRIMARY KEY REFERENCES focus_activity(code) ON DELETE CASCADE,
  metrics TEXT,
  updated INTEGER NOT NULL
);
