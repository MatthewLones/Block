CREATE TABLE IF NOT EXISTS profile_blocks (
  owner TEXT NOT NULL REFERENCES profiles(code) ON DELETE CASCADE,
  target TEXT NOT NULL REFERENCES profiles(code) ON DELETE CASCADE,
  PRIMARY KEY(owner,target), CHECK(owner<>target)
);
CREATE TABLE IF NOT EXISTS profile_reports (
  reporter TEXT NOT NULL REFERENCES profiles(code) ON DELETE CASCADE,
  target TEXT NOT NULL REFERENCES profiles(code) ON DELETE CASCADE,
  created INTEGER NOT NULL, PRIMARY KEY(reporter,target)
);
CREATE INDEX IF NOT EXISTS report_age ON profile_reports(created);
