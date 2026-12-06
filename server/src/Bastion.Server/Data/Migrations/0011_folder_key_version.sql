-- Schlüsselgeneration je Ordner: steigt bei jeder Erneuerung des Ordnerschlüssels bzw. Umstellung auf einen eigenen
-- Geheim-Schlüssel. Clients übermitteln die verwendete Version beim Speichern von Einträgen und Schlüsselpaketen, damit
-- veraltete Sitzungen keine Daten mehr mit einem abgelösten Schlüssel ablegen.
ALTER TABLE folders ADD COLUMN key_version bigint NOT NULL DEFAULT 1;
